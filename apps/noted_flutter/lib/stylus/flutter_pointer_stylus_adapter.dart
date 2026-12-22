import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:noted_core/noted_core.dart';

/// Raw Flutter `Listener` implementation of [StylusInputSource].
///
/// Strictly honest: never synthesizes pressure, tilt, palm rejection,
/// predicted/coalesced points, or Apple Pencil / stylus button gestures that
/// raw Flutter pointer events do not reliably guarantee.
class FlutterPointerStylusAdapter implements StylusInputSource {
  FlutterPointerStylusAdapter()
      : capabilities = StylusCapabilities(
          platformName: 'flutter-raw-listener',
          stylusDistinction: StylusCapabilityStatus.supported,
          pressure: StylusCapabilityStatus.unknown,
          tilt: StylusCapabilityStatus.unknown,
          orientation: StylusCapabilityStatus.unknown,
          hover: StylusCapabilityStatus.supported,
          hardwarePalmRejection: StylusCapabilityStatus.unknown,
          primaryButton: StylusCapabilityStatus.unknown,
          secondaryButton: StylusCapabilityStatus.unknown,
          pencilDoubleTap: StylusCapabilityStatus.unsupported,
          pencilSqueeze: StylusCapabilityStatus.unsupported,
          predictedPoints: StylusCapabilityStatus.unsupported,
          coalescedPoints: StylusCapabilityStatus.unsupported,
          limitations: const <StylusLimitation>[
            StylusLimitation.noHardwarePalmRejectionControl,
            StylusLimitation.noCoalescedOrPredictedPoints,
            StylusLimitation.noPencilDoubleTapOrSqueeze,
            StylusLimitation.pressureDependsOnHardwareAndOs,
            StylusLimitation.tiltDependsOnHardwareAndOs,
            StylusLimitation.penButtonsDependOnHardwareAndOs,
          ],
        );

  @override
  final StylusCapabilities capabilities;

  final StreamController<StylusPointerSample> _sampleController =
      StreamController<StylusPointerSample>.broadcast();
  final StreamController<StylusActionEvent> _actionController =
      StreamController<StylusActionEvent>.broadcast();

  StylusPointerSample? _lastSample;

  StylusPointerSample? get lastSample => _lastSample;

  @override
  Stream<StylusPointerSample> get samples => _sampleController.stream;

  @override
  Stream<StylusActionEvent> get actions => _actionController.stream;

  /// Converts a raw Flutter [PointerEvent] into a normalized
  /// [StylusPointerSample] without fabricating unavailable sensor data.
  StylusPointerSample handlePointerEvent(PointerEvent event) {
    final deviceKind = _mapDeviceKind(event.kind);
    final isStylus = deviceKind == InputSourceKind.stylus ||
        deviceKind == InputSourceKind.invertedStylus;

    final realPressure = _normalizeRealPressure(
      isStylus: isStylus,
      pressure: event.pressure,
      pressureMin: event.pressureMin,
      pressureMax: event.pressureMax,
    );

    // Flutter defaults tilt/orientation to 0.0 when unsupported, so leave them
    // null here rather than falsely presenting 0.0 as a real measurement.
    final pressedButtons = _extractStylusButtons(event.buttons);
    final phase = _mapPhase(event);

    final sample = StylusPointerSample(
      pointerId: event.pointer,
      timestampUs: event.timeStamp.inMicroseconds,
      x: event.localPosition.dx,
      y: event.localPosition.dy,
      phase: phase,
      deviceKind: deviceKind,
      pressure: realPressure,
      tiltRad: null,
      orientationRad: null,
      pressedButtons: pressedButtons,
    );

    _lastSample = sample;
    if (!_sampleController.isClosed) {
      _sampleController.add(sample);
    }

    if (event is PointerDownEvent && pressedButtons.isNotEmpty) {
      for (final button in pressedButtons) {
        if (!_actionController.isClosed) {
          _actionController.add(
            StylusActionEvent(
              button: button,
              timestampUs: event.timeStamp.inMicroseconds,
            ),
          );
        }
      }
    }

    return sample;
  }

  double? _normalizeRealPressure({
    required bool isStylus,
    required double pressure,
    required double pressureMin,
    required double pressureMax,
  }) {
    if (!isStylus || !pressure.isFinite) {
      return null;
    }
    final span = pressureMax - pressureMin;
    if (!span.isFinite || span <= 0) {
      return null;
    }
    return ((pressure - pressureMin) / span).clamp(0.0, 1.0);
  }

  InputSourceKind _mapDeviceKind(PointerDeviceKind kind) {
    return switch (kind) {
      PointerDeviceKind.stylus => InputSourceKind.stylus,
      PointerDeviceKind.invertedStylus => InputSourceKind.invertedStylus,
      PointerDeviceKind.touch => InputSourceKind.touch,
      PointerDeviceKind.mouse => InputSourceKind.mouse,
      PointerDeviceKind.trackpad => InputSourceKind.unknown,
      PointerDeviceKind.unknown => InputSourceKind.unknown,
    };
  }

  StylusPointerPhase _mapPhase(PointerEvent event) {
    if (event is PointerHoverEvent) return StylusPointerPhase.hover;
    if (event is PointerDownEvent) return StylusPointerPhase.down;
    if (event is PointerMoveEvent) return StylusPointerPhase.move;
    if (event is PointerUpEvent) return StylusPointerPhase.up;
    return StylusPointerPhase.cancel;
  }

  Set<StylusButton> _extractStylusButtons(int buttonMask) {
    final buttons = <StylusButton>{};
    if ((buttonMask & kPrimaryStylusButton) != 0) {
      buttons.add(StylusButton.primary);
    }
    if ((buttonMask & kSecondaryStylusButton) != 0) {
      buttons.add(StylusButton.secondary);
    }
    return buttons;
  }

  @override
  Future<void> dispose() async {
    await _sampleController.close();
    await _actionController.close();
  }
}

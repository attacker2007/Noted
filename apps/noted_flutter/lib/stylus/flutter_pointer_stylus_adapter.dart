import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:noted_core/noted_core.dart';

/// Raw Flutter `Listener` implementation of [StylusInputSource].
///
/// Strictly honest: never synthesizes pressure, tilt, palm rejection,
/// predicted/coalesced points, or Apple Pencil gestures. Supports rising-edge
/// button detection across hover/down/move, Xiaomi Smart Pen hardware key
/// mapping (`PageDown` / `PageUp`), and dynamic runtime capability promotion
/// when a real button event is actually received.
class FlutterPointerStylusAdapter implements StylusInputSource {
  FlutterPointerStylusAdapter()
      : _capabilities = StylusCapabilities(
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
        ) {
    capabilitiesNotifier = ValueNotifier<StylusCapabilities>(_capabilities);
  }

  StylusCapabilities _capabilities;

  @override
  StylusCapabilities get capabilities => _capabilities;

  /// Reactive capabilities snapshot updated when a native bridge attaches or
  /// real hardware signals (buttons, pressure, tilt, orientation) are observed.
  late final ValueNotifier<StylusCapabilities> capabilitiesNotifier;

  final StreamController<StylusPointerSample> _sampleController =
      StreamController<StylusPointerSample>.broadcast();
  final StreamController<StylusActionEvent> _actionController =
      StreamController<StylusActionEvent>.broadcast();

  /// Latest button event summary for display inside the stylus diagnostics panel.
  final ValueNotifier<String?> lastButtonEventDebug =
      ValueNotifier<String?>(null);

  final Map<int, Set<StylusButton>> _pressedButtonsByPointer =
      <int, Set<StylusButton>>{};
  final Map<StylusButton, int> _lastButtonEmitUs = <StylusButton, int>{};

  static const int _dedupeWindowUs = 80000; // 80ms

  StylusPointerSample? _lastSample;

  StylusPointerSample? get lastSample => _lastSample;

  @override
  Stream<StylusPointerSample> get samples => _sampleController.stream;

  @override
  Stream<StylusActionEvent> get actions => _actionController.stream;

  /// Converts a raw Flutter [PointerEvent] into a normalized
  /// [StylusPointerSample] without fabricating unavailable sensor data.
  ///
  /// When the native stylus bridge supplies real [nativeTiltRad] or
  /// [nativeOrientationRad] measurements for the active stylus, those are
  /// attached and used to promote capability reporting honestly.
  StylusPointerSample handlePointerEvent(
    PointerEvent event, {
    double? nativeTiltRad,
    double? nativeOrientationRad,
  }) {
    final deviceKind = _mapDeviceKind(event.kind);
    final isStylus = deviceKind == InputSourceKind.stylus ||
        deviceKind == InputSourceKind.invertedStylus;

    final realPressure = _normalizeRealPressure(
      isStylus: isStylus,
      pressure: event.pressure,
      pressureMin: event.pressureMin,
      pressureMax: event.pressureMax,
    );
    final realTilt = isStylus && nativeTiltRad != null && nativeTiltRad.isFinite
        ? nativeTiltRad
        : null;
    final realOrientation = isStylus &&
            nativeOrientationRad != null &&
            nativeOrientationRad.isFinite
        ? nativeOrientationRad
        : null;

    if (realPressure != null || realTilt != null || realOrientation != null) {
      _promoteSensors(
        pressure: realPressure != null,
        tilt: realTilt != null,
        orientation: realOrientation != null,
      );
    }

    final pressedButtons =
        _extractStylusButtons(event.buttons, isStylus: isStylus);
    final phase = _mapPhase(event);

    final sample = StylusPointerSample(
      pointerId: event.pointer,
      timestampUs: event.timeStamp.inMicroseconds,
      x: event.localPosition.dx,
      y: event.localPosition.dy,
      phase: phase,
      deviceKind: deviceKind,
      pressure: realPressure,
      tiltRad: realTilt,
      orientationRad: realOrientation,
      pressedButtons: pressedButtons,
    );

    _lastSample = sample;
    if (!_sampleController.isClosed) {
      _sampleController.add(sample);
    }

    // Rising-edge button detection across hover, down, and move events.
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _pressedButtonsByPointer.remove(event.pointer);
    } else if (event is PointerHoverEvent ||
        event is PointerDownEvent ||
        event is PointerMoveEvent) {
      final previous =
          _pressedButtonsByPointer[event.pointer] ?? const <StylusButton>{};
      for (final button in pressedButtons) {
        if (!previous.contains(button)) {
          emitButtonPress(
            button,
            timestampUs: event.timeStamp.inMicroseconds,
            debugSource: 'pointer:${event.runtimeType}',
          );
        }
      }
      if (pressedButtons.isEmpty) {
        _pressedButtonsByPointer.remove(event.pointer);
      } else {
        _pressedButtonsByPointer[event.pointer] =
            Set<StylusButton>.of(pressedButtons);
      }
    }

    return sample;
  }

  /// Maps Xiaomi Smart Pen Gen 2 side buttons on Xiaomi Pad 6 (which HyperOS /
  /// MIUI dispatches as `PageDown` and `PageUp` hardware key events) into
  /// unified [StylusActionEvent] presses.
  ///
  /// Returns `true` when the key event was handled as a stylus button.
  bool handleHardwareKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final button = switch (event.logicalKey) {
      LogicalKeyboardKey.pageDown => StylusButton.primary,
      LogicalKeyboardKey.pageUp => StylusButton.secondary,
      _ => null,
    };
    if (button == null) return false;
    emitButtonPress(
      button,
      timestampUs: event.timeStamp.inMicroseconds,
      debugSource: 'key:${event.logicalKey.keyLabel}',
    );
    return true;
  }

  /// Emits a unified [StylusActionEvent] with 80ms per-button deduplication and
  /// promotes the observed button's capability status to [supported].
  void emitButtonPress(
    StylusButton button, {
    int? timestampUs,
    String? debugSource,
  }) {
    final nowUs = timestampUs ?? DateTime.now().microsecondsSinceEpoch;
    final lastUs = _lastButtonEmitUs[button];
    if (lastUs != null && (nowUs - lastUs).abs() < _dedupeWindowUs) {
      return;
    }
    _lastButtonEmitUs[button] = nowUs;

    _promoteCapability(button);
    lastButtonEventDebug.value =
        '${button.name} (${debugSource ?? 'hardware'})';

    if (!_actionController.isClosed) {
      _actionController.add(
        StylusActionEvent(button: button, timestampUs: nowUs),
      );
    }
  }

  /// Adopts capabilities reported by the attached native pen bridge while
  /// preserving any sensors or buttons already proven supported at runtime.
  void applyNativeCapabilities(StylusCapabilities nativeCaps) {
    StylusCapabilityStatus merge(
      StylusCapabilityStatus nativeStatus,
      StylusCapabilityStatus currentStatus,
    ) {
      if (currentStatus == StylusCapabilityStatus.supported) {
        return StylusCapabilityStatus.supported;
      }
      return nativeStatus;
    }

    _capabilities = StylusCapabilities(
      platformName: nativeCaps.platformName,
      stylusDistinction:
          merge(nativeCaps.stylusDistinction, _capabilities.stylusDistinction),
      pressure: merge(nativeCaps.pressure, _capabilities.pressure),
      tilt: merge(nativeCaps.tilt, _capabilities.tilt),
      orientation: merge(nativeCaps.orientation, _capabilities.orientation),
      hover: merge(nativeCaps.hover, _capabilities.hover),
      hardwarePalmRejection: merge(
        nativeCaps.hardwarePalmRejection,
        _capabilities.hardwarePalmRejection,
      ),
      primaryButton:
          merge(nativeCaps.primaryButton, _capabilities.primaryButton),
      secondaryButton:
          merge(nativeCaps.secondaryButton, _capabilities.secondaryButton),
      pencilDoubleTap:
          merge(nativeCaps.pencilDoubleTap, _capabilities.pencilDoubleTap),
      pencilSqueeze:
          merge(nativeCaps.pencilSqueeze, _capabilities.pencilSqueeze),
      predictedPoints:
          merge(nativeCaps.predictedPoints, _capabilities.predictedPoints),
      coalescedPoints:
          merge(nativeCaps.coalescedPoints, _capabilities.coalescedPoints),
      limitations: nativeCaps.limitations,
    );
    capabilitiesNotifier.value = _capabilities;
  }

  /// Dynamically promotes sensor capabilities once real measurements arrive.
  void _promoteSensors({
    bool pressure = false,
    bool tilt = false,
    bool orientation = false,
  }) {
    final nextPressure = pressure
        ? StylusCapabilityStatus.supported
        : _capabilities.pressure;
    final nextTilt =
        tilt ? StylusCapabilityStatus.supported : _capabilities.tilt;
    final nextOrientation = orientation
        ? StylusCapabilityStatus.supported
        : _capabilities.orientation;
    if (nextPressure == _capabilities.pressure &&
        nextTilt == _capabilities.tilt &&
        nextOrientation == _capabilities.orientation) {
      return;
    }
    _capabilities = StylusCapabilities(
      platformName: _capabilities.platformName,
      stylusDistinction: _capabilities.stylusDistinction,
      pressure: nextPressure,
      tilt: nextTilt,
      orientation: nextOrientation,
      hover: _capabilities.hover,
      hardwarePalmRejection: _capabilities.hardwarePalmRejection,
      primaryButton: _capabilities.primaryButton,
      secondaryButton: _capabilities.secondaryButton,
      pencilDoubleTap: _capabilities.pencilDoubleTap,
      pencilSqueeze: _capabilities.pencilSqueeze,
      predictedPoints: _capabilities.predictedPoints,
      coalescedPoints: _capabilities.coalescedPoints,
      limitations: _capabilities.limitations,
    );
    capabilitiesNotifier.value = _capabilities;
  }

  void _promoteCapability(StylusButton button) {
    if (_capabilities.buttonStatus(button) == StylusCapabilityStatus.supported) {
      return;
    }
    _capabilities = StylusCapabilities(
      platformName: _capabilities.platformName,
      stylusDistinction: _capabilities.stylusDistinction,
      pressure: _capabilities.pressure,
      tilt: _capabilities.tilt,
      orientation: _capabilities.orientation,
      hover: _capabilities.hover,
      hardwarePalmRejection: _capabilities.hardwarePalmRejection,
      primaryButton: button == StylusButton.primary
          ? StylusCapabilityStatus.supported
          : _capabilities.primaryButton,
      secondaryButton: button == StylusButton.secondary
          ? StylusCapabilityStatus.supported
          : _capabilities.secondaryButton,
      pencilDoubleTap: button == StylusButton.doubleTap
          ? StylusCapabilityStatus.supported
          : _capabilities.pencilDoubleTap,
      pencilSqueeze: button == StylusButton.squeeze
          ? StylusCapabilityStatus.supported
          : _capabilities.pencilSqueeze,
      predictedPoints: _capabilities.predictedPoints,
      coalescedPoints: _capabilities.coalescedPoints,
      limitations: _capabilities.limitations,
    );
    capabilitiesNotifier.value = _capabilities;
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

  Set<StylusButton> _extractStylusButtons(
    int buttonMask, {
    required bool isStylus,
  }) {
    final buttons = <StylusButton>{};
    if ((buttonMask & kPrimaryStylusButton) != 0) {
      buttons.add(StylusButton.primary);
    }
    if ((buttonMask & kSecondaryStylusButton) != 0) {
      buttons.add(StylusButton.secondary);
    }
    // Some Android OEMs report stylus barrel clicks as secondary/tertiary
    // mouse button bits on stylus PointerEvents.
    if (isStylus) {
      if (!buttons.contains(StylusButton.primary) &&
          (buttonMask & kSecondaryMouseButton) != 0) {
        buttons.add(StylusButton.primary);
      }
      if (!buttons.contains(StylusButton.secondary) &&
          (buttonMask & kTertiaryButton) != 0) {
        buttons.add(StylusButton.secondary);
      }
    }
    return buttons;
  }

  @override
  Future<void> dispose() async {
    capabilitiesNotifier.dispose();
    lastButtonEventDebug.dispose();
    await _sampleController.close();
    await _actionController.close();
  }
}

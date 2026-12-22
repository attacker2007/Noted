import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:noted_core/noted_core.dart';

import 'package:noted_flutter/stylus/flutter_pointer_stylus_adapter.dart';

/// Platform-channel [StylusInputSource] implementing the contract in
/// `docs/NATIVE_STYLUS_BRIDGE.md`.
///
/// Falls back cleanly to [FlutterPointerStylusAdapter] whenever no native
/// Android (Kotlin) or iOS (Swift) plugin is registered, and never advertises
/// native-only features as supported unless the plugin responds.
class NativeStylusChannelBridge implements StylusInputSource {
  NativeStylusChannelBridge({
    FlutterPointerStylusAdapter? fallback,
    MethodChannel? controlChannel,
    EventChannel? eventChannel,
  })  : _fallback = fallback ?? FlutterPointerStylusAdapter(),
        _controlChannel =
            controlChannel ?? const MethodChannel(controlChannelName),
        _eventChannel = eventChannel ?? const EventChannel(eventChannelName);

  static const String controlChannelName = 'noted/stylus_control';
  static const String eventChannelName = 'noted/stylus_events';

  final FlutterPointerStylusAdapter _fallback;
  final MethodChannel _controlChannel;
  final EventChannel _eventChannel;

  final StreamController<StylusPointerSample> _sampleController =
      StreamController<StylusPointerSample>.broadcast();
  final StreamController<StylusActionEvent> _actionController =
      StreamController<StylusActionEvent>.broadcast();

  StreamSubscription<dynamic>? _nativeEventSub;
  StylusCapabilities? _nativeCapabilities;
  bool _isNativeAttached = false;

  bool get isNativeBridgeAttached => _isNativeAttached;

  @override
  StylusCapabilities get capabilities =>
      _nativeCapabilities ?? _fallback.capabilities;

  @override
  Stream<StylusPointerSample> get samples =>
      _isNativeAttached ? _sampleController.stream : _fallback.samples;

  @override
  Stream<StylusActionEvent> get actions =>
      _isNativeAttached ? _actionController.stream : _fallback.actions;

  /// Attempts to bind to a native Kotlin/Swift stylus plugin.
  ///
  /// Returns `true` only when the native side responds with a valid capability
  /// payload. On [MissingPluginException] or error, remains on fallback.
  Future<bool> tryAttach() async {
    if (_isNativeAttached) return true;
    try {
      final raw = await _controlChannel.invokeMapMethod<String, Object?>(
        'getCapabilities',
      );
      if (raw == null) return false;
      _nativeCapabilities = _parseCapabilities(raw);
      _nativeEventSub = _eventChannel.receiveBroadcastStream().listen(
            _handleNativePayload,
            onError: (_) {},
          );
      _isNativeAttached = true;
      return true;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Forwards raw Flutter pointer events to the fallback adapter when no native
  /// stylus plugin is attached.
  StylusPointerSample handleFallbackPointerEvent(PointerEvent event) {
    return _fallback.handlePointerEvent(event);
  }

  void _handleNativePayload(dynamic payload) {
    if (payload is! Map<Object?, Object?>) return;
    final type = payload['type'];
    if (type == 'sample') {
      final x = payload['x'];
      final y = payload['y'];
      final pointerId = payload['pointerId'];
      final timestampUs = payload['timestampUs'];
      if (x is! num || y is! num || pointerId is! int || timestampUs is! int) {
        return;
      }
      final sample = StylusPointerSample(
        pointerId: pointerId,
        timestampUs: timestampUs,
        x: x.toDouble(),
        y: y.toDouble(),
        phase: _parseEnum(
          StylusPointerPhase.values,
          payload['phase'],
          StylusPointerPhase.move,
        ),
        deviceKind: _parseEnum(
          InputSourceKind.values,
          payload['deviceKind'],
          InputSourceKind.unknown,
        ),
        pressure: _readNullableDouble(payload['pressure']),
        tiltRad: _readNullableDouble(payload['tiltRad']),
        orientationRad: _readNullableDouble(payload['orientationRad']),
        pressedButtons: _parseButtons(payload['pressedButtons']),
      );
      if (!_sampleController.isClosed) {
        _sampleController.add(sample);
      }
    } else if (type == 'action') {
      final rawButton = payload['button'];
      final timestampUs = payload['timestampUs'];
      if (rawButton is! String || timestampUs is! int) return;
      final button = _parseEnum<StylusButton?>(
        StylusButton.values,
        rawButton,
        null,
      );
      if (button != null && !_actionController.isClosed) {
        _actionController.add(
          StylusActionEvent(button: button, timestampUs: timestampUs),
        );
      }
    }
  }

  StylusCapabilities _parseCapabilities(Map<String, Object?> raw) {
    StylusCapabilityStatus status(String key) => _parseEnum(
          StylusCapabilityStatus.values,
          raw[key],
          StylusCapabilityStatus.unknown,
        );

    final limitations = <StylusLimitation>[];
    final rawLimits = raw['limitations'];
    if (rawLimits is List<Object?>) {
      for (final item in rawLimits) {
        final parsed = _parseEnum<StylusLimitation?>(
          StylusLimitation.values,
          item,
          null,
        );
        if (parsed != null) limitations.add(parsed);
      }
    }

    return StylusCapabilities(
      platformName:
          raw['platformName'] is String ? raw['platformName']! as String : 'native',
      stylusDistinction: status('stylusDistinction'),
      pressure: status('pressure'),
      tilt: status('tilt'),
      orientation: status('orientation'),
      hover: status('hover'),
      hardwarePalmRejection: status('hardwarePalmRejection'),
      primaryButton: status('primaryButton'),
      secondaryButton: status('secondaryButton'),
      pencilDoubleTap: status('pencilDoubleTap'),
      pencilSqueeze: status('pencilSqueeze'),
      predictedPoints: status('predictedPoints'),
      coalescedPoints: status('coalescedPoints'),
      limitations: limitations,
    );
  }

  Set<StylusButton> _parseButtons(Object? raw) {
    final result = <StylusButton>{};
    if (raw is List<Object?>) {
      for (final item in raw) {
        final parsed = _parseEnum<StylusButton?>(
          StylusButton.values,
          item,
          null,
        );
        if (parsed != null) result.add(parsed);
      }
    }
    return result;
  }

  double? _readNullableDouble(Object? raw) {
    if (raw is num && raw.isFinite) return raw.toDouble();
    return null;
  }

  T _parseEnum<T>(List<T> values, Object? raw, T fallback) {
    if (raw is! String) return fallback;
    for (final value in values) {
      if (value is Enum && value.name == raw) return value;
    }
    return fallback;
  }

  @override
  Future<void> dispose() async {
    await _nativeEventSub?.cancel();
    await _sampleController.close();
    await _actionController.close();
    await _fallback.dispose();
  }
}

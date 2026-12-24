import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:noted_core/noted_core.dart';

import 'package:noted_flutter/stylus/flutter_pointer_stylus_adapter.dart';

/// Immutable historical, coalesced, or predicted stylus point emitted in
/// global logical coordinates by the native Android (Kotlin) or iOS (Swift)
/// pen bridge.
@immutable
class NativeStylusPoint {
  const NativeStylusPoint({
    required this.globalX,
    required this.globalY,
    required this.timestampUs,
    this.pressure,
    this.tiltRad,
    this.orientationRad,
  });

  final double globalX;
  final double globalY;
  final int timestampUs;
  final double? pressure;
  final double? tiltRad;
  final double? orientationRad;
}

/// Platform-channel [StylusInputSource] implementing the contract in
/// `docs/NATIVE_STYLUS_BRIDGE.md`.
///
/// Unifies native Android (`MotionEventPredictor`, historical coalesced points,
/// unbuffered dispatch, palm cancellation, tilt/orientation, stylus buttons)
/// and native iOS (`coalescedTouches`, `predictedTouches`, `UIPencilInteraction`
/// double-tap/squeeze, `UIHoverGestureRecognizer`) signals with Flutter's
/// [FlutterPointerStylusAdapter] fallback.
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
  static const int _maxCoalescedBufferSize = 64;
  static const int _maxTransientAgeMs = 200;

  final FlutterPointerStylusAdapter _fallback;
  final MethodChannel _controlChannel;
  final EventChannel _eventChannel;

  final StreamController<StylusPointerSample> _sampleController =
      StreamController<StylusPointerSample>.broadcast();
  final StreamController<StylusActionEvent> _actionController =
      StreamController<StylusActionEvent>.broadcast();
  final StreamController<void> _palmCancelController =
      StreamController<void>.broadcast();

  StreamSubscription<dynamic>? _nativeEventSub;
  StylusCapabilities? _nativeCapabilities;
  bool _isNativeAttached = false;

  // Ephemeral native buffers drained/read by InteractiveNoteCanvas
  final List<NativeStylusPoint> _coalescedBuffer = <NativeStylusPoint>[];
  int _lastCoalescedPushMs = 0;
  List<NativeStylusPoint> _currentPredictedPoints = const <NativeStylusPoint>[];
  double? _latestTiltRad;
  double? _latestOrientationRad;
  int _lastAnglesUpdateMs = 0;

  bool get isNativeBridgeAttached => _isNativeAttached;

  @override
  StylusCapabilities get capabilities => _fallback.capabilities;

  ValueNotifier<StylusCapabilities> get capabilitiesNotifier =>
      _fallback.capabilitiesNotifier;

  @override
  Stream<StylusPointerSample> get samples =>
      _isNativeAttached ? _sampleController.stream : _fallback.samples;

  @override
  Stream<StylusActionEvent> get actions =>
      _isNativeAttached ? _actionController.stream : _fallback.actions;

  /// Emits whenever the native Android/iOS layer cancels an active stroke due
  /// to palm rejection (`FLAG_CANCELED`, `TOOL_TYPE_PALM`, `touchesCancelled`).
  Stream<void> get palmCancellations => _palmCancelController.stream;

  /// Ephemeral predicted tail points for the current active stroke.
  List<NativeStylusPoint> get currentPredictedPoints => _currentPredictedPoints;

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
      final parsed = _parseCapabilities(raw);
      _nativeCapabilities = parsed;
      _fallback.applyNativeCapabilities(parsed);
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

  /// Forwards raw Flutter pointer events to the fallback adapter.
  StylusPointerSample handleFallbackPointerEvent(PointerEvent event) {
    return _fallback.handlePointerEvent(event);
  }

  /// Drains buffered coalesced/historical points if received within the last
  /// 200ms; stale points are discarded.
  List<NativeStylusPoint> drainCoalescedPoints() {
    if (_coalescedBuffer.isEmpty) return const <NativeStylusPoint>[];
    final ageMs = DateTime.now().millisecondsSinceEpoch - _lastCoalescedPushMs;
    final drained = ageMs <= _maxTransientAgeMs
        ? List<NativeStylusPoint>.of(_coalescedBuffer)
        : const <NativeStylusPoint>[];
    _coalescedBuffer.clear();
    return drained;
  }

  /// Returns the latest native tilt/orientation angles if received within the
  /// last 200ms, otherwise `null` values so unavailable sensors stay honest.
  ({double? tiltRad, double? orientationRad}) latestNativeAngles() {
    final ageMs = DateTime.now().millisecondsSinceEpoch - _lastAnglesUpdateMs;
    if (ageMs > _maxTransientAgeMs) {
      return (tiltRad: null, orientationRad: null);
    }
    return (tiltRad: _latestTiltRad, orientationRad: _latestOrientationRad);
  }

  /// Clears buffered coalesced and predicted tail points.
  void clearTransientPoints() {
    _coalescedBuffer.clear();
    _currentPredictedPoints = const <NativeStylusPoint>[];
  }

  /// Exposed for unit testing payload parsing without a platform EventChannel.
  @visibleForTesting
  void debugHandleNativePayload(dynamic payload) => _handleNativePayload(payload);

  void _handleNativePayload(dynamic payload) {
    if (payload is! Map<Object?, Object?>) return;
    final type = payload['type'];
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    if (type == 'coalesced') {
      final rawPoints = payload['points'];
      if (rawPoints is List<Object?> && rawPoints.isNotEmpty) {
        final parsed = _parsePointList(rawPoints);
        if (parsed.isNotEmpty) {
          _coalescedBuffer.addAll(parsed);
          if (_coalescedBuffer.length > _maxCoalescedBufferSize) {
            _coalescedBuffer.removeRange(
              0,
              _coalescedBuffer.length - _maxCoalescedBufferSize,
            );
          }
          _lastCoalescedPushMs = nowMs;
          for (final pt in parsed) {
            _maybePromoteSensorsFromNative(
              pressure: pt.pressure,
              tiltRad: pt.tiltRad,
              orientationRad: pt.orientationRad,
            );
          }
        }
      }

      final rawPredicted = payload['predicted'];
      if (rawPredicted is List<Object?>) {
        _currentPredictedPoints = _parsePointList(rawPredicted);
      }

      final latestTilt = _readNullableDouble(payload['latestTiltRad']);
      final latestOrient = _readNullableDouble(payload['latestOrientationRad']);
      if (latestTilt != null || latestOrient != null) {
        _latestTiltRad = latestTilt ?? _latestTiltRad;
        _latestOrientationRad = latestOrient ?? _latestOrientationRad;
        _lastAnglesUpdateMs = nowMs;
        _maybePromoteSensorsFromNative(
          tiltRad: latestTilt,
          orientationRad: latestOrient,
        );
      }
      return;
    }

    if (type == 'clearPredicted') {
      _currentPredictedPoints = const <NativeStylusPoint>[];
      return;
    }

    if (type == 'palmCancel') {
      _coalescedBuffer.clear();
      _currentPredictedPoints = const <NativeStylusPoint>[];
      if (!_palmCancelController.isClosed) {
        _palmCancelController.add(null);
      }
      return;
    }

    if (type == 'hover') {
      final gx = _readNullableDouble(payload['globalX']) ??
          _readNullableDouble(payload['x']) ??
          0.0;
      final gy = _readNullableDouble(payload['globalY']) ??
          _readNullableDouble(payload['y']) ??
          0.0;
      final timestampUs = payload['timestampUs'] is int
          ? payload['timestampUs']! as int
          : DateTime.now().microsecondsSinceEpoch;
      final tiltRad = _readNullableDouble(payload['tiltRad']);
      final orientationRad = _readNullableDouble(payload['orientationRad']);
      if (tiltRad != null || orientationRad != null) {
        _latestTiltRad = tiltRad ?? _latestTiltRad;
        _latestOrientationRad = orientationRad ?? _latestOrientationRad;
        _lastAnglesUpdateMs = nowMs;
        _maybePromoteSensorsFromNative(
          tiltRad: tiltRad,
          orientationRad: orientationRad,
        );
      }
      if (!_sampleController.isClosed) {
        _sampleController.add(
          StylusPointerSample(
            pointerId: -1,
            timestampUs: timestampUs,
            x: gx,
            y: gy,
            phase: StylusPointerPhase.hover,
            deviceKind: InputSourceKind.stylus,
            tiltRad: tiltRad,
            orientationRad: orientationRad,
          ),
        );
      }
      return;
    }

    if (type == 'sample') {
      final x = payload['x'];
      final y = payload['y'];
      final pointerId = payload['pointerId'];
      final timestampUs = payload['timestampUs'];
      if (x is! num || y is! num || pointerId is! int || timestampUs is! int) {
        return;
      }
      final pressure = _readNullableDouble(payload['pressure']);
      final tiltRad = _readNullableDouble(payload['tiltRad']);
      final orientationRad = _readNullableDouble(payload['orientationRad']);
      _maybePromoteSensorsFromNative(
        pressure: pressure,
        tiltRad: tiltRad,
        orientationRad: orientationRad,
      );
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
        pressure: pressure,
        tiltRad: tiltRad,
        orientationRad: orientationRad,
        pressedButtons: _parseButtons(payload['pressedButtons']),
      );
      if (!_sampleController.isClosed) {
        _sampleController.add(sample);
      }
      return;
    }

    if (type == 'action') {
      final rawButton = payload['button'];
      final timestampUs = payload['timestampUs'];
      if (rawButton is! String || timestampUs is! int) return;
      final button = _parseEnum<StylusButton?>(
        StylusButton.values,
        rawButton,
        null,
      );
      if (button != null) {
        _fallback.emitButtonPress(
          button,
          timestampUs: timestampUs,
          debugSource: 'native:$rawButton',
        );
        if (!_actionController.isClosed) {
          _actionController.add(
            StylusActionEvent(button: button, timestampUs: timestampUs),
          );
        }
      }
    }
  }

  void _maybePromoteSensorsFromNative({
    double? pressure,
    double? tiltRad,
    double? orientationRad,
  }) {
    final current = _fallback.capabilities;
    final pNew = pressure != null &&
        current.pressure != StylusCapabilityStatus.supported;
    final tNew =
        tiltRad != null && current.tilt != StylusCapabilityStatus.supported;
    final oNew = orientationRad != null &&
        current.orientation != StylusCapabilityStatus.supported;
    if (!pNew && !tNew && !oNew) return;
    final merged = StylusCapabilities(
      platformName: _nativeCapabilities?.platformName ?? current.platformName,
      stylusDistinction: current.stylusDistinction,
      pressure: pNew ? StylusCapabilityStatus.supported : current.pressure,
      tilt: tNew ? StylusCapabilityStatus.supported : current.tilt,
      orientation:
          oNew ? StylusCapabilityStatus.supported : current.orientation,
      hover: current.hover,
      hardwarePalmRejection: current.hardwarePalmRejection,
      primaryButton: current.primaryButton,
      secondaryButton: current.secondaryButton,
      pencilDoubleTap: current.pencilDoubleTap,
      pencilSqueeze: current.pencilSqueeze,
      predictedPoints: current.predictedPoints,
      coalescedPoints: current.coalescedPoints,
      limitations: current.limitations,
    );
    _nativeCapabilities = merged;
    _fallback.applyNativeCapabilities(merged);
  }

  List<NativeStylusPoint> _parsePointList(List<Object?> rawList) {
    final points = <NativeStylusPoint>[];
    for (final item in rawList) {
      if (item is! Map<Object?, Object?>) continue;
      final gx = _readNullableDouble(item['globalX']) ??
          _readNullableDouble(item['x']);
      final gy = _readNullableDouble(item['globalY']) ??
          _readNullableDouble(item['y']);
      if (gx == null || gy == null) continue;
      final timestampUs = item['timestampUs'] is int
          ? item['timestampUs']! as int
          : DateTime.now().microsecondsSinceEpoch;
      points.add(
        NativeStylusPoint(
          globalX: gx,
          globalY: gy,
          timestampUs: timestampUs,
          pressure: _readNullableDouble(item['pressure']),
          tiltRad: _readNullableDouble(item['tiltRad']),
          orientationRad: _readNullableDouble(item['orientationRad']),
        ),
      );
    }
    return points;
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
      platformName: raw['platformName'] is String
          ? raw['platformName']! as String
          : 'native',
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
    await _palmCancelController.close();
    await _fallback.dispose();
  }
}

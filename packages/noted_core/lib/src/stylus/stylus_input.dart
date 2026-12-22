import 'dart:async';

import '../models/note_models.dart';

/// Explicit reporting status for a hardware/OS stylus feature.
///
/// Implementations must never report [supported] unless the platform actually
/// exposes the signal.
enum StylusCapabilityStatus {
  supported,
  unsupported,
  unknown,
}

/// Structured limitation identifiers so UI layers can render localized explanations.
enum StylusLimitation {
  noHardwarePalmRejectionControl,
  noCoalescedOrPredictedPoints,
  noPencilDoubleTapOrSqueeze,
  pressureDependsOnHardwareAndOs,
  tiltDependsOnHardwareAndOs,
  penButtonsDependOnHardwareAndOs,
}

/// Physical stylus buttons or OS-exposed pen gestures.
enum StylusButton {
  primary,
  secondary,
  eraserEnd,
  doubleTap,
  squeeze,
}

/// User-configurable actions that can be bound to supported pen buttons.
enum StylusAction {
  none,
  toggleEraser,
  switchToPreviousTool,
  openColorPicker,
  undo,
  lassoSelect,
}

/// Pointer lifecycle phase emitted by a [StylusInputSource].
enum StylusPointerPhase {
  hover,
  down,
  move,
  up,
  cancel,
}

/// Honest capability snapshot advertised by a platform stylus adapter.
class StylusCapabilities {
  StylusCapabilities({
    required this.platformName,
    required this.stylusDistinction,
    required this.pressure,
    required this.tilt,
    required this.orientation,
    required this.hover,
    required this.hardwarePalmRejection,
    required this.primaryButton,
    required this.secondaryButton,
    required this.pencilDoubleTap,
    required this.pencilSqueeze,
    required this.predictedPoints,
    required this.coalescedPoints,
    List<StylusLimitation> limitations = const <StylusLimitation>[],
  }) : limitations = List<StylusLimitation>.unmodifiable(limitations);

  const StylusCapabilities.unknown(this.platformName)
      : stylusDistinction = StylusCapabilityStatus.unknown,
        pressure = StylusCapabilityStatus.unknown,
        tilt = StylusCapabilityStatus.unknown,
        orientation = StylusCapabilityStatus.unknown,
        hover = StylusCapabilityStatus.unknown,
        hardwarePalmRejection = StylusCapabilityStatus.unknown,
        primaryButton = StylusCapabilityStatus.unknown,
        secondaryButton = StylusCapabilityStatus.unknown,
        pencilDoubleTap = StylusCapabilityStatus.unknown,
        pencilSqueeze = StylusCapabilityStatus.unknown,
        predictedPoints = StylusCapabilityStatus.unknown,
        coalescedPoints = StylusCapabilityStatus.unknown,
        limitations = const <StylusLimitation>[
          StylusLimitation.noHardwarePalmRejectionControl,
          StylusLimitation.noCoalescedOrPredictedPoints,
          StylusLimitation.noPencilDoubleTapOrSqueeze,
          StylusLimitation.pressureDependsOnHardwareAndOs,
          StylusLimitation.tiltDependsOnHardwareAndOs,
          StylusLimitation.penButtonsDependOnHardwareAndOs,
        ];

  final String platformName;
  final StylusCapabilityStatus stylusDistinction;
  final StylusCapabilityStatus pressure;
  final StylusCapabilityStatus tilt;
  final StylusCapabilityStatus orientation;
  final StylusCapabilityStatus hover;
  final StylusCapabilityStatus hardwarePalmRejection;
  final StylusCapabilityStatus primaryButton;
  final StylusCapabilityStatus secondaryButton;
  final StylusCapabilityStatus pencilDoubleTap;
  final StylusCapabilityStatus pencilSqueeze;
  final StylusCapabilityStatus predictedPoints;
  final StylusCapabilityStatus coalescedPoints;
  final List<StylusLimitation> limitations;

  /// Returns the capability status for a given [StylusButton].
  StylusCapabilityStatus buttonStatus(StylusButton button) {
    return switch (button) {
      StylusButton.primary => primaryButton,
      StylusButton.secondary => secondaryButton,
      StylusButton.eraserEnd => stylusDistinction,
      StylusButton.doubleTap => pencilDoubleTap,
      StylusButton.squeeze => pencilSqueeze,
    };
  }

  /// True only when the platform guarantees the given [button] is supported.
  bool isButtonSupported(StylusButton button) {
    return buttonStatus(button) == StylusCapabilityStatus.supported;
  }
}

/// Result of attempting to resolve a user-configured pen-button binding.
class StylusActionResolution {
  const StylusActionResolution({
    required this.button,
    required this.requestedAction,
    required this.resolvedAction,
    required this.capabilityStatus,
  });

  final StylusButton button;
  final StylusAction requestedAction;

  /// `null` when the button is unsupported or its availability is unknown.
  final StylusAction? resolvedAction;
  final StylusCapabilityStatus capabilityStatus;

  bool get isActive => resolvedAction != null;
}

/// Configurable mapping from [StylusButton] inputs to app [StylusAction] values.
class StylusActionConfig {
  StylusActionConfig({
    Map<StylusButton, StylusAction> bindings = const <StylusButton, StylusAction>{
      StylusButton.primary: StylusAction.toggleEraser,
      StylusButton.secondary: StylusAction.lassoSelect,
      StylusButton.eraserEnd: StylusAction.toggleEraser,
      StylusButton.doubleTap: StylusAction.switchToPreviousTool,
      StylusButton.squeeze: StylusAction.openColorPicker,
    },
  }) : bindings = Map<StylusButton, StylusAction>.unmodifiable(bindings);

  final Map<StylusButton, StylusAction> bindings;

  /// Resolves the active action for [button] honestly against [capabilities].
  ///
  /// When [capabilities] reports [StylusCapabilityStatus.unsupported] or
  /// [StylusCapabilityStatus.unknown], [StylusActionResolution.resolvedAction]
  /// is `null` so the UI can explain the limitation or offer a toolbar fallback.
  StylusActionResolution resolveAction(
    StylusButton button,
    StylusCapabilities capabilities,
  ) {
    final requested = bindings[button] ?? StylusAction.none;
    final status = capabilities.buttonStatus(button);
    final isSupported = status == StylusCapabilityStatus.supported;
    return StylusActionResolution(
      button: button,
      requestedAction: requested,
      resolvedAction: isSupported ? requested : null,
      capabilityStatus: status,
    );
  }

  /// Returns a copy with [button] rebound to [action].
  StylusActionConfig withBinding(StylusButton button, StylusAction action) {
    final next = Map<StylusButton, StylusAction>.of(bindings)
      ..[button] = action;
    return StylusActionConfig(bindings: next);
  }

  Map<String, Object?> toJson() {
    final map = <String, Object?>{};
    for (final entry in bindings.entries) {
      map[entry.key.name] = entry.value.name;
    }
    return map;
  }

  factory StylusActionConfig.fromJson(Map<String, Object?> json) {
    final next = <StylusButton, StylusAction>{};
    for (final button in StylusButton.values) {
      final raw = json[button.name];
      if (raw is String) {
        next[button] = StylusAction.values.firstWhere(
          (a) => a.name == raw,
          orElse: () => StylusAction.none,
        );
      }
    }
    return StylusActionConfig(bindings: next);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! StylusActionConfig) return false;
    if (bindings.length != other.bindings.length) return false;
    for (final entry in bindings.entries) {
      if (other.bindings[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(
        bindings.entries.map((e) => Object.hash(e.key, e.value)),
      );
}

/// Single pointer event sample from a [StylusInputSource].
///
/// Sensor values ([pressure], [tiltRad], [orientationRad]) stay `null` when the
/// platform or device does not provide real measurements.
class StylusPointerSample {
  StylusPointerSample({
    required this.pointerId,
    required this.timestampUs,
    required this.x,
    required this.y,
    required this.phase,
    required this.deviceKind,
    this.pressure,
    this.tiltRad,
    this.orientationRad,
    Set<StylusButton> pressedButtons = const <StylusButton>{},
  }) : pressedButtons = Set<StylusButton>.unmodifiable(pressedButtons);

  final int pointerId;
  final int timestampUs;
  final double x;
  final double y;
  final StylusPointerPhase phase;
  final InputSourceKind deviceKind;
  final double? pressure;
  final double? tiltRad;
  final double? orientationRad;
  final Set<StylusButton> pressedButtons;
}

/// Discrete hardware pen-action event (e.g., side button click or double-tap).
class StylusActionEvent {
  const StylusActionEvent({
    required this.button,
    required this.timestampUs,
  });

  final StylusButton button;
  final int timestampUs;
}

/// Isolated contract implemented by Flutter raw pointer adapters today and
/// native Android (Kotlin) / iOS (Swift) stylus bridges in Milestone 2.
abstract class StylusInputSource {
  StylusCapabilities get capabilities;

  Stream<StylusPointerSample> get samples;

  Stream<StylusActionEvent> get actions;

  Future<void> dispose();
}

# Native Stylus Bridge Contract (Android Kotlin / iOS Swift)

This document specifies the platform-channel contract implemented on the Dart side by [native_stylus_channel_bridge.dart](../apps/noted_flutter/lib/stylus/native_stylus_channel_bridge.dart).

> **Status**: Contract + Dart client stub implemented. Native Kotlin (Android) and Swift (iOS) plugin binaries are **not yet implemented or compiled** because Flutter SDK, JDK/Gradle, macOS/Xcode, and physical tablets are not available in this environment. When no native plugin responds, Noted automatically falls back to `FlutterPointerStylusAdapter` and keeps unsupported/unknown capabilities marked honestly.

## Channels

| Channel | Type | Purpose |
| --- | --- | --- |
| `noted/stylus_control` | `MethodChannel` | Capability handshake and runtime config |
| `noted/stylus_events` | `EventChannel` | High-frequency stylus samples & discrete button/gesture events |

## `MethodChannel` Methods (`noted/stylus_control`)

### `getCapabilities` → `Map<String, Object?>`

Native plugins **must** report `supported` only when the active OS/hardware actually exposes the capability.

```json
{
  "platformName": "android-jetpack-ink",
  "stylusDistinction": "supported",
  "pressure": "supported",
  "tilt": "supported",
  "orientation": "supported",
  "hover": "supported",
  "hardwarePalmRejection": "supported",
  "primaryButton": "unknown",
  "secondaryButton": "unknown",
  "pencilDoubleTap": "unsupported",
  "pencilSqueeze": "unsupported",
  "predictedPoints": "supported",
  "coalescedPoints": "supported",
  "limitations": ["penButtonsDependOnHardwareAndOs"]
}
```

## `EventChannel` Payloads (`noted/stylus_events`)

### Pointer Sample (`"type": "sample"`)

```json
{
  "type": "sample",
  "pointerId": 42,
  "timestampUs": 1734878400123456,
  "x": 124.5,
  "y": 310.25,
  "phase": "move",
  "deviceKind": "stylus",
  "pressure": 0.62,
  "tiltRad": 0.34,
  "orientationRad": 1.12,
  "pressedButtons": ["primary"]
}
```

- `pressure`, `tiltRad`, and `orientationRad` **must** be `null` (or omitted) when unavailable. Never emit fabricated defaults.
- Coalesced historical points should be emitted in chronological order with `"phase": "move"`.

### Discrete Button / Gesture Action (`"type": "action"`)

```json
{
  "type": "action",
  "button": "doubleTap",
  "timestampUs": 1734878400999000
}
```

Valid `button` values: `primary`, `secondary`, `eraserEnd`, `doubleTap`, `squeeze`.

## Platform Implementation Checklist

### Android (Kotlin)
- Read `MotionEvent.getHistoricalX/Y/Pressure/AxisValue` for smooth fast curves.
- Integrate `androidx.input:input-motionprediction` for predicted samples.
- Evaluate `CanvasFrontBufferedRenderer` / Jetpack Ink for active wet-ink frames.
- Map `BUTTON_STYLUS_PRIMARY` / `BUTTON_STYLUS_SECONDARY` only when reported by the device.
- Forward `FLAG_CANCELED` and `TOOL_TYPE_PALM` as `"phase": "cancel"`.

### iOS (Swift)
- Read `UIEvent.coalescedTouches(for:)` and `predictedTouches(for:)`.
- Attach `UIPencilInteraction` for Apple Pencil double-tap and Pencil Pro squeeze / barrel roll where supported.
- Map `UITouch.Type.pencil` separately from finger touches.
- Keep `force` normalized against `maximumPossibleForce` and leave `null` when unavailable.

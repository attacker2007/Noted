# Native Stylus Bridge Contract (Android Kotlin / iOS Swift)

This document specifies the platform-channel contract implemented on the Dart side by [native_stylus_channel_bridge.dart](../apps/noted_flutter/lib/stylus/native_stylus_channel_bridge.dart) and injected into the generated native runners by:

- **Android (Kotlin)**: [configure_android_project.dart](../apps/noted_flutter/tool/configure_android_project.dart) (`MainActivity.kt` + `androidx.input:input-motionprediction:1.0.1`)
- **iOS / iPadOS (Swift)**: [configure_ios_project.dart](../apps/noted_flutter/tool/configure_ios_project.dart) (`AppDelegate.swift` + `NotedStylusBridge`)

> **Fallback behavior**: Whenever no native plugin responds (e.g., widget tests or desktop previews), `NativeStylusChannelBridge` falls back cleanly to `FlutterPointerStylusAdapter` and keeps unsupported/unknown capabilities marked honestly.

## Channels

| Channel | Type | Purpose |
| --- | --- | --- |
| `noted/stylus_control` | `MethodChannel` | Capability handshake (`getCapabilities`) |
| `noted/stylus_events` | `EventChannel` | Coalesced/predicted samples, hover tilt/orientation, palm cancellation & discrete button/gesture actions |
| `noted/pdf_renderer` | `MethodChannel` | Native PDF page inspection (`inspectPdf`), rasterization (`renderPdfPage` with configurable `maxDimension`), and iOS `PDFKit` lossless vector export (`exportAnnotatedPdf`) |

## `MethodChannel` Methods (`noted/stylus_control`)

### `getCapabilities` → `Map<String, Object?>`

Native plugins report `supported` only when the active OS/hardware actually exposes the capability (and `FlutterPointerStylusAdapter` dynamically promotes sensors/buttons once real non-null measurements arrive).

- **Android (`android-motionprediction`)**: `stylusDistinction`, `hover`, `hardwarePalmRejection`, `predictedPoints`, `coalescedPoints` supported; `pressure`, `tilt`, `orientation`, `primaryButton`, `secondaryButton` start `unknown` and promote honestly on live hardware input; `pencilDoubleTap` and `pencilSqueeze` are `unsupported`.
- **iOS / iPadOS (`ios-uikit-pencil`)**: `stylusDistinction`, `pressure`, `tilt`, `orientation`, `hardwarePalmRejection`, `pencilDoubleTap`, `predictedPoints`, `coalescedPoints` supported; `hover` supported on iPad; `pencilSqueeze` supported on iOS/iPadOS 17.5+; barrel buttons are `unsupported`.

## `EventChannel` Payloads (`noted/stylus_events`)

### Batched Coalesced & Predicted Points (`"type": "coalesced"`)

```json
{
  "type": "coalesced",
  "points": [
    {
      "globalX": 124.5,
      "globalY": 310.25,
      "timestampUs": 1734878400123456,
      "pressure": 0.62,
      "tiltRad": 0.34,
      "orientationRad": 1.12
    }
  ],
  "predicted": [
    { "globalX": 127.0, "globalY": 313.5, "timestampUs": 1734878400131456 }
  ],
  "latestTiltRad": 0.34,
  "latestOrientationRad": 1.12
}
```

### Clear Predicted Tail (`"type": "clearPredicted"`)

```json
{ "type": "clearPredicted" }
```

### Palm Cancellation (`"type": "palmCancel"`)

```json
{ "type": "palmCancel" }
```

### Hover Angle Update (`"type": "hover"`)

```json
{
  "type": "hover",
  "globalX": 120.0,
  "globalY": 280.0,
  "timestampUs": 1734878400120000,
  "tiltRad": 0.28,
  "orientationRad": 1.05
}
```

### Discrete Button / Gesture Action (`"type": "action"`)

```json
{
  "type": "action",
  "button": "doubleTap",
  "timestampUs": 1734878400999000
}
```

Valid `button` values: `primary`, `secondary`, `eraserEnd`, `doubleTap`, `squeeze`.

## Platform Implementation Summary

### Android (Kotlin — `configure_android_project.dart`)
- Requests highest supported display refresh rate (120Hz/144Hz) on Android 11+ (`Build.VERSION_CODES.R`).
- Calls `View.requestUnbufferedDispatch(event)` on stylus `ACTION_DOWN` / `ACTION_POINTER_DOWN`.
- Reads `MotionEvent` historical samples (`historySize`, `getHistoricalX/Y/Pressure/AxisValue`) and converts to logical pixels (`dp`).
- Uses `androidx.input:input-motionprediction:1.0.1` (`MotionEventPredictor`) for predicted tail points (always calling `recycle()`).
- Detects `TOOL_TYPE_PALM`, `FLAG_CANCELED`, and `ACTION_CANCEL` to emit `palmCancel`.
- Emits real `AXIS_TILT` / `AXIS_ORIENTATION` only when `InputDevice.getMotionRange(...) != null`.
- Maps `KEYCODE_STYLUS_BUTTON_PRIMARY`/`SECONDARY`/`TAIL` (`308`/`309`/`311`) and `MotionEvent.ACTION_BUTTON_PRESS` (`BUTTON_STYLUS_PRIMARY`/`SECONDARY`).
- Xiaomi Smart Pen Gen 2 `PageDown`/`PageUp` keys are handled on the Dart side via `HardwareKeyboard` (skipped while typing in text fields).

### iOS / iPadOS (Swift — `configure_ios_project.dart`)
- Non-blocking `NotedStylusObservationRecognizer` (`cancelsTouchesInView = false`, simultaneous recognition enabled).
- Extracts `UIEvent.coalescedTouches(for:)` and `UIEvent.predictedTouches(for:)` for `.pencil` touches.
- Emits real normalized force, altitude (`tiltRad`), and azimuth (`orientationRad`).
- Attaches `UIPencilInteraction` for Apple Pencil double-tap (iOS 12.1+) and Apple Pencil Pro squeeze (iOS 17.5+).
- Attaches `UIHoverGestureRecognizer` (iOS 13.0+) with altitude/azimuth hover angles on iOS 16.1+.
- Emits `palmCancel` on `touchesCancelled` and `clearPredicted` on `touchesEnded`.

# Noted — Product & Technical Plan

Noted is a free, open-source, offline-first handwriting notes app for Android and iOS, designed primarily for tablets while remaining usable on phones. It combines the immediacy and simple organization of Apple Notes with practical handwriting tools and a structured, lossless note archive inspired by Nebo.

## 1. Repository State & Build Constraints (Milestone 1 Inspection)

Inspected workspace: `f:\Noted` (Windows x64)

- **Repository state**: Empty directory; not yet initialized as a Git repository.
- **Installed toolchains**:
  - Dart SDK `3.13.7`
  - Node.js `v24.12.0` / npm `11.6.2`
  - Python `3.15`
  - .NET SDK `10.0.302` / `10.0.403`
  - Rust (`rustc 1.100.1` / `cargo`)
  - Git
  - Android SDK present at `C:\Users\Dr\AppData\Local\Android\Sdk`
- **Constraints / Missing tools**:
  - Flutter SDK is **not** installed locally, so `apps/noted_flutter` cannot be compiled, analyzed, or run on this machine until Flutter is installed.
  - JDK/Gradle and `adb` are **not** on `PATH`.
  - iOS builds require macOS + Xcode.
- **Offline verification strategy**: Keep `packages/noted_core` pure Dart with **zero external pub dependencies** so the core data model, stylus capability contracts, modular I/O registry, and `.noted` v1.0.0 ZIP archive codec can be analyzed and tested offline immediately with Dart `3.13.7`.

## 2. Recommended Cross-Platform Architecture

**Choice**: **Flutter (Dart) + thin native Android (Kotlin) & iOS (Swift) stylus/ink bridge**, backed by a pure-Dart domain core (`packages/noted_core`).

| Candidate | Strengths | Weaknesses / Trade-offs | Fit for Noted |
| --- | --- | --- | --- |
| **Flutter + thin native stylus bridge** *(Recommended)* | AOT native compilation; direct 60/120 Hz custom vector canvas via Impeller/Skia without a JS bridge; native `PointerEvent` stylus metadata; single UI codebase with strong RTL, theming, and tablet layout support; straightforward open-source builds. | Needs small native Kotlin/Swift plugins for front-buffered ink, motion prediction, and OS pen gestures (e.g., Apple Pencil double-tap/squeeze). | **Best balance** of ink responsiveness, tablet UX, and single-maintainer open-source velocity. |
| React Native + Skia | Large JS/TS ecosystem; Skia rendering available. | JS/worklet bridge overhead for high-frequency stylus events; harder to keep 120 Hz long-session ink deterministic; heavier native build graph. | Good, but higher latency risk for handwriting. |
| Kotlin Multiplatform (KMP) | Direct access to Android Jetpack Ink. | Requires maintaining separate Compose and SwiftUI apps, or relying on Compose Multiplatform's less mature iOS stylus/canvas pipeline. | Doubles UI maintenance cost for an open-source project. |
| WebView / Capacitor | Fast prototyping with web technologies. | Higher input latency; inconsistent palm rejection across devices; no front-buffered rendering. | Poor fit for a fast handwriting app. |

### Module Layout

- `packages/noted_core` — Pure Dart, framework-agnostic models, `StylusInputSource` contracts, `IoFormatRegistry`, `.noted` v1.0.0 ZIP archive codec, sample fixtures, and CLI round-trip tool.
- `apps/noted_flutter` — Tablet-first, phone-responsive Flutter UI shell with Light/Dark semantic theme tokens, i18n (`en` LTR + `ar` RTL), and an honest raw `PointerEvent` stylus adapter.
- `native/` *(planned in Milestone 2)* — Thin platform plugins implementing `StylusInputSource` and low-latency ink overlays for Android (Kotlin) and iOS (Swift).

## 3. Platform-Specific Pen Input Roadmap (Not Faked in Milestone 1)

Milestone 1 exposes an isolated `StylusInputSource` interface and honest `StylusCapabilities` model. It **never** synthesizes pressure, palm rejection, or pen-button events. When hardware or the OS does not expose a button or feature, the UI can explain the limitation and offer configurable fallback actions.

### Android (Kotlin plugin — Planned)
- Read `MotionEvent` **historical samples** (`getHistoricalX/Y/Pressure/AxisValue`) so fast curves stay smooth.
- Integrate `androidx.input:input-motionprediction` for reduced perceived stroke latency.
- Evaluate **front-buffered rendering** (`CanvasFrontBufferedRenderer` / Jetpack Ink) for active wet ink.
- Map `BUTTON_STYLUS_PRIMARY` and `BUTTON_STYLUS_SECONDARY` bitmasks to configurable `StylusAction` values when exposed by the stylus and OEM.
- Respect OS palm rejection signals (`FLAG_CANCELED`, `TOOL_TYPE_PALM`, `MotionEvent.TOOL_TYPE_STYLUS` vs. `TOOL_TYPE_FINGER`) and allow configurable touch-drawing fallback.

### iOS (Swift plugin — Planned)
- Consume `UIEvent` **coalesced touches** (accuracy) and **predicted touches** (low latency).
- Support `UIPencilInteraction` for Apple Pencil double-tap and Apple Pencil Pro squeeze / barrel roll where the device and iPadOS version expose them.
- Support Apple Pencil hover on compatible iPads.
- Rely on UIKit/Metal hardware-assisted palm rejection and `UITouch.Type.pencil` separation.

## 4. Modular Import / Export Boundaries

All formats sit behind `packages/noted_core` interfaces:

- `NoteExporter` — Converts a `NoteDocument` (and optional preserved assets) into an `ExportedPayload`.
- `NoteImporter` — Parses archive bytes into an `ImportedNoteResult` containing the editable `NoteDocument`, preserved binary assets, format version, and non-fatal warnings.
- `IoFormatRegistry` — Central lookup table mapping format IDs and file extensions to registered exporters/importers.

Milestone 1 registers **only** `NotedArchiveCodec` (`.noted` v1.0.0). Future formats plug into `IoFormatRegistry` without changing core note models or UI navigation:
- **PDF export** (planned) — Render vector strokes + page backgrounds to multi-page PDF.
- **PNG export** (planned) — Rasterize a note page at configurable DPI.
- **PDF & image import** (planned) — Store original bytes losslessly under `assets/` inside `.noted` and reference them via `PageBackground(type: PageBackgroundType.asset, ...)`.

## 5. Non-Goals (Explicitly Excluded)

Unless explicitly requested later, Noted will **not** include:
- Cloud sync or mandatory accounts
- Paid subscriptions or paywalls
- Telemetry or analytics
- AI handwriting/summarization services

## 6. Milestone Roadmap

1. **Milestone 1 — Foundation & Archive Round-Trip** *(Completed)*
   - Repo inspection, architecture plan, and `.noted` v1.0.0 spec.
   - Pure-Dart `noted_core` package with honest stylus interfaces, `IoFormatRegistry`, zero-dependency ZIP-backed `.noted` codec, unit tests, and round-trip CLI.
   - Minimal tablet-friendly, phone-responsive Flutter shell with Light/Dark themes and `en`/`ar` RTL i18n.
2. **Milestone 2 — First Usable Handwriting Canvas** *(Current — Dart core verified; Flutter UI needs SDK & tablet testing)*
   - Editable pen and highlighter strokes using real pointer input (pressure applied only when reported; unavailable sensors stay `null`).
   - Undo/redo stacks, pan/zoom navigation with multi-touch draft cancellation, and optional stylus-only drawing mode.
   - Save and reopen notes using `NoteArchiveStore` (`DirectoryNoteArchiveStore` / `MemoryNoteArchiveStore`) and the existing `.noted` v1.0.0 archive.
   - Native Kotlin/Swift bridges (historical/coalesced/predicted points, front-buffered low-latency ink, pen buttons, Apple Pencil gestures, OS palm cancellation) remain **planned** and are **not** claimed in Milestone 2.
3. **Milestone 3 — Local Offline Persistence & Organization** *(Current — Dart core verified; Flutter UI needs SDK & device testing)*
   - Backup-friendly `library.json` index (atomic temp-write + replace) paired with one self-contained `notes/<id>.noted` v1.0.0 archive per note via `LocalLibraryRepository`.
   - Notebook & note create, rename, reorder, move, normalized tags, case-insensitive local search, soft-delete Trash/Restore (with deleted-notebook fallback), permanent delete/empty trash, and page add/delete/reorder.
   - Flutter app shell currently uses an isolated `Directory.systemTemp/noted_local_library` default (with memory fallback) so it stays zero-plugin; swap to the OS app-documents path once Flutter + platform plugins are added.
4. **Milestone 4 — PDF/PNG Export & PDF/Image Import** *(Current — Dart core verified; Flutter UI needs SDK & native PDF rendering)*
   - Registered `PdfNoteExporter` (PDF 1.4 vector strokes, `ExtGState` alpha, PNG/JPEG `XObject` backgrounds), `PngNoteExporter` (pure-Dart RGBA rasterizer with single-pass highlighter compositing), `PdfNoteImporter` (page count & `/MediaBox` inspection), and `ImageNoteImporter` (PNG/JPEG) in `IoFormatRegistry.defaultRegistry()`.
   - Original imported PDF and image bytes are preserved verbatim inside `.noted` under `assets/` across edits, saves, and reloads via `LocalLibraryRepository`.
   - Honest limitations: merging arbitrary external PDF page content streams and visually rendering imported PDF pages require native PDFKit/PdfRenderer integration; the Flutter shell uses a local-path dialog until an OS file-picker plugin is added.
5. **Milestone 5 — Editing Tools, Gestures & Pen-Button Customization** *(Current — Dart core verified; Flutter UI & native plugins await SDK/hardware)*
   - Whole-stroke and partial-stroke erasing (`splitStrokeByEraserSegment` preserving exact nullable sensors & 1 undo step per swipe).
   - Freehand lasso selection with drag-to-move, recolor, scale, duplicate, delete, and multi-touch cancellation.
   - Configurable `StylusActionConfig` (`withBinding`, JSON serialization), honest capability-gated dispatch, inverted-stylus auto-eraser, and Flutter pen-button settings UI.
   - Platform channel contract ([NATIVE_STYLUS_BRIDGE.md](NATIVE_STYLUS_BRIDGE.md)) + `NativeStylusChannelBridge` with automatic fallback to `FlutterPointerStylusAdapter`. Compiled Kotlin/Swift plugins remain pending Flutter SDK, JDK/Gradle, macOS/Xcode, and physical tablets.

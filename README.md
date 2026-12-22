# Noted

Noted is a free, open-source, offline-first handwriting notes app for Android and iOS, designed primarily for tablets while staying usable on phones.

No cloud sync, accounts, subscriptions, analytics, or AI features are included.

> **Current release**: **`v0.1.0-beta.2`** (preview beta — includes native file picker, Save-As export, auto-save, dark-mode smart ink, swipe page navigation, floating selection bar, long-press radial quick wheel, collapsible sidebar, and Settings sheet). See [CHANGELOG.md](CHANGELOG.md).

## Repository Layout

```text
f:\Noted\
├── docs/
│   ├── PLAN.md              # Architecture recommendation, platform pen roadmap & milestones
│   └── ARCHIVE_FORMAT.md    # Formal .noted v1.0.0 ZIP archive specification
├── packages/
│   └── noted_core/          # Pure Dart core (zero external dependencies)
│       ├── lib/             # Models, StylusInputSource, CanvasEditSession, NoteArchiveStore, .noted codec
│       ├── bin/             # Sample .noted round-trip CLI
│       └── test/            # Self-contained unit test suites
└── apps/
    └── noted_flutter/       # Tablet-first, phone-responsive Flutter UI & interactive ink canvas
```

## Build & Run Instructions

### 1. Run Pure Dart Core Checks (Works Right Now Locally)

Requires Dart SDK `>=3.5.0` (verified locally on Windows x64 with Dart `3.13.7`, zero external dependencies).

```powershell
cd f:\Noted\packages\noted_core
dart pub get --offline
dart analyze
dart run test/noted_core_test.dart
dart run test/canvas_session_test.dart
dart run test/library_repository_test.dart
dart run test/io_formats_test.dart
dart run test/editing_tools_test.dart
dart run bin/roundtrip_sample.dart --out ..\..\scratch\sample.noted
dart run bin/export_sample.dart --out-dir ..\..\scratch
```

### 2. Run on Android Tablets / Phones (Windows or macOS)

Flutter SDK and JDK/Gradle are **not** installed in the current environment, though Android SDK exists at `C:\Users\Dr\AppData\Local\Android\Sdk`.

1. Install **Flutter SDK** (`>=3.24.0`) and add `flutter\bin` to `PATH`.
2. Install **Android Studio** (or JDK 17 + Android Command-line Tools) and configure environment variables:
   ```powershell
   $env:ANDROID_HOME = "C:\Users\Dr\AppData\Local\Android\Sdk"
   $env:PATH += ";$env:ANDROID_HOME\platform-tools"
   flutter doctor --android-licenses
   flutter doctor
   ```
3. Generate the official Android runner (first time only), analyze, and run on a connected Android tablet (with USB debugging enabled):
   ```powershell
   cd f:\Noted\apps\noted_flutter
   flutter create --platforms=android,ios .
   flutter pub get
   flutter analyze
   flutter devices
   flutter run -d <android-device-id>
   ```

### 3. Run on iPad / iPhone (Requires macOS + Xcode)

iOS builds cannot be compiled on Windows.

1. On a Mac with **Xcode** and **Flutter SDK** (`>=3.24.0`) installed:
   ```bash
   cd apps/noted_flutter
   flutter create --platforms=android,ios .
   flutter pub get
   flutter analyze
   ```
2. Open `apps/noted_flutter/ios/Runner.xcworkspace` in Xcode, select your Apple Development team under **Signing & Capabilities**, and trust the developer certificate on your iPad if needed.
3. Run on your iPad or simulator:
   ```bash
   flutter devices
   flutter run -d <ipad-device-id>
   ```

## Implemented vs. Planned Features

| Area | Feature | Status |
| --- | --- | --- |
| Architecture | Product/technical plan & platform pen roadmap ([docs/PLAN.md](docs/PLAN.md)) | **Implemented (M1)** |
| Native Archive | Versioned `.noted` v1.0.0 ZIP format spec ([docs/ARCHIVE_FORMAT.md](docs/ARCHIVE_FORMAT.md)) | **Implemented (M1)** |
| Native Archive | Lossless export/import round-trip, CRC-32 checks, path-traversal safety, SemVer gating | **Verified locally (M1)** |
| Storage | `NoteArchiveStore` (`MemoryNoteArchiveStore` + atomic `DirectoryNoteArchiveStore`) | **Verified locally (M2)** |
| Canvas Core | `CanvasEditSession` (pen/highlighter strokes, honest nullable pressure, undo/redo, pan/zoom & multi-touch draft cancellation) | **Verified locally (M2)** |
| Canvas UI | `InteractiveNoteCanvas` & `InkCanvasPainter` (pen/highlighter, colors/widths, undo/redo, pinch-zoom/pan, wheel zoom, page nav, Save/Reopen `.noted`) | **Implemented (M2 source; needs Flutter SDK to compile/run)** |
| Local Library | `LocalLibraryRepository` (`library.json` index + atomic `notes/<id>.noted` archives) | **Verified locally (M3)** |
| Organization | Notebook/note create, rename, reorder, move, tags, local search, Trash/Restore, permanent delete | **Verified locally (M3)** |
| Page Management | Add, delete (with last-page guard), and reorder pages persisted in `.noted` | **Verified locally (M3)** |
| App Shell | Tablet split view (`>= 720dp`) + phone drawer, Light/Dark themes, `en` LTR / `ar` RTL i18n, search/tag chips/trash UI, honest Stylus Probe | **Implemented (M1–M3 source; needs Flutter SDK to compile/run)** |
| Platform Storage Path | Wiring OS app-documents directory instead of `Directory.systemTemp` fallback | **Planned (requires Flutter SDK + platform path)** |
| Native Pen Bridge | Android Kotlin plugin (historical/coalesced/predicted points, front-buffered low-latency ink, stylus buttons, OS palm cancellation) | **Planned (not implemented)** |
| Native Pen Bridge | iOS Swift plugin (coalesced/predicted touches, `UIPencilInteraction` double-tap/squeeze, hover, hardware palm rejection) | **Planned (not implemented)** |
| Export | Export note or page to **PDF** (`PdfNoteExporter`, PDF 1.4 vector strokes, highlighter alpha, PNG/JPEG background XObjects) | **Verified locally (M4 core; UI wired)** |
| Export | Export note page to **PNG** (`PngNoteExporter`, RGBA rasterizer, single-pass highlighter alpha, PNG background compositing) | **Verified locally (M4 core; UI wired)** |
| Import | Import **PNG / JPEG** as proportional page backgrounds (original bytes preserved verbatim in `assets/`) | **Verified locally (M4 core; UI wired)** |
| Import | Import **PDF** preserving original bytes verbatim in `assets/` (page count & `/MediaBox` extracted) | **Verified locally (M4 core; UI wired)** |
| PDF Preview / Merge | Visual rendering of imported PDF pages on canvas & merging external PDF streams during export | **Planned (requires native PDFKit/PdfRenderer)** |
| OS File Picker | Native Android/iOS file chooser dialog (currently local file path dialog in Flutter shell) | **Planned (requires Flutter plugin)** |
| Editing & Gestures | Whole-stroke & partial-stroke eraser (vector splitting preserving nullable sensors, 1 undo step per swipe) | **Verified locally (M5 core; UI wired)** |
| Editing & Gestures | Lasso selection (ray-casting polygon, drag-to-move, recolor, scale, duplicate, delete, multi-touch cancel) | **Verified locally (M5 core; UI wired)** |
| Pen Customization | Configurable `StylusActionConfig` (`withBinding`, JSON round-trip), honest capability gating, inverted-stylus eraser, Flutter settings UI | **Verified locally (M5 core; UI wired)** |
| Native Bridge Spec | `noted/stylus_control` & `noted/stylus_events` contract ([docs/NATIVE_STYLUS_BRIDGE.md](docs/NATIVE_STYLUS_BRIDGE.md)) + Dart channel client with fallback | **Contract & Dart client implemented (M5)** |
| Native Pen Plugins | Compiled Android Kotlin & iOS Swift plugins (historical/predicted points, front-buffered ink, `UIPencilInteraction`) | **Planned (requires Flutter SDK + Android Studio / Xcode + tablets)** |

## Publishing on GitHub

This repository includes GitHub Actions workflows for CI ([.github/workflows/ci.yml](.github/workflows/ci.yml)) and tag-triggered pre-releases ([.github/workflows/release.yml](.github/workflows/release.yml)). Once you create an empty GitHub repository:

```powershell
cd f:\Noted
git remote add origin https://github.com/<your-username>/<your-repo>.git
git push -u origin main
git push origin v0.1.0-beta.2
```

Pushing `v0.1.0-beta.1` automatically runs the `noted_core` checks, builds a debug-signed Android preview APK, attaches `sample.noted`, and creates a GitHub Pre-release.

## License

Licensed under the [MIT License](LICENSE).

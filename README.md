# Noted

Noted is a free, open-source, offline-first handwriting notes app for Android and iOS, designed primarily for tablets while staying usable on phones.

No cloud sync, accounts, subscriptions, analytics, or AI features are included.

> **Current release**: **`v0.1.0-beta.3`** (final preview beta ahead of `v0.1.0` — includes native Android/iOS stylus & PDF bridges, page templates, unlimited canvas mode, high-DPI/vector annotated PDF & PNG export, native file picker, Save-As export, auto-save, persisted settings, dark-mode smart ink, keyboard shortcuts, swipe page navigation, floating selection bar, long-press radial quick wheel, collapsible sidebar, Settings sheet, and full responsive/RTL polish). See [CHANGELOG.md](CHANGELOG.md).

## Repository Layout

```text
Noted/
├── docs/
│   ├── PLAN.md              # Architecture recommendation, platform pen roadmap & milestones
│   ├── ARCHIVE_FORMAT.md    # Formal .noted v1.0.0 ZIP archive specification
│   └── NATIVE_STYLUS_BRIDGE.md # Platform-channel contract (Android Kotlin / iOS Swift)
├── packages/
│   └── noted_core/          # Pure Dart core (zero external dependencies)
│       ├── lib/             # Models, StylusInputSource, CanvasEditSession, NoteArchiveStore, .noted codec
│       ├── bin/             # Sample .noted round-trip & export CLIs
│       └── test/            # Self-contained unit test suites
└── apps/
    └── noted_flutter/       # Tablet-first, phone-responsive Flutter UI & interactive ink canvas
```

## Build & Run Instructions

### 1. Run Pure Dart Core Checks

Requires Dart SDK `>=3.5.0` and no external packages from the package under test.

```powershell
cd packages/noted_core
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

1. Install **Flutter SDK** (`>=3.24.0`) and add `flutter\bin` to `PATH`.
2. Install **Android Studio** (or JDK 17 + Android Command-line Tools), configure the Android SDK in Android Studio, and set `ANDROID_HOME` to your SDK directory:
   ```powershell
   $env:ANDROID_HOME = "<path-to-your-android-sdk>"
   $env:PATH += ";$env:ANDROID_HOME\platform-tools"
   flutter doctor --android-licenses
   flutter doctor
   ```
3. Generate the official Android runner (first time only), configure the native stylus/PDF bridge, analyze, and run on a connected Android tablet (with USB debugging enabled):
   ```powershell
   cd apps/noted_flutter
   flutter create --platforms=android,ios --org io.github.attacker2007 .
   dart tool/configure_android_project.dart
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
   flutter create --platforms=ios --org io.github.attacker2007 .
   dart tool/configure_ios_project.dart
   flutter pub get
   flutter analyze
   ```
2. Open `apps/noted_flutter/ios/Runner.xcworkspace` in Xcode, select your Apple Development team under **Signing & Capabilities**, and trust the developer certificate on your iPad if needed.
3. Run on your iPad or simulator:
   ```bash
   flutter devices
   flutter run -d <ipad-device-id>
   ```

## Implemented Features

| Area | Feature | Status |
| --- | --- | --- |
| Architecture | Product/technical plan & platform pen roadmap ([docs/PLAN.md](docs/PLAN.md)) | **Implemented** |
| Native Archive | Versioned `.noted` v1.0.0 ZIP format spec ([docs/ARCHIVE_FORMAT.md](docs/ARCHIVE_FORMAT.md)) | **Implemented** |
| Native Archive | Lossless export/import round-trip, CRC-32 checks, path-traversal safety, SemVer gating | **Verified** |
| Storage | `NoteArchiveStore` (`MemoryNoteArchiveStore` + atomic `DirectoryNoteArchiveStore`) | **Verified** |
| Canvas Core | `CanvasEditSession` (pen/highlighter strokes, honest nullable pressure, undo/redo, pan/zoom, multi-touch draft cancellation, `committedRevision`) | **Verified** |
| Canvas UI | `InteractiveNoteCanvas` & `InkCanvasPainter` (two-layer `RepaintBoundary`, dark-mode smart ink, swipe page flip, radial quick wheel, page templates, unlimited canvas) | **Verified** |
| Local Library | `LocalLibraryRepository` (`library.json` index + atomic `notes/<id>.noted` archives) | **Verified** |
| Organization | Notebook/note create, rename, reorder, move, tags, local search, Trash/Restore, permanent delete | **Verified** |
| Page Management | Add, delete (with last-page guard), reorder, templates (`Blank`/`Ruled`/`Ruled + margin`/`Grid`/`Dot`/`Cornell`), unlimited canvas, insert image page | **Verified** |
| App Shell | Tablet split view (`>= 720dp`) + phone drawer, Light/Dark themes, `en` LTR / `ar` RTL i18n, persisted `AppSettings`, keyboard shortcuts, honest Stylus Probe | **Verified** |
| Platform Storage Path | OS app-documents directory via `path_provider` (with IO/memory fallback) | **Implemented** |
| Native Pen Bridge | Android Kotlin plugin (`MotionEventPredictor`, historical coalesced points, unbuffered dispatch, 120Hz+ refresh rate, stylus buttons, OS palm cancellation, real tilt/orientation) | **Implemented & CI-built** |
| Native Pen Bridge | iOS Swift plugin (coalesced/predicted touches, `UIPencilInteraction` double-tap/squeeze, `UIHoverGestureRecognizer`, hardware palm cancellation) | **Implemented & CI-built** |
| Export | Export note or page to **PDF** (`PdfNoteExporter` with high-DPI rasterized PDF backgrounds on Android, plus lossless native `PDFKit` vector composition on iOS via `exportAnnotatedPdf`) | **Verified** |
| Export | Export note page to **PNG** (`PngNoteExporter`, RGBA rasterizer, single-pass highlighter alpha, PNG/transcoded-JPEG/high-DPI-PDF background compositing) | **Verified** |
| Import | Import **PNG / JPEG** as proportional page backgrounds or insert image pages into existing notes (original bytes preserved verbatim in `assets/`) | **Verified** |
| Import | Import **PDF** preserving original bytes verbatim in `assets/` (page count & `/MediaBox` extracted) | **Verified** |
| PDF Preview | Visual rendering of imported PDF pages on canvas via native Android `PdfRenderer` / iOS `PDFKit` | **Implemented & CI-built** |
| OS File Picker | Native Android/iOS/Desktop/Web file chooser & Save-As dialog via `file_picker` | **Implemented** |
| Editing & Gestures | Whole-stroke & partial-stroke eraser (vector splitting preserving nullable sensors, 1 undo step per swipe) | **Verified** |
| Editing & Gestures | Lasso selection (ray-casting polygon, drag-to-move, floating action bar: recolor, scale, duplicate, delete, multi-touch cancel) | **Verified** |
| Pen Customization | Configurable `StylusActionConfig` (`withBinding`, JSON round-trip), inverted-stylus eraser, Xiaomi Pad 6 `PageDown`/`PageUp` support, Flutter settings UI | **Verified** |
| Native Bridge Spec | `noted/stylus_control`, `noted/stylus_events` & `noted/pdf_renderer` contract ([docs/NATIVE_STYLUS_BRIDGE.md](docs/NATIVE_STYLUS_BRIDGE.md)) + Dart channel client with fallback | **Implemented** |

## Publishing on GitHub

This repository includes GitHub Actions workflows for CI ([.github/workflows/ci.yml](.github/workflows/ci.yml)) and tag-triggered releases ([.github/workflows/release.yml](.github/workflows/release.yml)).

After configuring the `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD` repository secrets, push a tag that matches the semantic version in `apps/noted_flutter/pubspec.yaml`:

```powershell
git remote add origin https://github.com/<your-username>/<your-repo>.git
git push -u origin main
git push origin v<release-version>
```

Pushing a prerelease tag such as `v0.1.0-beta.3` runs the `noted_core` checks, builds a release-signed Android APK, attaches `sample.noted`, and creates a GitHub prerelease. A final semantic-version tag creates a normal GitHub release.

## License

Licensed under the [MIT License](LICENSE).

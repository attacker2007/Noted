# Changelog

All notable changes to Noted are documented in this file.
Versioning follows [Semantic Versioning](https://semver.org/).

## [0.1.0-beta.3] - 2026-12-24

**Final preview beta** ahead of `v0.1.0`, completing native Android/iOS bridges, page templates, unlimited canvas mode, high-DPI/vector annotated PDF & PNG export, keyboard shortcuts, and full desktop/mobile/RTL UI polish.

### Added
- **Native Android & iOS stylus & PDF bridges** ([configure_android_project.dart](apps/noted_flutter/tool/configure_android_project.dart), [configure_ios_project.dart](apps/noted_flutter/tool/configure_ios_project.dart)):
  - Android: `MotionEventPredictor` predicted points, coalesced historical samples, unbuffered dispatch, 120Hz+ refresh rate request, stylus barrel buttons, OS palm cancellation, real tilt/orientation, and `PdfRenderer` page inspection/rasterization with configurable `maxDimension`.
  - iOS / iPadOS: coalesced & predicted touches, `UIPencilInteraction` double-tap/squeeze, `UIHoverGestureRecognizer`, hardware palm cancellation, `PDFKit` page inspection/rasterization, and **lossless native vector `exportAnnotatedPdf`** preserving original PDF text/graphics underneath vector ink strokes.
- **Page templates & Nebo-style unlimited canvas**: `Blank`, `Ruled`, `Ruled + margin`, `Grid`, `Dot grid`, and `Cornell` layouts (RTL-aware), `Apply to all pages`, `Save as default`, and auto-expanding unlimited pages persisted losslessly in `.noted` archives and exported to PDF/PNG.
- **Insert image page into existing notes**: append PNG/JPEG pages directly from the Page Layout sheet or bottom page controls via `insertImagePageViaPicker()`.
- **Annotated PDF & JPEG export backgrounds**: high-DPI (`3072px`) rasterized PDF backgrounds on Android and Flutter JPEG-to-PNG transcoding via `renderedPageBackgrounds`.
- **Persisted app settings**: `AppSettings` (`settings.json` atomic writes) restores theme, language, paper mode, default page layout/mode, pen/highlighter colors & widths, eraser settings, stylus button bindings, and last selected notebook/note across all mutations.
- **Hardware keyboard shortcuts**: `Ctrl/Cmd+Z`, `Ctrl/Cmd+Shift+Z` / `Ctrl/Cmd+Y`, `Ctrl/Cmd+S`, `Delete`/`Backspace` (selection), and `Escape` (clear selection).
- **Web & Flutter 3.50+ compatibility**: `file_picker: ^13.0.0`, `.withOpacity(...)` compatibility, and conditional `dart:io` imports.

### Fixed
- **Immediate canvas repaint & refit**: added `CanvasEditSession.committedRevision` so Undo, Redo, layout template switches, Unlimited toggle, selection transforms, and page switches repaint immediately without touching the canvas again.
- **Kotlin cache size check**: changed `cachedFile.length().toInt() != pdfBytes.size` to `Long` comparison.
- **Responsive, RTL & UI polish**: fixed compact phone AppBar overflow (tooltipped save-state dot), prevented bottom page/zoom pill overlap with compact `< 1 / 2 > ⋮` menu, fixed RTL double-mirroring of Material rounded chevrons/arrows, fixed BiDi `#tag` ordering in RTL, added trailing-edge scroll fade overlays on the toolbar and tag filter chips, widened desktop sidebar (`292px`), fixed singular/plural grammar (`1 page · 0 strokes` and Arabic forms), shortened Edit tags dialog label, and ensured consistent start alignment inside the Stylus Input Probe panel.
- **Long-press radial quick wheel**: swipe-and-release mode with hold progress ring, drift tolerance, and stray-dot cancellation.
- **Live stylus capabilities in Settings**: sidebar Settings shortcut now passes live `capabilitiesNotifier`.

### Verified
- `noted_core`: `dart analyze` (0 issues) + 5 test suites (44/44 passed).
- `noted_flutter`: `flutter analyze` (0 issues) + widget/unit tests (9/9 passed).
- Live browser UI test across `1280x800` Light/Dark/Arabic RTL and `390x844` Light/Dark (0 console errors).

## [0.1.0-beta.2] - 2026-12-22

UX polish, crash fixes, native file picker, auto-save, and Nebo-style dark-mode ink.

### Fixed
- **Crash when editing tags or canceling import**: replaced inline `TextEditingController` disposal in `finally` blocks with a dedicated `TextPromptDialog` `StatefulWidget` that disposes its controller inside `State.dispose()`.
- **Black/dark ink invisible in Dark Mode**: added pure-Dart `adaptInkColorForDisplay` so dark ink renders crisp light/white on dark paper without altering stored `.noted` or exported PDF/PNG colors.
- **Persistent storage path**: wired `path_provider` (`getApplicationDocumentsDirectory()/noted_library`) with automatic fallback to `Directory.systemTemp` for tests.
- **Smooth Android updates & package identity**: set permanent Android application ID (`io.github.attacker2007.noted`), display name (`Noted`), and permanent release signing via GitHub Secrets so future releases update cleanly in-place without package conflicts. *(One-time step: uninstall `v0.1.0-beta.1` before installing `v0.1.0-beta.2`, since `v0.1.0-beta.1` used `com.example.noted_flutter` with a temporary CI debug key.)*

### Added
- **Native OS file manager import & Save-As export** (`file_picker: ^13.0.0`): pick `.pdf`, `.png`, `.jpg`, `.jpeg`, and `.noted` via the system file picker, and choose where to save exported PDF, PNG, and `.noted` files (cancel exits cleanly).
- **Collapsible, cleaner left panel**: hide/show the tablet sidebar (`menu_open`/`menu`) with note count badges, Import & Settings buttons, and cleaner spacing.
- **Dedicated Settings bottom sheet**: quick access to Stylus-only drawing, Auto-save, Long-press quick wheel, Inverted stylus eraser, Dark-mode paper preference (`Follow theme` vs `White paper`), `Keep PDFs & images on white paper`, Theme, Language (`en`/`ar`), Pen Button Actions, and Stylus Diagnostics.
- **Quick Stylus-only toggle** directly in the canvas top bar.
- **Swipe to switch pages**: horizontal swipe in Navigate mode, finger swipe when Stylus-only is on, two-finger horizontal swipe near fit-page zoom, and swiping the page indicator pill (RTL-aware).
- **Floating selection action pill**: appears directly beside lassoed ink with Recolor swatches, Scale `-`/`+`, Duplicate, Delete, and Clear.
- **Long-press radial quick wheel**: hold still (`450ms`) on the canvas to open a circular shortcut wheel for colors, Pen, Eraser, Import, and Add Page (toggleable in Settings).
- **Debounced Auto-save** (`1.2s`, default on) with automatic flush on note/notebook switch and subtle `Saving…` / `Saved` / `Unsaved` pill.

## [0.1.0-beta.1] - 2026-12-22

First open-source preview beta release (Milestones 1–5).

### Added
- **Architecture & specs**: [docs/PLAN.md](docs/PLAN.md), [docs/ARCHIVE_FORMAT.md](docs/ARCHIVE_FORMAT.md) (`.noted` v1.0.0), and [docs/NATIVE_STYLUS_BRIDGE.md](docs/NATIVE_STYLUS_BRIDGE.md).
- **Native `.noted` v1.0.0 ZIP archive** (`packages/noted_core`): zero-dependency encoder/decoder preserving editable vector strokes, nullable raw stylus metadata, pages, and verbatim `assets/` binaries, with CRC-32 checks, path-traversal protection, and SemVer major-version gating.
- **Handwriting canvas engine**: `CanvasEditSession`, `CanvasViewport`, honest pressure scaling (`computeStrokeWidthPt`), pen/highlighter/navigate modes, undo/redo, multi-touch pinch-zoom/pan draft cancellation, and optional stylus-only drawing mode.
- **Local offline library & organization**: `LocalLibraryRepository` pairing atomic `library.json` index writes with `notes/<id>.noted` archives; notebook/note create, rename, reorder, move, normalized tags, case-insensitive local search, Trash/Restore, permanent delete/empty trash, and page add/delete/reorder.
- **Import / Export**:
  - Vector PDF 1.4 export (`PdfNoteExporter`) with `ExtGState` highlighter alpha and embedded PNG/JPEG `XObject` backgrounds.
  - Pure-Dart RGBA PNG export (`PngNoteExporter`) with single-pass highlighter compositing and PNG background compositing.
  - PNG/JPEG image import (`ImageNoteImporter`) and PDF import (`PdfNoteImporter`) preserving original bytes verbatim inside `.noted` under `assets/`.
- **Editing tools & pen customization**: whole-stroke and partial-stroke eraser (vector splitting preserving nullable sensors, 1 undo step per swipe), ray-casting lasso selection (drag-to-move, recolor, scale, duplicate, delete), inverted-stylus auto-eraser, configurable `StylusActionConfig` with honest capability gating, and `NativeStylusChannelBridge` client with automatic fallback to `FlutterPointerStylusAdapter`.
- **Flutter app shell** (`apps/noted_flutter`): tablet split view (`>= 720dp`) + phone drawer, Light/Dark semantic theme tokens, and `en` (LTR) / `ar` (RTL) localization.
- **GitHub Actions**: CI workflow (`ci.yml`) and tag-triggered pre-release workflow (`release.yml`).

### Known Beta Limitations
- `apps/noted_flutter` has not yet been tested on physical Android tablets or iPads.
- Default library storage in `WorkspaceController` currently points to `Directory.systemTemp/noted_local_library` until the OS app-documents directory is wired via a platform path plugin.
- Compiled native Android (Kotlin) and iOS (Swift) stylus plugins (historical/coalesced/predicted points, front-buffered low-latency ink, `UIPencilInteraction` double-tap/squeeze, OS palm cancellation) are **not** included yet.
- Visual preview rendering of imported PDF page contents and merging external PDF content streams on export require native PDFKit/PdfRenderer integration.
- File import in the Flutter shell uses a local-path dialog until an OS file-picker plugin is added.
- GitHub release APKs in this beta are debug-signed preview builds.

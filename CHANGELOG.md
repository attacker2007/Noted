# Changelog

All notable changes to Noted are documented in this file.
Versioning follows [Semantic Versioning](https://semver.org/).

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

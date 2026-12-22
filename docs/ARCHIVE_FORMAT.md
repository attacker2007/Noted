# Noted Archive Format Specification (`.noted` v1.0.0)

The `.noted` archive format is a versioned, open, self-contained container designed for lossless backup, sharing, and re-import of editable Noted documents. It preserves vector handwriting strokes, raw nullable stylus metadata, page structure, and original imported assets (such as PDFs or images in future milestones).

## 1. Container Format

- **Extension**: `.noted`
- **MIME type**: `application/vnd.noted.archive+zip`
- **Container**: Standard ZIP archive (PKWARE APPNOTE compatible)
- **Filename encoding**: UTF-8 (general-purpose bit flag `0x0800`)
- **Compression**:
  - Method `8` (raw RFC-1951 DEFLATE) when smaller than uncompressed bytes and supported by the runtime.
  - Method `0` (STORE) otherwise.
- **Integrity**: IEEE 802.3 CRC-32 and uncompressed byte length are recorded and verified for every entry on import.

## 2. Archive Layout

```text
example-note.noted
├── manifest.json            # Format identifier, SemVer version, index of pages & assets
├── note.json                # Note metadata and ordered page descriptors
├── pages/
│   ├── <page-id-1>.json     # Vector strokes for page 1
│   └── <page-id-2>.json     # Vector strokes for page 2
└── assets/                  # Optional preserved original binaries (PDFs, PNGs, etc.)
    └── <asset-id>.<ext>
```

All JSON files are UTF-8 encoded. Timestamps use ISO 8601 UTC strings (e.g. `2026-12-22T13:30:00.000Z`). Page dimensions and stroke coordinates use typographic points (`pt`, 1/72 inch).

## 3. File Schemas

### 3.1 `manifest.json`

```json
{
  "format": "noted-archive",
  "formatVersion": "1.0.0",
  "createdAt": "2026-12-22T13:30:00.000Z",
  "updatedAt": "2026-12-22T13:35:00.000Z",
  "generator": "noted_core/0.1.0",
  "noteId": "note-sample-001",
  "pageIds": ["page-001", "page-002"],
  "assets": [
    {
      "id": "asset-001",
      "archivePath": "assets/asset-001.pdf",
      "mimeType": "application/pdf",
      "byteLength": 123456,
      "originalFileName": "lecture-notes.pdf"
    }
  ],
  "extensions": {}
}
```

- `format` **must** equal `"noted-archive"`.
- `formatVersion` **must** be a valid SemVer string (`MAJOR.MINOR.PATCH`).
- `extensions` is reserved for future optional metadata; unknown keys are ignored by v1 readers.

### 3.2 `note.json`

```json
{
  "id": "note-sample-001",
  "notebookId": "nb-getting-started",
  "title": "Sample Handwriting Note",
  "createdAt": "2026-12-22T13:30:00.000Z",
  "updatedAt": "2026-12-22T13:35:00.000Z",
  "tags": ["sample", "milestone-1"],
  "pages": [
    {
      "id": "page-001",
      "index": 0,
      "widthPt": 595.0,
      "heightPt": 842.0,
      "background": {
        "type": "ruled",
        "assetId": null,
        "assetPageIndex": null
      },
      "strokesFile": "pages/page-001.json"
    }
  ]
}
```

Supported `background.type` values in v1.0.0:
- `blank`
- `ruled`
- `grid`
- `dot`
- `asset` (references an entry in `manifest.json -> assets` by `assetId` and optional 0-based `assetPageIndex`).

### 3.3 `pages/<page-id>.json`

```json
{
  "pageId": "page-001",
  "coordinateUnit": "pt",
  "strokes": [
    {
      "id": "stroke-001",
      "layerId": "layer-default",
      "createdAt": "2026-12-22T13:31:00.000Z",
      "tool": {
        "kind": "pen",
        "colorArgb": 4280163870,
        "baseWidthPt": 2.2,
        "opacity": 1.0
      },
      "inputSource": "stylus",
      "hasRealPressure": true,
      "hasRealTilt": true,
      "points": [
        {
          "x": 72.0,
          "y": 140.0,
          "tMs": 0.0,
          "pressure": 0.42,
          "tiltRad": 0.35,
          "orientationRad": 1.1
        }
      ]
    }
  ]
}
```

- `tool.kind`: `pen`, `highlighter`, or `eraserPath`.
- `inputSource`: `stylus`, `invertedStylus`, `touch`, `mouse`, or `unknown`.
- `hasRealPressure` / `hasRealTilt`: Explicit flags indicating whether the capturing device/OS actually reported those sensors.
- `pressure`, `tiltRad`, `orientationRad` are **nullable** and omitted from JSON when unavailable; readers must **not** fabricate fake values.

### 3.4 `assets/<asset-id>.<ext>`

Raw binary files stored verbatim (for example, an original imported PDF or PNG). Asset paths must begin with `assets/` and match `AssetRef.archivePath` and `AssetRef.byteLength` in `manifest.json`.

## 4. Versioning & Compatibility Rules

Semantic Versioning (`MAJOR.MINOR.PATCH`) applies to `manifest.json -> formatVersion`:

- **Major mismatch** (e.g., `2.0.0` opened by a `1.x` reader): **Rejected** with `UnsupportedArchiveVersionException`.
- **Minor/Patch difference** within the same major version (e.g., `1.2.0` opened by a `1.0.0` reader): **Accepted**; unknown optional JSON fields are tolerated and ignored without failing import.
- Breaking changes to required fields or coordinate semantics require incrementing the major version.

## 5. Validation & Security Rules

Importers must enforce the following before returning a `NoteDocument`:

1. **Path safety**: Reject any archive entry containing `..`, leading `/`, backslashes (`\`), null bytes, or empty path segments.
2. **Integrity**: Verify ZIP entry CRC-32 checksum and uncompressed byte length for every entry.
3. **Manifest consistency**: Confirm `manifest.json` and `note.json` exist, `format == "noted-archive"`, `noteId == note.id`, and every referenced `pages/<id>.json` exists with matching `pageId`.
4. **Asset integrity**: Every `AssetRef` path must stay strictly under `assets/`, exist in the archive, and match its declared `byteLength`.

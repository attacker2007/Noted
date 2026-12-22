import 'dart:convert';
import 'dart:typed_data';

import 'crc32.dart';
import 'deflate.dart';

/// Single entry inside a standard ZIP archive.
class ZipEntry {
  const ZipEntry({
    required this.name,
    required this.data,
  });

  final String name;
  final Uint8List data;
}

/// Minimal pure-Dart standard ZIP writer and reader (zero external dependencies).
///
/// Supports UTF-8 filenames (`0x0800`), STORE (method 0), and raw DEFLATE
/// (method 8) when available via `dart:io`. Always validates entry path safety,
/// CRC-32 checksums, and uncompressed sizes on decode.
class ZipCodec {
  ZipCodec._();

  static const int _localHeaderSignature = 0x04034B50;
  static const int _centralHeaderSignature = 0x02014B50;
  static const int _endOfCentralDirSignature = 0x06054B50;

  static const int _versionNeeded = 20;
  static const int _utf8Flag = 0x0800;
  static const int _methodStore = 0;
  static const int _methodDeflate = 8;

  static Uint8List encode(List<ZipEntry> entries) {
    final output = BytesBuilder(copy: false);
    final centralDir = BytesBuilder(copy: false);
    final seenNames = <String>{};

    for (final entry in entries) {
      validateEntryPath(entry.name);
      if (!seenNames.add(entry.name)) {
        throw FormatException('Duplicate ZIP entry name: "${entry.name}".');
      }

      final nameBytes = Uint8List.fromList(utf8.encode(entry.name));
      final raw = entry.data;
      final crc = Crc32.compute(raw);

      var method = _methodStore;
      var payload = raw;
      if (isDeflateSupported && raw.isNotEmpty) {
        final compressed = deflateRaw(raw);
        if (compressed != null && compressed.length < raw.length) {
          method = _methodDeflate;
          payload = compressed;
        }
      }

      final localHeaderOffset = output.length;

      final localHeader = ByteData(30);
      localHeader.setUint32(0, _localHeaderSignature, Endian.little);
      localHeader.setUint16(4, _versionNeeded, Endian.little);
      localHeader.setUint16(6, _utf8Flag, Endian.little);
      localHeader.setUint16(8, method, Endian.little);
      localHeader.setUint16(10, 0, Endian.little); // mod time
      localHeader.setUint16(12, 0x21, Endian.little); // mod date (1980-01-01)
      localHeader.setUint32(14, crc, Endian.little);
      localHeader.setUint32(18, payload.length, Endian.little);
      localHeader.setUint32(22, raw.length, Endian.little);
      localHeader.setUint16(26, nameBytes.length, Endian.little);
      localHeader.setUint16(28, 0, Endian.little); // extra length

      output.add(localHeader.buffer.asUint8List());
      output.add(nameBytes);
      output.add(payload);

      final centralHeader = ByteData(46);
      centralHeader.setUint32(0, _centralHeaderSignature, Endian.little);
      centralHeader.setUint16(4, _versionNeeded, Endian.little);
      centralHeader.setUint16(6, _versionNeeded, Endian.little);
      centralHeader.setUint16(8, _utf8Flag, Endian.little);
      centralHeader.setUint16(10, method, Endian.little);
      centralHeader.setUint16(12, 0, Endian.little); // mod time
      centralHeader.setUint16(14, 0x21, Endian.little); // mod date
      centralHeader.setUint32(16, crc, Endian.little);
      centralHeader.setUint32(20, payload.length, Endian.little);
      centralHeader.setUint32(24, raw.length, Endian.little);
      centralHeader.setUint16(28, nameBytes.length, Endian.little);
      centralHeader.setUint16(30, 0, Endian.little); // extra length
      centralHeader.setUint16(32, 0, Endian.little); // comment length
      centralHeader.setUint16(34, 0, Endian.little); // disk number start
      centralHeader.setUint16(36, 0, Endian.little); // internal attrs
      centralHeader.setUint32(38, 0, Endian.little); // external attrs
      centralHeader.setUint32(42, localHeaderOffset, Endian.little);

      centralDir.add(centralHeader.buffer.asUint8List());
      centralDir.add(nameBytes);
    }

    final centralDirBytes = centralDir.takeBytes();
    final centralDirOffset = output.length;
    output.add(centralDirBytes);

    final eocd = ByteData(22);
    eocd.setUint32(0, _endOfCentralDirSignature, Endian.little);
    eocd.setUint16(4, 0, Endian.little); // disk number
    eocd.setUint16(6, 0, Endian.little); // disk with central dir
    eocd.setUint16(8, entries.length, Endian.little);
    eocd.setUint16(10, entries.length, Endian.little);
    eocd.setUint32(12, centralDirBytes.length, Endian.little);
    eocd.setUint32(16, centralDirOffset, Endian.little);
    eocd.setUint16(20, 0, Endian.little); // comment length
    output.add(eocd.buffer.asUint8List());

    return output.takeBytes();
  }

  static Map<String, Uint8List> decode(Uint8List bytes) {
    if (bytes.length < 22) {
      throw const FormatException('Invalid ZIP archive: file is too short.');
    }

    final view = ByteData.sublistView(bytes);
    final eocdOffset = _findEndOfCentralDirectory(bytes, view);
    if (eocdOffset < 0) {
      throw const FormatException(
        'Invalid ZIP archive: end-of-central-directory record not found.',
      );
    }

    final entryCount = view.getUint16(eocdOffset + 10, Endian.little);
    final centralDirSize = view.getUint32(eocdOffset + 12, Endian.little);
    final centralDirOffset = view.getUint32(eocdOffset + 16, Endian.little);

    if (centralDirOffset + centralDirSize > bytes.length) {
      throw const FormatException(
        'Invalid ZIP archive: central directory exceeds archive bounds.',
      );
    }

    final entries = <String, Uint8List>{};
    var cursor = centralDirOffset;

    for (var i = 0; i < entryCount; i++) {
      if (cursor + 46 > bytes.length) {
        throw const FormatException(
          'Invalid ZIP archive: truncated central directory header.',
        );
      }
      final sig = view.getUint32(cursor, Endian.little);
      if (sig != _centralHeaderSignature) {
        throw const FormatException(
          'Invalid ZIP archive: bad central directory header signature.',
        );
      }

      final method = view.getUint16(cursor + 10, Endian.little);
      final expectedCrc = view.getUint32(cursor + 16, Endian.little);
      final compressedSize = view.getUint32(cursor + 20, Endian.little);
      final uncompressedSize = view.getUint32(cursor + 24, Endian.little);
      final nameLength = view.getUint16(cursor + 28, Endian.little);
      final extraLength = view.getUint16(cursor + 30, Endian.little);
      final commentLength = view.getUint16(cursor + 32, Endian.little);
      final localOffset = view.getUint32(cursor + 42, Endian.little);

      final nameStart = cursor + 46;
      final nameEnd = nameStart + nameLength;
      if (nameEnd > bytes.length) {
        throw const FormatException(
          'Invalid ZIP archive: truncated entry filename.',
        );
      }

      final name = utf8.decode(bytes.sublist(nameStart, nameEnd));
      validateEntryPath(name);
      if (entries.containsKey(name)) {
        throw FormatException('Duplicate ZIP entry name: "$name".');
      }

      cursor = nameEnd + extraLength + commentLength;

      if (localOffset + 30 > bytes.length) {
        throw FormatException(
          'Invalid ZIP archive: truncated local header for "$name".',
        );
      }
      final localSig = view.getUint32(localOffset, Endian.little);
      if (localSig != _localHeaderSignature) {
        throw FormatException(
          'Invalid ZIP archive: bad local header signature for "$name".',
        );
      }

      final localNameLen = view.getUint16(localOffset + 26, Endian.little);
      final localExtraLen = view.getUint16(localOffset + 28, Endian.little);
      final dataStart = localOffset + 30 + localNameLen + localExtraLen;
      final dataEnd = dataStart + compressedSize;
      if (dataEnd > bytes.length) {
        throw FormatException(
          'Invalid ZIP archive: truncated entry data for "$name".',
        );
      }

      final compressedBytes = Uint8List.sublistView(bytes, dataStart, dataEnd);
      final Uint8List decoded;
      if (method == _methodStore) {
        decoded = Uint8List.fromList(compressedBytes);
      } else if (method == _methodDeflate) {
        decoded = inflateRaw(compressedBytes);
      } else {
        throw FormatException(
          'Unsupported ZIP compression method $method for "$name".',
        );
      }

      if (decoded.length != uncompressedSize) {
        throw FormatException(
          'Size mismatch for "$name": expected $uncompressedSize bytes, '
          'got ${decoded.length}.',
        );
      }
      final actualCrc = Crc32.compute(decoded);
      if (actualCrc != expectedCrc) {
        throw FormatException(
          'CRC-32 mismatch for "$name": archive may be corrupted.',
        );
      }

      entries[name] = decoded;
    }

    return entries;
  }

  /// Validates that [path] is a safe relative POSIX archive path without
  /// traversal segments, leading slashes, backslashes, or null bytes.
  static void validateEntryPath(String path) {
    if (path.isEmpty) {
      throw const FormatException('Archive entry path cannot be empty.');
    }
    if (path.contains('\x00') || path.contains(r'\')) {
      throw FormatException('Unsafe characters in archive path: "$path".');
    }
    if (path.startsWith('/') || path.endsWith('/')) {
      throw FormatException('Invalid archive entry path: "$path".');
    }
    final segments = path.split('/');
    for (final segment in segments) {
      if (segment.isEmpty || segment == '.' || segment == '..') {
        throw FormatException('Unsafe path segment in archive path: "$path".');
      }
    }
  }

  static int _findEndOfCentralDirectory(Uint8List bytes, ByteData view) {
    final minOffset = bytes.length > 65557 ? bytes.length - 65557 : 0;
    for (var i = bytes.length - 22; i >= minOffset; i--) {
      if (view.getUint32(i, Endian.little) == _endOfCentralDirSignature) {
        return i;
      }
    }
    return -1;
  }
}

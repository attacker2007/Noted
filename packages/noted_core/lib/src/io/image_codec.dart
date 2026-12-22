import 'dart:convert';
import 'dart:typed_data';

import '../archive/crc32.dart';
import '../archive/zlib_codec.dart';
import 'io_interfaces.dart';

enum SupportedImageFormat {
  png,
  jpeg,
}

/// Basic metadata extracted from an imported PNG or JPEG image without
/// re-encoding the original binary bytes.
class DecodedImageInfo {
  const DecodedImageInfo({
    required this.format,
    required this.width,
    required this.height,
    required this.mimeType,
    required this.extension,
    this.colorComponents,
  });

  final SupportedImageFormat format;
  final int width;
  final int height;
  final String mimeType;
  final String extension;
  final int? colorComponents;
}

/// Uncompressed 8-bit RGBA image buffer.
class RawRgbaImage {
  RawRgbaImage({
    required this.width,
    required this.height,
    required this.rgba,
  }) : assert(rgba.length == width * height * 4, 'RGBA buffer length mismatch');

  final int width;
  final int height;
  final Uint8List rgba;
}

/// Zero-dependency PNG/JPEG header inspector and standard 8-bit PNG codec.
class ImageCodec {
  ImageCodec._();

  static const List<int> pngSignature = <int>[
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
  ];

  /// Inspects PNG or JPEG header dimensions and format metadata.
  static DecodedImageInfo inspect(Uint8List bytes) {
    if (_isPng(bytes)) {
      return _inspectPng(bytes);
    }
    if (_isJpeg(bytes)) {
      return _inspectJpeg(bytes);
    }
    throw const ArchiveFormatException(
      'Unsupported image format (expected PNG or JPEG).',
    );
  }

  static bool isPngBytes(Uint8List bytes) => _isPng(bytes);
  static bool isJpegBytes(Uint8List bytes) => _isJpeg(bytes);

  static bool _isPng(Uint8List bytes) {
    if (bytes.length < pngSignature.length) return false;
    for (var i = 0; i < pngSignature.length; i++) {
      if (bytes[i] != pngSignature[i]) return false;
    }
    return true;
  }

  static bool _isJpeg(Uint8List bytes) {
    return bytes.length >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8;
  }

  static DecodedImageInfo _inspectPng(Uint8List bytes) {
    if (bytes.length < 33) {
      throw const ArchiveFormatException('PNG file is too short.');
    }
    final view = ByteData.sublistView(bytes);
    final ihdrLength = view.getUint32(8, Endian.big);
    final ihdrType = ascii.decode(bytes.sublist(12, 16), allowInvalid: true);
    if (ihdrType != 'IHDR' || ihdrLength != 13) {
      throw const ArchiveFormatException('Invalid PNG: missing IHDR header.');
    }
    final width = view.getUint32(16, Endian.big);
    final height = view.getUint32(20, Endian.big);
    if (width <= 0 || height <= 0) {
      throw const ArchiveFormatException('Invalid PNG dimensions.');
    }
    return DecodedImageInfo(
      format: SupportedImageFormat.png,
      width: width,
      height: height,
      mimeType: 'image/png',
      extension: 'png',
    );
  }

  static DecodedImageInfo _inspectJpeg(Uint8List bytes) {
    var offset = 2;
    while (offset < bytes.length) {
      if (bytes[offset] != 0xFF) {
        throw const ArchiveFormatException('Invalid JPEG marker stream.');
      }
      while (offset < bytes.length && bytes[offset] == 0xFF) {
        offset++;
      }
      if (offset >= bytes.length) {
        break;
      }
      final marker = bytes[offset++];
      // Standalone markers without payload length.
      if (marker == 0xD8 ||
          marker == 0xD9 ||
          marker == 0x01 ||
          (marker >= 0xD0 && marker <= 0xD7)) {
        if (marker == 0xD9) break;
        continue;
      }
      if (offset + 2 > bytes.length) {
        throw const ArchiveFormatException('Truncated JPEG segment length.');
      }
      final segLen = (bytes[offset] << 8) | bytes[offset + 1];
      if (segLen < 2 || offset + segLen > bytes.length) {
        throw const ArchiveFormatException('Invalid JPEG segment length.');
      }
      final isSof = (marker >= 0xC0 && marker <= 0xC3) ||
          (marker >= 0xC5 && marker <= 0xC7) ||
          (marker >= 0xC9 && marker <= 0xCB) ||
          (marker >= 0xCD && marker <= 0xCF);
      if (isSof) {
        if (segLen < 8) {
          throw const ArchiveFormatException('Truncated JPEG SOF segment.');
        }
        final height = (bytes[offset + 3] << 8) | bytes[offset + 4];
        final width = (bytes[offset + 5] << 8) | bytes[offset + 6];
        final components = bytes[offset + 7];
        if (width <= 0 || height <= 0) {
          throw const ArchiveFormatException('Invalid JPEG dimensions.');
        }
        return DecodedImageInfo(
          format: SupportedImageFormat.jpeg,
          width: width,
          height: height,
          mimeType: 'image/jpeg',
          extension: 'jpg',
          colorComponents: components,
        );
      }
      offset += segLen;
    }
    throw const ArchiveFormatException(
      'Invalid JPEG: could not locate SOF frame header.',
    );
  }

  /// Decodes a non-interlaced 8-bit PNG (color types 0, 2, 4, or 6) into RGBA.
  static RawRgbaImage decodePng(Uint8List bytes) {
    if (!_isPng(bytes)) {
      throw const ArchiveFormatException('Input is not a valid PNG image.');
    }
    final view = ByteData.sublistView(bytes);
    var offset = 8;
    int? width;
    int? height;
    int? bitDepth;
    int? colorType;
    int? interlace;
    final idat = BytesBuilder(copy: false);
    var sawIend = false;

    while (offset + 8 <= bytes.length) {
      final length = view.getUint32(offset, Endian.big);
      final typeStart = offset + 4;
      final dataStart = offset + 8;
      final dataEnd = dataStart + length;
      final crcEnd = dataEnd + 4;
      if (crcEnd > bytes.length) {
        throw const ArchiveFormatException('Truncated PNG chunk.');
      }

      final type = ascii.decode(
        bytes.sublist(typeStart, typeStart + 4),
        allowInvalid: true,
      );
      final typeAndData = Uint8List.sublistView(bytes, typeStart, dataEnd);
      final expectedCrc = view.getUint32(dataEnd, Endian.big);
      final actualCrc = Crc32.compute(typeAndData);
      if (actualCrc != expectedCrc) {
        throw ArchiveFormatException('PNG CRC-32 mismatch in chunk "$type".');
      }

      if (type == 'IHDR') {
        if (length != 13) {
          throw const ArchiveFormatException('Invalid IHDR length.');
        }
        width = view.getUint32(dataStart, Endian.big);
        height = view.getUint32(dataStart + 4, Endian.big);
        bitDepth = bytes[dataStart + 8];
        colorType = bytes[dataStart + 9];
        final compression = bytes[dataStart + 10];
        final filter = bytes[dataStart + 11];
        interlace = bytes[dataStart + 12];
        if (compression != 0 || filter != 0) {
          throw const ArchiveFormatException(
            'Unsupported PNG compression or filter method.',
          );
        }
      } else if (type == 'IDAT') {
        idat.add(Uint8List.sublistView(bytes, dataStart, dataEnd));
      } else if (type == 'IEND') {
        sawIend = true;
        break;
      }

      offset = crcEnd;
    }

    if (!sawIend || width == null || height == null || bitDepth == null || colorType == null) {
      throw const ArchiveFormatException('Incomplete PNG stream.');
    }
    if (bitDepth != 8) {
      throw ArchiveFormatException('Unsupported PNG bit depth $bitDepth (expected 8).');
    }
    if (interlace != 0) {
      throw const ArchiveFormatException('Interlaced PNGs are not yet supported.');
    }

    final channels = switch (colorType) {
      0 => 1, // Grayscale
      2 => 3, // RGB
      4 => 2, // Grayscale + Alpha
      6 => 4, // RGBA
      _ => throw ArchiveFormatException(
          'Unsupported PNG color type $colorType (expected 0, 2, 4, or 6).',
        ),
    };

    final rawScanlines = zlibDecode(idat.takeBytes());
    final rowBytes = width * channels;
    final expectedLen = (rowBytes + 1) * height;
    if (rawScanlines.length != expectedLen) {
      throw ArchiveFormatException(
        'PNG scanline length mismatch: expected $expectedLen, '
        'got ${rawScanlines.length}.',
      );
    }

    final unfiltered = Uint8List(rowBytes * height);
    for (var y = 0; y < height; y++) {
      final filterType = rawScanlines[y * (rowBytes + 1)];
      final srcRowOffset = y * (rowBytes + 1) + 1;
      final dstRowOffset = y * rowBytes;
      final prevRowOffset = (y - 1) * rowBytes;

      for (var x = 0; x < rowBytes; x++) {
        final raw = rawScanlines[srcRowOffset + x];
        final a = x >= channels ? unfiltered[dstRowOffset + x - channels] : 0;
        final b = y > 0 ? unfiltered[prevRowOffset + x] : 0;
        final c = (x >= channels && y > 0)
            ? unfiltered[prevRowOffset + x - channels]
            : 0;

        final int value;
        switch (filterType) {
          case 0:
            value = raw;
          case 1:
            value = (raw + a) & 0xFF;
          case 2:
            value = (raw + b) & 0xFF;
          case 3:
            value = (raw + ((a + b) >> 1)) & 0xFF;
          case 4:
            value = (raw + _paethPredictor(a, b, c)) & 0xFF;
          default:
            throw ArchiveFormatException(
              'Unsupported PNG scanline filter type $filterType.',
            );
        }
        unfiltered[dstRowOffset + x] = value;
      }
    }

    final rgba = Uint8List(width * height * 4);
    for (var i = 0; i < width * height; i++) {
      final src = i * channels;
      final dst = i * 4;
      switch (colorType) {
        case 0:
          final g = unfiltered[src];
          rgba[dst] = g;
          rgba[dst + 1] = g;
          rgba[dst + 2] = g;
          rgba[dst + 3] = 255;
        case 2:
          rgba[dst] = unfiltered[src];
          rgba[dst + 1] = unfiltered[src + 1];
          rgba[dst + 2] = unfiltered[src + 2];
          rgba[dst + 3] = 255;
        case 4:
          final g = unfiltered[src];
          rgba[dst] = g;
          rgba[dst + 1] = g;
          rgba[dst + 2] = g;
          rgba[dst + 3] = unfiltered[src + 1];
        case 6:
          rgba[dst] = unfiltered[src];
          rgba[dst + 1] = unfiltered[src + 1];
          rgba[dst + 2] = unfiltered[src + 2];
          rgba[dst + 3] = unfiltered[src + 3];
      }
    }

    return RawRgbaImage(width: width, height: height, rgba: rgba);
  }

  /// Encodes an 8-bit RGBA image buffer into a valid standards-compliant PNG.
  static Uint8List encodePng(RawRgbaImage image) {
    final width = image.width;
    final height = image.height;
    final rowBytes = width * 4;
    final scanlines = Uint8List((rowBytes + 1) * height);

    for (var y = 0; y < height; y++) {
      final srcOffset = y * rowBytes;
      final dstOffset = y * (rowBytes + 1);
      scanlines[dstOffset] = 0; // Filter type 0 (None)
      scanlines.setRange(
        dstOffset + 1,
        dstOffset + 1 + rowBytes,
        image.rgba,
        srcOffset,
      );
    }

    final compressed = zlibEncode(scanlines);
    final ihdr = ByteData(13)
      ..setUint32(0, width, Endian.big)
      ..setUint32(4, height, Endian.big)
      ..setUint8(8, 8) // bit depth
      ..setUint8(9, 6) // color type RGBA
      ..setUint8(10, 0) // compression deflate
      ..setUint8(11, 0) // filter adaptive
      ..setUint8(12, 0); // interlace none

    final out = BytesBuilder(copy: false);
    out.add(pngSignature);
    _writeChunk(out, 'IHDR', ihdr.buffer.asUint8List());
    _writeChunk(out, 'IDAT', compressed);
    _writeChunk(out, 'IEND', Uint8List(0));
    return out.takeBytes();
  }

  static void _writeChunk(BytesBuilder out, String type, Uint8List data) {
    final lenBytes = ByteData(4)..setUint32(0, data.length, Endian.big);
    final typeBytes = ascii.encode(type);
    final crcInput = BytesBuilder(copy: false)
      ..add(typeBytes)
      ..add(data);
    final crc = Crc32.compute(crcInput.takeBytes());
    final crcBytes = ByteData(4)..setUint32(0, crc, Endian.big);

    out.add(lenBytes.buffer.asUint8List());
    out.add(typeBytes);
    out.add(data);
    out.add(crcBytes.buffer.asUint8List());
  }

  static int _paethPredictor(int a, int b, int c) {
    final p = a + b - c;
    final pa = (p - a).abs();
    final pb = (p - b).abs();
    final pc = (p - c).abs();
    if (pa <= pb && pa <= pc) return a;
    if (pb <= pc) return b;
    return c;
  }
}

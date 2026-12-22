import 'dart:io';
import 'dart:typed_data';

const bool isZlibSupported = true;

final ZLibCodec _zlib = ZLibCodec(raw: false, level: 6);

Uint8List zlibEncode(Uint8List input) {
  return Uint8List.fromList(_zlib.encode(input));
}

Uint8List zlibDecode(Uint8List compressed) {
  return Uint8List.fromList(_zlib.decode(compressed));
}

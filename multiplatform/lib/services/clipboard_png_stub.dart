import 'dart:typed_data';

Future<void> copyPngBytesToClipboard(Uint8List bytes) async {
  throw UnsupportedError('PNG clipboard copy is not supported on this platform.');
}

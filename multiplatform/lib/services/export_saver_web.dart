import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

String _mimeTypeFor(String fileName) {
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.csv')) return 'text/csv;charset=utf-8';
  if (lower.endsWith('.json')) return 'application/json;charset=utf-8';
  if (lower.endsWith('.md')) return 'text/markdown;charset=utf-8';
  if (lower.endsWith('.pdf')) return 'application/pdf';
  if (lower.endsWith('.png')) return 'image/png';
  return 'application/octet-stream';
}

Future<String> saveExportBytes({
  required String fileName,
  required Uint8List bytes,
  String? fallbackText,
}) async {
  final jsArray = bytes.toJS;
  final blob = web.Blob(
    <JSAny>[jsArray].toJS,
    web.BlobPropertyBag(type: _mimeTypeFor(fileName)),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = fileName
    ..style.display = 'none';
  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(url);
  return 'Downloaded $fileName';
}

Future<String> saveExportText({
  required String fileName,
  required String content,
}) async {
  return saveExportBytes(
    fileName: fileName,
    bytes: Uint8List.fromList(utf8.encode(content)),
    fallbackText: content,
  );
}

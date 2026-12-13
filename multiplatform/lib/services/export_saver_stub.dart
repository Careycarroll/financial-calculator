import 'dart:convert';
import 'package:flutter/services.dart';

Future<String> saveExportBytes({
  required String fileName,
  required Uint8List bytes,
  String? fallbackText,
}) async {
  if (fallbackText != null) {
    await Clipboard.setData(ClipboardData(text: fallbackText));
    return 'Copied $fileName data to clipboard (Web download/file save coming in v2).';
  }
  return 'PNG captured (${(bytes.lengthInBytes / 1024).toStringAsFixed(1)} KB). Use macOS desktop app to save PNG files directly.';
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

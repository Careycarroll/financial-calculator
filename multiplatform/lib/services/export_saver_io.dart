import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'diagnostics_log.dart';

Future<String> saveExportBytes({
  required String fileName,
  required Uint8List bytes,
  String? fallbackText,
}) async {
  try {
    final ext = fileName.contains('.') ? fileName.split('.').last : 'dat';
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Save Export',
      fileName: fileName,
      type: FileType.custom,
      allowedExtensions: [ext],
    );
    if (path == null || path.trim().isEmpty) {
      return 'Export cancelled.';
    }
    await File(path).writeAsBytes(bytes);
    return 'Saved $fileName';
  } catch (e) {
    DiagnosticsLog.instance.log('ExportIO', 'Save failed: $e', isError: true);
    return 'Save failed: $e';
  }
}

Future<String> saveExportText({
  required String fileName,
  required String content,
}) async {
  try {
    final ext = fileName.contains('.') ? fileName.split('.').last : 'txt';
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Save Export',
      fileName: fileName,
      type: FileType.custom,
      allowedExtensions: [ext],
    );
    if (path == null || path.trim().isEmpty) {
      return 'Export cancelled.';
    }
    await File(path).writeAsString(content);
    return 'Saved $fileName';
  } catch (e) {
    DiagnosticsLog.instance.log('ExportIO', 'Save failed: $e', isError: true);
    return 'Save failed: $e';
  }
}

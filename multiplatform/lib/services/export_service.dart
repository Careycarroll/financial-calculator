import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'clipboard_png_stub.dart'
    if (dart.library.js_interop) 'clipboard_png_web.dart'
    if (dart.library.io) 'clipboard_png_io.dart' as png_clipboard;
import 'diagnostics_log.dart';
import 'export_saver_stub.dart'
    if (dart.library.js_interop) 'export_saver_web.dart'
    if (dart.library.io) 'export_saver_io.dart' as saver;

enum ExportFormat {
  csv,
  json,
  png,
  copyPng,
}

class ExportService {
  static String escapeCsvCell(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  static String buildCsv(List<String> headers, List<List<String>> rows) {
    final buf = StringBuffer();
    buf.writeln(headers.map(escapeCsvCell).join(','));
    for (final row in rows) {
      buf.writeln(row.map(escapeCsvCell).join(','));
    }
    return buf.toString();
  }

  static String buildJson(Map<String, dynamic> payload) {
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static Future<String> exportCsv({
    required String fileName,
    required List<String> headers,
    required List<List<String>> rows,
  }) async {
    final csv = buildCsv(headers, rows);
    final msg = await saver.saveExportText(fileName: fileName, content: csv);
    DiagnosticsLog.instance.log('Export', msg);
    return msg;
  }

  static Future<String> exportJson({
    required String fileName,
    required Map<String, dynamic> payload,
  }) async {
    final jsonText = buildJson(payload);
    final msg = await saver.saveExportText(fileName: fileName, content: jsonText);
    DiagnosticsLog.instance.log('Export', msg);
    return msg;
  }

  static Future<String> exportMarkdown({
    required String fileName,
    required String content,
  }) async {
    final msg = await saver.saveExportText(fileName: fileName, content: content);
    DiagnosticsLog.instance.log('Export', msg);
    return msg;
  }

  static Future<String> exportBytes({
    required String fileName,
    required Uint8List bytes,
  }) async {
    final msg = await saver.saveExportBytes(fileName: fileName, bytes: bytes);
    DiagnosticsLog.instance.log('Export', msg);
    return msg;
  }

  static Future<Uint8List?> capturePngBytes({
    required GlobalKey boundaryKey,
    double pixelRatio = 2.0,
  }) async {
    final boundary =
        boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  }

  static Future<String> exportPng({
    required String fileName,
    required GlobalKey boundaryKey,
    double pixelRatio = 2.0,
  }) async {
    final bytes = await capturePngBytes(
      boundaryKey: boundaryKey,
      pixelRatio: pixelRatio,
    );
    if (bytes == null) {
      const msg = 'Unable to capture view image.';
      DiagnosticsLog.instance.log('Export', msg, isError: true);
      return msg;
    }
    final msg = await saver.saveExportBytes(fileName: fileName, bytes: bytes);
    DiagnosticsLog.instance.log('Export', msg);
    return msg;
  }

  static Future<String> copyPng({
    required GlobalKey boundaryKey,
    double pixelRatio = 2.0,
  }) async {
    final bytes = await capturePngBytes(
      boundaryKey: boundaryKey,
      pixelRatio: pixelRatio,
    );
    if (bytes == null) {
      const msg = 'Unable to capture view image.';
      DiagnosticsLog.instance.log('Export', msg, isError: true);
      return msg;
    }
    try {
      await png_clipboard.copyPngBytesToClipboard(bytes);
      const msg = 'Copied report PNG to clipboard.';
      DiagnosticsLog.instance.log('Export', msg);
      return msg;
    } catch (e) {
      final msg = 'Failed to copy PNG to clipboard: $e';
      DiagnosticsLog.instance.log('Export', msg, isError: true);
      return msg;
    }
  }
}

import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'diagnostics_log.dart';
import 'export_saver_stub.dart'
    if (dart.library.js_interop) 'export_saver_web.dart'
    if (dart.library.io) 'export_saver_io.dart' as saver;

enum ExportFormat {
  csv,
  json,
  png,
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

  static Future<String> exportPng({
    required String fileName,
    required GlobalKey boundaryKey,
    double pixelRatio = 2.0,
  }) async {
    final boundary =
        boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) {
      const msg = 'Unable to capture view image.';
      DiagnosticsLog.instance.log('Export', msg, isError: true);
      return msg;
    }
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) {
      const msg = 'PNG encoding failed.';
      DiagnosticsLog.instance.log('Export', msg, isError: true);
      return msg;
    }
    final bytes = byteData.buffer.asUint8List();
    final msg = await saver.saveExportBytes(fileName: fileName, bytes: bytes);
    DiagnosticsLog.instance.log('Export', msg);
    return msg;
  }
}

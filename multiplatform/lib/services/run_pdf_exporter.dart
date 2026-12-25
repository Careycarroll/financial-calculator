import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/assumption_auditor.dart';
import '../models/tool_io_envelope.dart';

/// Builds paginated US Letter (8.5×11) PDF investment memos with optional
/// embedded chart PNGs and OS share/save support (#246).
abstract final class RunPdfExporter {
  /// Captures a Flutter widget wrapped in a [RepaintBoundary] as PNG bytes.
  static Future<Uint8List?> captureRepaintBoundary(
    GlobalKey key, {
    double pixelRatio = 2.0,
  }) async {
    final boundary =
        key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  }

  /// Renders [envelope] as a paginated US Letter (8.5×11) PDF document.
  static Future<Uint8List> buildPdfBytes(
    ToolIoEnvelope envelope, {
    String? title,
    String? thesis,
    AuditReport? auditReport,
    Uint8List? chartPng,
    bool includeToken = true,
  }) async {
    final audit = auditReport ?? AssumptionAuditor.audit(envelope);
    final doc = pw.Document();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.letter,
        margin: const pw.EdgeInsets.all(36),
        footer: (ctx) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
          ),
        ),
        build: (ctx) => [
          pw.Text(
            title ?? 'Run Memo: ${envelope.tool.replaceAll('_', ' ')}',
            style: pw.TextStyle(
              fontSize: 18,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.blueGrey900,
            ),
          ),
          pw.SizedBox(height: 6),
          if (thesis != null && thesis.trim().isNotEmpty) ...[
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: const pw.BoxDecoration(
                color: PdfColors.grey100,
                border: pw.Border(
                  left: pw.BorderSide(color: PdfColors.blueGrey600, width: 3),
                ),
              ),
              child: pw.Text(
                thesis.trim(),
                style: pw.TextStyle(
                  fontSize: 10.5,
                  fontStyle: pw.FontStyle.italic,
                ),
              ),
            ),
            pw.SizedBox(height: 12),
          ],
          _sectionTitle('Reproducibility'),
          pw.TableHelper.fromTextArray(
            headers: const ['Field', 'Value'],
            data: [
              ['Tool', envelope.tool],
              if (envelope.runId != null) ['Run ID', envelope.runId!],
              [
                'Schema / Engine',
                'v${envelope.schemaVersion} / ${envelope.engineVersion}',
              ],
              ['Timestamp', envelope.timestamp],
              ['Data Snapshot', envelope.dataSnapshotId ?? 'unpinned (live)'],
              if (envelope.seed != null) ['Seed', '${envelope.seed}'],
              [
                'Automation Safety',
                audit.safeForAutomation
                    ? 'PASS (no critical flags)'
                    : 'BLOCKED (critical flags)',
              ],
            ],
            headerStyle: pw.TextStyle(
              fontSize: 9.5,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColors.blueGrey800,
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
          ),
          pw.SizedBox(height: 14),
          _sectionTitle('Safety & Assumption Audit'),
          if (audit.isClean)
            pw.Text(
              'No assumption or anomaly flags raised.',
              style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.green800),
            )
          else
            for (final flag in audit.flags)
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 4),
                child: pw.Text(
                  '[${flag.severity.name.toUpperCase()}] ${flag.code}: ${flag.message}',
                  style: pw.TextStyle(
                    fontSize: 9,
                    color: flag.severity == AuditSeverity.critical
                        ? PdfColors.red800
                        : flag.severity == AuditSeverity.warning
                            ? PdfColors.orange800
                            : PdfColors.blueGrey800,
                  ),
                ),
              ),
          if (chartPng != null) ...[
            pw.SizedBox(height: 14),
            _sectionTitle('Chart Snapshot'),
            pw.Center(
              child: pw.Image(
                pw.MemoryImage(chartPng),
                fit: pw.BoxFit.contain,
                height: 240,
              ),
            ),
          ],
          pw.SizedBox(height: 14),
          _sectionTitle('Inputs'),
          _kvTable(envelope.inputs),
          if (envelope.outputs != null) ...[
            pw.SizedBox(height: 14),
            _sectionTitle('Outputs'),
            _kvTable(envelope.outputs!),
          ],
          if (includeToken) ...[
            pw.SizedBox(height: 14),
            _sectionTitle('Replay Token'),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                color: PdfColors.grey100,
                border: pw.Border.all(color: PdfColors.grey400),
              ),
              child: pw.Text(
                envelope.encodeCompactToken(),
                style: pw.TextStyle(
                  fontSize: 7.5,
                  font: pw.Font.courier(),
                ),
              ),
            ),
          ],
        ],
      ),
    );

    return doc.save();
  }

  /// Generates the US Letter PDF and opens the native Share / Save sheet.
  static Future<void> sharePdf(
    ToolIoEnvelope envelope, {
    String? title,
    String? thesis,
    AuditReport? auditReport,
    Uint8List? chartPng,
    bool includeToken = true,
  }) async {
    final bytes = await buildPdfBytes(
      envelope,
      title: title,
      thesis: thesis,
      auditReport: auditReport,
      chartPng: chartPng,
      includeToken: includeToken,
    );
    final fileName = '${envelope.tool}_${envelope.runId ?? 'memo'}.pdf';
    await Printing.sharePdf(bytes: bytes, filename: fileName);
  }

  static pw.Widget _sectionTitle(String text) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 6),
        child: pw.Text(
          text,
          style: pw.TextStyle(
            fontSize: 12,
            fontWeight: pw.FontWeight.bold,
            color: PdfColors.blueGrey800,
          ),
        ),
      );

  static pw.Widget _kvTable(Map<String, dynamic> map) {
    if (map.isEmpty) {
      return pw.Text(
        'None recorded.',
        style: pw.TextStyle(fontSize: 9, fontStyle: pw.FontStyle.italic),
      );
    }
    final keys = map.keys.toList()..sort();
    return pw.TableHelper.fromTextArray(
      headers: const ['Key', 'Value'],
      data: [
        for (final k in keys)
          [
            k,
            map[k] is double && (map[k] as double).isFinite
                ? (map[k] as double).toStringAsFixed(4)
                : map[k].toString(),
          ],
      ],
      headerStyle: pw.TextStyle(
        fontSize: 9,
        fontWeight: pw.FontWeight.bold,
        color: PdfColors.white,
      ),
      headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey700),
      cellStyle: const pw.TextStyle(fontSize: 8.5),
    );
  }
}

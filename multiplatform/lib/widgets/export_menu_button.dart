import 'package:material_ui/material_ui.dart';

import '../services/export_service.dart';
import '../theme/app_theme.dart';

class ExportPayload {
  final String baseFileName;
  final List<String> csvHeaders;
  final List<List<String>> csvRows;
  final Map<String, dynamic> jsonPayload;
  final GlobalKey? pngBoundaryKey;

  const ExportPayload({
    required this.baseFileName,
    required this.csvHeaders,
    required this.csvRows,
    required this.jsonPayload,
    this.pngBoundaryKey,
  });
}

/// Reusable header export menu (CSV, JSON, PNG) for any analytics studio.
class ExportMenuButton extends StatelessWidget {
  final ExportPayload Function()? buildPayload;

  const ExportMenuButton({super.key, required this.buildPayload});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<ExportFormat>(
      tooltip: 'Export Results',
      color: AppColors.surfaceElevated,
      enabled: buildPayload != null,
      onSelected: (format) async {
        final payload = buildPayload?.call();
        if (payload == null) return;

        String msg;
        switch (format) {
          case ExportFormat.csv:
            msg = await ExportService.exportCsv(
              fileName: '${payload.baseFileName}.csv',
              headers: payload.csvHeaders,
              rows: payload.csvRows,
            );
          case ExportFormat.json:
            msg = await ExportService.exportJson(
              fileName: '${payload.baseFileName}.json',
              payload: payload.jsonPayload,
            );
          case ExportFormat.png:
            if (payload.pngBoundaryKey == null) {
              msg = 'No chart boundary configured for PNG export.';
            } else {
              msg = await ExportService.exportPng(
                fileName: '${payload.baseFileName}.png',
                boundaryKey: payload.pngBoundaryKey!,
              );
            }
          case ExportFormat.copyPng:
            if (payload.pngBoundaryKey == null) {
              msg = 'No chart boundary configured for PNG copy.';
            } else {
              msg = await ExportService.copyPng(
                boundaryKey: payload.pngBoundaryKey!,
              );
            }
        }
        if (!context.mounted) return;
        final isErr = msg.startsWith('Failed') || msg.startsWith('Unable');
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 2),
              content: Row(
                children: [
                  Icon(
                    isErr ? Icons.error_outline : Icons.check_circle_outline,
                    size: 18,
                    color: isErr ? AppColors.negative : AppColors.positive,
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(msg)),
                ],
              ),
            ),
          );
      },
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: ExportFormat.csv,
          child: ListTile(
            dense: true,
            leading: Icon(Icons.table_view_outlined, size: 18),
            title: Text('Export CSV'),
          ),
        ),
        PopupMenuItem(
          value: ExportFormat.json,
          child: ListTile(
            dense: true,
            leading: Icon(Icons.data_object, size: 18),
            title: Text('Export JSON'),
          ),
        ),
        PopupMenuItem(
          value: ExportFormat.png,
          child: ListTile(
            dense: true,
            leading: Icon(Icons.image_outlined, size: 18),
            title: Text('Save Report PNG'),
          ),
        ),
        PopupMenuItem(
          value: ExportFormat.copyPng,
          child: ListTile(
            dense: true,
            leading: Icon(Icons.copy_outlined, size: 18),
            title: Text('Copy Report PNG'),
          ),
        ),
      ],
      child: IgnorePointer(
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            minimumSize: const Size(0, 28),
          ),
          onPressed: buildPayload == null ? null : () {},
          icon: const Icon(Icons.download_outlined, size: 14),
          label: const Text('Export', style: TextStyle(fontSize: 11)),
        ),
      ),
    );
  }
}

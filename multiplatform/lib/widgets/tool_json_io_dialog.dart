import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/tool_io_envelope.dart';
import '../theme/app_theme.dart';

/// Compact reusable button for studio `headerActions` that opens the
/// [ToolIoEnvelope] import/export dialog.
class ToolJsonIoButton extends StatelessWidget {
  final String toolId;
  final ToolIoEnvelope Function() buildExportEnvelope;
  final void Function(ToolIoEnvelope envelope) onImportEnvelope;

  const ToolJsonIoButton({
    super.key,
    required this.toolId,
    required this.buildExportEnvelope,
    required this.onImportEnvelope,
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: const Size(0, 28),
      ),
      onPressed: () => showToolJsonIoDialog(
        context,
        toolId: toolId,
        buildExportEnvelope: buildExportEnvelope,
        onImportEnvelope: onImportEnvelope,
      ),
      icon: const Icon(Icons.data_object, size: 14),
      label: const Text('JSON I/O', style: TextStyle(fontSize: 11)),
    );
  }
}

/// Opens a reusable dialog to import a [ToolIoEnvelope] JSON payload into the
/// current tool or copy its exported output JSON.
Future<void> showToolJsonIoDialog(
  BuildContext context, {
  required String toolId,
  required ToolIoEnvelope Function() buildExportEnvelope,
  required void Function(ToolIoEnvelope envelope) onImportEnvelope,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _ToolJsonIoDialog(
      toolId: toolId,
      buildExportEnvelope: buildExportEnvelope,
      onImportEnvelope: onImportEnvelope,
    ),
  );
}

class _ToolJsonIoDialog extends StatefulWidget {
  final String toolId;
  final ToolIoEnvelope Function() buildExportEnvelope;
  final void Function(ToolIoEnvelope envelope) onImportEnvelope;

  const _ToolJsonIoDialog({
    required this.toolId,
    required this.buildExportEnvelope,
    required this.onImportEnvelope,
  });

  @override
  State<_ToolJsonIoDialog> createState() => _ToolJsonIoDialogState();
}

class _ToolJsonIoDialogState extends State<_ToolJsonIoDialog> {
  final TextEditingController _importCtrl = TextEditingController();
  int _tab = 0; // 0 = Import, 1 = Export
  String? _error;
  bool _copied = false;
  late final String _exportJson;

  @override
  void initState() {
    super.initState();
    _exportJson = widget.buildExportEnvelope().toPrettyJson();
  }

  @override
  void dispose() {
    _importCtrl.dispose();
    super.dispose();
  }

  void _applyImport() {
    try {
      final env = ToolIoEnvelope.parse(_importCtrl.text);
      if (env.tool != widget.toolId) {
        setState(() {
          _error =
              'Expected tool "${widget.toolId}", got "${env.tool}".';
        });
        return;
      }
      widget.onImportEnvelope(env);
      Navigator.of(context).pop();
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  Future<void> _copyExport() async {
    await Clipboard.setData(ClipboardData(text: _exportJson));
    if (!mounted) return;
    setState(() => _copied = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 520),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 10),
              child: Row(
                children: [
                  const Icon(
                    Icons.data_object,
                    size: 18,
                    color: AppColors.accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'JSON Import / Export · ${widget.toolId}',
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  ChoiceChip(
                    label: const Text('Import JSON'),
                    selected: _tab == 0,
                    onSelected: (_) => setState(() => _tab = 0),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('Export JSON'),
                    selected: _tab == 1,
                    onSelected: (_) => setState(() => _tab = 1),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            const Divider(height: 1, color: AppColors.border),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: _tab == 0 ? _buildImportTab() : _buildExportTab(),
              ),
            ),
            const Divider(height: 1, color: AppColors.border),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                  const SizedBox(width: 8),
                  if (_tab == 0)
                    FilledButton(
                      onPressed: _applyImport,
                      child: const Text('Apply JSON'),
                    )
                  else
                    FilledButton.icon(
                      onPressed: _copyExport,
                      icon: Icon(
                        _copied ? Icons.check : Icons.copy,
                        size: 15,
                      ),
                      label: Text(_copied ? 'Copied' : 'Copy JSON'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImportTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: TextField(
            controller: _importCtrl,
            maxLines: null,
            expands: true,
            textAlignVertical: TextAlignVertical.top,
            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            decoration: const InputDecoration(
              hintText: 'Paste ToolIoEnvelope JSON here...',
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.all(10),
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: const TextStyle(fontSize: 11.5, color: AppColors.negative),
          ),
        ],
      ],
    );
  }

  Widget _buildExportTab() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: SingleChildScrollView(
        child: SelectableText(
          _exportJson,
          style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
        ),
      ),
    );
  }
}

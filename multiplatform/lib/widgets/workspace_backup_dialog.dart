import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/export_saver_stub.dart'
    if (dart.library.js_interop) '../services/export_saver_web.dart'
    if (dart.library.io) '../services/export_saver_io.dart' as saver;
import '../services/workspace_backup_service.dart';
import '../theme/app_theme.dart';

/// Shows the unified Workspace Backup & Restore dialog (#287).
Future<void> showWorkspaceBackupDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _WorkspaceBackupDialog(),
  );
}

class _WorkspaceBackupDialog extends StatefulWidget {
  const _WorkspaceBackupDialog();

  @override
  State<_WorkspaceBackupDialog> createState() => _WorkspaceBackupDialogState();
}

class _WorkspaceBackupDialogState extends State<_WorkspaceBackupDialog> {
  final TextEditingController _pasteCtrl = TextEditingController();
  bool _busy = false;
  String? _statusMessage;
  String? _errorMessage;
  ParsedWorkspaceBackup? _pendingBackup;
  BackupRestoreMode _restoreMode = BackupRestoreMode.merge;

  @override
  void dispose() {
    _pasteCtrl.dispose();
    super.dispose();
  }

  Future<void> _exportBackup() async {
    setState(() {
      _busy = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final json = await WorkspaceBackupService.exportBackupJson();
      final today = DateTime.now().toIso8601String().split('T').first;
      final res = await saver.saveExportText(
        fileName: 'financial-calculator-backup-$today.json',
        content: json,
      );
      if (!mounted) return;
      setState(() => _statusMessage = res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Export failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyBackupJson() async {
    setState(() {
      _busy = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final json = await WorkspaceBackupService.exportBackupJson();
      await Clipboard.setData(ClipboardData(text: json));
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Copied backup JSON (${(json.length / 1024).toStringAsFixed(1)} KB) to clipboard.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Copy failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickBackupFile() async {
    setState(() {
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final picked = await FilePicker.platform.pickFiles(
        dialogTitle: 'Select Workspace Backup JSON',
        type: FileType.custom,
        allowedExtensions: const ['json'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;
      final file = picked.files.first;
      final bytes = file.bytes;
      if (bytes == null) {
        setState(() {
          _errorMessage =
              'Could not read file bytes directly. Paste the JSON below instead.';
        });
        return;
      }
      final raw = utf8.decode(bytes);
      _pasteCtrl.text = raw;
      _previewRawJson(raw);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'File load failed: $e');
    }
  }

  void _previewRawJson(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _pendingBackup = null;
        _errorMessage = 'Pick a backup JSON file or paste backup JSON first.';
      });
      return;
    }
    try {
      final parsed = WorkspaceBackupService.parseAndPreview(trimmed);
      setState(() {
        _pendingBackup = parsed;
        _errorMessage = null;
        _statusMessage = null;
      });
    } catch (e) {
      setState(() {
        _pendingBackup = null;
        _errorMessage = 'Invalid backup: $e';
      });
    }
  }

  Future<void> _applyRestore() async {
    final parsed = _pendingBackup;
    if (parsed == null) return;
    setState(() {
      _busy = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      await WorkspaceBackupService.restoreBackup(
        parsed,
        mode: _restoreMode,
      );
      if (!mounted) return;
      setState(() {
        _pendingBackup = null;
        _statusMessage = _restoreMode == BackupRestoreMode.merge
            ? 'Backup merged cleanly. API keys and transient caches were untouched.'
            : 'Backup restored (Replace mode). API keys and transient caches were untouched.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Restore failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _pendingBackup?.preview;
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.border, width: 1.5),
      ),
      title: const Row(
        children: [
          Icon(Icons.backup_outlined, color: AppColors.accent, size: 20),
          SizedBox(width: 8),
          Text(
            'Workspace Backup & Restore',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Exports and restores non-secret settings, portfolios, run journal (v2), '
                'hypotheses, retirement plan, synthetic benchmarks, chart preferences, '
                'and dashboard layouts. API keys (e.g. FRED) and transient caches are excluded.',
                style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _busy ? null : _exportBackup,
                    icon: const Icon(Icons.download_outlined, size: 16),
                    label: const Text('Export Backup JSON'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _copyBackupJson,
                    icon: const Icon(Icons.copy_outlined, size: 16),
                    label: const Text('Copy JSON'),
                  ),
                ],
              ),
              const Divider(height: 24, color: AppColors.border),
              const Text(
                'Restore Backup',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _pickBackupFile,
                    icon: const Icon(Icons.upload_file_outlined, size: 16),
                    label: const Text('Choose JSON File'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _previewRawJson(_pasteCtrl.text),
                    icon: const Icon(Icons.preview_outlined, size: 16),
                    label: const Text('Preview JSON'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _pasteCtrl,
                maxLines: 4,
                style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace'),
                decoration: const InputDecoration(
                  hintText: 'Or paste backup JSON payload here...',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              if (preview != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Preview · schema v${preview.schemaVersion}'
                        '${preview.exportedAt != null ? ' · ${preview.exportedAt}' : ''}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.accent,
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (preview.isEmpty)
                        const Text(
                          'Backup contains no recognized non-secret sections.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textSecondary,
                          ),
                        )
                      else
                        for (final line in preview.toSummaryLines())
                          Text(
                            '• $line',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textPrimary,
                            ),
                          ),
                      for (final w in preview.warnings)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '⚠ $w',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.warning,
                            ),
                          ),
                        ),
                      const SizedBox(height: 10),
                      SegmentedButton<BackupRestoreMode>(
                        segments: const [
                          ButtonSegment(
                            value: BackupRestoreMode.merge,
                            label: Text('Merge'),
                            icon: Icon(Icons.merge_type, size: 15),
                          ),
                          ButtonSegment(
                            value: BackupRestoreMode.replace,
                            label: Text('Replace'),
                            icon: Icon(Icons.swap_horiz, size: 15),
                          ),
                        ],
                        selected: {_restoreMode},
                        onSelectionChanged: (s) =>
                            setState(() => _restoreMode = s.first),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _restoreMode == BackupRestoreMode.merge
                            ? 'Merge keeps existing entries not present in the backup and never overwrites immutable logged hypotheses.'
                            : 'Replace clears all managed non-secret workspace keys before restoring. API keys stay intact.',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: _restoreMode == BackupRestoreMode.replace
                              ? AppColors.warning
                              : AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: _busy ? null : _applyRestore,
                        icon: const Icon(Icons.restore_outlined, size: 16),
                        label: Text(
                          _restoreMode == BackupRestoreMode.merge
                              ? 'Apply Merge Restore'
                              : 'Apply Replace Restore',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_errorMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _errorMessage!,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.negative),
                ),
              ],
              if (_statusMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _statusMessage!,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.positive),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

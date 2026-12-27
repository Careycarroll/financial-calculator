import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/assumption_auditor.dart';
import '../models/run_diff.dart';
import '../models/run_memo_exporter.dart';
import '../models/tool_io_envelope.dart';
import '../models/tool_schema_registry.dart';
import '../services/run_journal_service.dart';
import '../theme/app_theme.dart';

export '../models/tool_schema_registry.dart'
    show buildToolAiPrompt, kToolExampleInputs;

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
  if (!context.mounted) return Future<void>.value();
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
  final TextEditingController _pinNoteCtrl = TextEditingController();
  int _tab = 0; // 0 = Import, 1 = Export
  String? _error;
  bool _copied = false;
  bool _copiedMin = false;
  bool _copiedMemo = false;
  bool _copiedToken = false;
  bool _copiedPrompt = false;
  bool _pinning = false;
  bool _isPinned = false;
  String? _pinnedRunId;
  ToolIoEnvelope? _pendingImport;
  RunDiff? _pendingDiff;
  AuditReport? _pendingAudit;
  late final ToolIoEnvelope _exportEnvelope;
  late final String _effectiveRunId;
  late final String _exportJson;
  late final AuditReport _auditReport;

  @override
  void initState() {
    super.initState();
    _exportEnvelope = widget.buildExportEnvelope();
    _effectiveRunId = _exportEnvelope.runId ??
        ToolIoEnvelope.computeRunId(
          schemaVersion: _exportEnvelope.schemaVersion,
          engineVersion: _exportEnvelope.engineVersion,
          tool: _exportEnvelope.tool,
          inputs: _exportEnvelope.inputs,
          dataSnapshotId: _exportEnvelope.dataSnapshotId,
          seed: _exportEnvelope.seed,
        );
    _exportJson = _exportEnvelope.toPrettyJson();
    _auditReport = AssumptionAuditor.audit(_exportEnvelope);
    _loadExistingPinState();
  }

  Future<void> _loadExistingPinState() async {
    final journal = RunJournalService.instance;
    await journal.ensureLoaded();
    if (!mounted) return;
    final existing = journal.entries
        .where((e) => e.runId == _effectiveRunId && e.pinned)
        .firstOrNull;
    if (existing != null) {
      setState(() {
        _isPinned = true;
        _pinnedRunId = existing.runId;
        if (_pinNoteCtrl.text.isEmpty && existing.note.isNotEmpty) {
          _pinNoteCtrl.text = existing.note;
        }
      });
    }
  }

  Future<void> _pinCurrentRun() async {
    if (_pinning) return;
    setState(() => _pinning = true);
    try {
      final journal = RunJournalService.instance;
      await journal.ensureLoaded();
      final entry = await journal.pinRun(
        _exportEnvelope,
        note: _pinNoteCtrl.text.trim(),
      );
      if (!mounted) return;
      final persistErr = journal.lastPersistError;
      setState(() {
        _isPinned = persistErr == null;
        _pinnedRunId = persistErr == null ? entry.runId : _pinnedRunId;
        _pinning = false;
      });
      if (persistErr != null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(persistErr)),
          );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _pinning = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Failed to pin run: $e')),
        );
    }
  }

  @override
  void dispose() {
    _importCtrl.dispose();
    _pinNoteCtrl.dispose();
    super.dispose();
  }

  String _extractJsonCandidate(String raw) {
    final trimmed = raw.trim();
    final fenceMatch = RegExp(
      r'```(?:json)?\s*([\s\S]*?)```',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (fenceMatch != null) {
      return fenceMatch.group(1)!.trim();
    }
    return trimmed;
  }

  void _previewOrApplyImport() {
    if (_pendingImport != null) {
      widget.onImportEnvelope(_pendingImport!);
      Navigator.of(context).pop();
      return;
    }
    try {
      final raw = _importCtrl.text.trim();
      if (raw.startsWith('Convert the investment thesis/decision') ||
          raw.contains('"bullish | bearish | relativeOutperform"') ||
          raw.startsWith('Update or analyze the "')) {
        setState(() {
          _error =
              'Looks like you pasted the AI prompt template. Send it to an AI first, then paste the returned JSON (or click Load Example).';
        });
        return;
      }
      final candidate = _extractJsonCandidate(raw);
      final env = (candidate.startsWith('z1:') || candidate.startsWith('j1:'))
          ? ToolIoEnvelope.decodeCompactToken(candidate)
          : ToolIoEnvelope.parse(candidate);
      if (env.tool != widget.toolId) {
        setState(() {
          _error =
              'Expected tool "${widget.toolId}", got "${env.tool}".';
        });
        return;
      }
      RunDiff? diff;
      try {
        diff = RunDiff.compare(_exportEnvelope, env);
      } catch (_) {
        diff = null;
      }
      final audit = AssumptionAuditor.audit(env);
      setState(() {
        _error = null;
        _pendingImport = env;
        _pendingDiff = diff;
        _pendingAudit = audit;
      });
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  Future<void> _copyAiPrompt() async {
    final prompt = buildToolAiPrompt(
      toolId: widget.toolId,
      currentEnvelopeJson: _exportEnvelope.toJson(),
      activeAuditFlags: [
        for (final f in _auditReport.flags) '[${f.severity.name}] ${f.code}: ${f.message}',
      ],
    );
    await Clipboard.setData(ClipboardData(text: prompt));
    if (!mounted) return;
    setState(() => _copiedPrompt = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedPrompt = false);
    });
  }

  Future<void> _copyExport() async {
    await Clipboard.setData(ClipboardData(text: _exportJson));
    if (!mounted) return;
    setState(() => _copied = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  Future<void> _copyMinified() async {
    final minJson = ToolIoEnvelope.canonicalJsonEncode(
      _exportEnvelope.toJson(),
    );
    await Clipboard.setData(ClipboardData(text: minJson));
    if (!mounted) return;
    setState(() => _copiedMin = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedMin = false);
    });
  }

  Future<void> _copyMemo() async {
    final md = RunMemoExporter.toMarkdown(
      _exportEnvelope,
      auditReport: _auditReport,
    );
    await Clipboard.setData(ClipboardData(text: md));
    if (!mounted) return;
    setState(() => _copiedMemo = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedMemo = false);
    });
  }

  Future<void> _copyToken() async {
    final token = _exportEnvelope.encodeCompactToken();
    await Clipboard.setData(ClipboardData(text: token));
    if (!mounted) return;
    setState(() => _copiedToken = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedToken = false);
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
                  if (_tab == 0) ...[
                    if (_pendingImport != null) ...[
                      TextButton(
                        onPressed: () => setState(() {
                          _pendingImport = null;
                          _pendingDiff = null;
                          _pendingAudit = null;
                        }),
                        child: const Text('Back'),
                      ),
                      const SizedBox(width: 6),
                    ],
                    FilledButton(
                      onPressed: _previewOrApplyImport,
                      child: Text(
                        _pendingImport == null
                            ? 'Preview Import'
                            : 'Confirm & Apply',
                      ),
                    ),
                  ] else ...[
                    Tooltip(
                      message: 'Compressed z1:/j1: token — smallest bytes for URLs, DB storage & replay',
                      child: OutlinedButton.icon(
                        onPressed: _copyToken,
                        icon: Icon(
                          _copiedToken ? Icons.check : Icons.link,
                          size: 14,
                        ),
                        label: Text(_copiedToken ? 'Copied' : 'Token'),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Tooltip(
                      message: 'Minified canonical JSON — fewest LLM tokens for AI prompts',
                      child: OutlinedButton.icon(
                        onPressed: _copyMinified,
                        icon: Icon(
                          _copiedMin ? Icons.check : Icons.compress,
                          size: 14,
                        ),
                        label: Text(_copiedMin ? 'Copied' : 'Min'),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Tooltip(
                      message: 'Markdown memo with safety audit flags — best for sharing & reading',
                      child: OutlinedButton.icon(
                        onPressed: _copyMemo,
                        icon: Icon(
                          _copiedMemo ? Icons.check : Icons.description_outlined,
                          size: 14,
                        ),
                        label: Text(_copiedMemo ? 'Copied' : 'Memo'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: 'Pretty-printed JSON — easiest for manual inspection & debugging',
                      child: FilledButton.icon(
                        onPressed: _copyExport,
                        icon: Icon(
                          _copied ? Icons.check : Icons.copy,
                          size: 15,
                        ),
                        label: Text(_copied ? 'Copied' : 'JSON'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImportTab() {
    if (_pendingImport != null) {
      return _buildImportPreviewPanel(
        _pendingImport!,
        _pendingDiff,
        _pendingAudit,
      );
    }
    final hasExample = kToolExampleInputs.containsKey(widget.toolId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 6,
          runSpacing: 4,
          children: [
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                minimumSize: const Size(0, 26),
              ),
              onPressed: _copyAiPrompt,
              icon: Icon(
                _copiedPrompt ? Icons.check : Icons.auto_awesome_outlined,
                size: 14,
              ),
              label: Text(
                _copiedPrompt ? 'Copied Prompt' : 'Copy AI Prompt',
                style: const TextStyle(fontSize: 11),
              ),
            ),
            if (hasExample)
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  minimumSize: const Size(0, 26),
                ),
                onPressed: () {
                  final example = ToolIoEnvelope(
                    tool: widget.toolId,
                    timestamp: DateTime.now().toUtc().toIso8601String(),
                    seed: widget.toolId == 'monte_carlo' ? 42 : null,
                    inputs: kToolExampleInputs[widget.toolId]!,
                  );
                  setState(() {
                    _importCtrl.text = example.toPrettyJson();
                    _error = null;
                  });
                },
                icon: const Icon(Icons.auto_fix_high, size: 14),
                label: const Text('Load Example', style: TextStyle(fontSize: 11)),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(
          child: TextField(
            controller: _importCtrl,
            maxLines: null,
            expands: true,
            textAlignVertical: TextAlignVertical.top,
            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            decoration: const InputDecoration(
              hintText: 'Paste ToolIoEnvelope JSON or z1:/j1: token here...',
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

  Widget _buildImportPreviewPanel(
    ToolIoEnvelope pending,
    RunDiff? diff,
    AuditReport? audit,
  ) {
    final hasCritical = audit?.hasCritical ?? false;
    final hasWarnings = audit?.hasWarnings ?? false;
    final bannerColor = hasCritical
        ? AppColors.negative
        : hasWarnings
            ? AppColors.warning
            : AppColors.positive;
    final flagCount = audit?.flags.length ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: bannerColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: bannerColor.withValues(alpha: 0.4)),
          ),
          child: Text(
            hasCritical
                ? 'Import Audit: BLOCKED ($flagCount flag${flagCount == 1 ? '' : 's'}) — review before confirming'
                : flagCount == 0
                    ? 'Import Audit: Clean'
                    : 'Import Audit: $flagCount warning${flagCount == 1 ? '' : 's'}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: bannerColor,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (audit != null && audit.flags.isNotEmpty) ...[
                  const Text(
                    'Audit Flags',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  for (final f in audit.flags)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        '• [${f.severity.name}] ${f.code}: ${f.message}',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  const SizedBox(height: 8),
                ],
                if (diff == null)
                  const Text(
                    'No comparable baseline diff available; confirm to apply imported inputs.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary,
                    ),
                  )
                else if (!diff.hasChanges)
                  const Text(
                    'No changes vs. current studio state.',
                    style: TextStyle(fontSize: 12, color: AppColors.positive),
                  )
                else ...[
                  Text(
                    'RunDiff Preview: ${diff.inputChanges.length} input · ${diff.outputChanges.length} output change(s)',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final d in diff.inputChanges)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        'input.${d.key}: ${d.before} → ${d.after}${d.numericDelta != null ? ' (Δ ${d.numericDelta!.toStringAsFixed(4)})' : ''}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                  for (final d in diff.outputChanges)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        'output.${d.key}: ${d.before} → ${d.after}${d.numericDelta != null ? ' (Δ ${d.numericDelta!.toStringAsFixed(4)})' : ''}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                  if (diff.warningsAdded.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Warnings added: ${diff.warningsAdded.join(', ')}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.warning,
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 8),
                Text(
                  'Imported tool: ${pending.tool} · ${pending.inputs.length} input key(s)',
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildExportTab() {
    final flagCount = _auditReport.flags.length;
    final bannerColor = _auditReport.hasCritical
        ? AppColors.negative
        : _auditReport.hasWarnings
            ? AppColors.warning
            : AppColors.positive;
    final bannerText = _auditReport.hasCritical
        ? 'Audit: BLOCKED ($flagCount flag${flagCount == 1 ? '' : 's'})'
        : flagCount == 0
            ? 'Audit: Clean (safe for automation)'
            : 'Audit: $flagCount advisory flag${flagCount == 1 ? '' : 's'} (no critical)';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: bannerColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: bannerColor.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              Icon(
                _auditReport.hasCritical
                    ? Icons.error_outline
                    : _auditReport.hasWarnings
                        ? Icons.warning_amber_rounded
                        : Icons.verified_user_outlined,
                size: 15,
                color: bannerColor,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  bannerText,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: bannerColor,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _pinNoteCtrl,
                style: const TextStyle(fontSize: 11.5),
                decoration: const InputDecoration(
                  hintText: 'Optional thesis note to pin this run...',
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              onPressed: _pinning ? null : _pinCurrentRun,
              icon: Icon(
                _isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                size: 14,
              ),
              label: Text(
                _isPinned
                    ? 'Pinned · ${(_pinnedRunId ?? _effectiveRunId).substring(0, (_pinnedRunId ?? _effectiveRunId).length > 8 ? 8 : (_pinnedRunId ?? _effectiveRunId).length)}'
                    : 'Pin Run',
                style: const TextStyle(fontSize: 11.5),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Text(
          'Token: URLs/DB/replay (smallest bytes) · Min: AI prompts (fewest tokens) · Memo: Markdown + audit · JSON: pretty debug',
          style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Container(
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
          ),
        ),
      ],
    );
  }
}

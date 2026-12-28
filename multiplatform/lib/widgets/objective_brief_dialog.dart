import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/investing_objective.dart';
import '../models/run_memo_exporter.dart';
import '../models/tool_io_envelope.dart';
import '../navigation/deep_link.dart';
import '../services/ai_chat_service.dart';
import '../services/balance_sheet_store.dart';
import '../services/export_saver_stub.dart'
    if (dart.library.js_interop) '../services/export_saver_web.dart'
    if (dart.library.io) '../services/export_saver_io.dart' as saver;
import '../services/external_ai_brief_service.dart';
import '../services/factor_dataset_loader.dart';
import '../services/guided_help_service.dart';
import '../services/hypothesis_store.dart';
import '../services/market_db_loader_stub.dart'
    if (dart.library.io) '../services/market_db_loader_io.dart'
    as market_db;
import '../services/portfolio_store.dart';
import '../services/retirement_plan_store.dart';
import '../services/run_journal_service.dart';
import '../services/tax_lots_store.dart';
import '../theme/app_theme.dart';

/// Opens the zero-API External AI Investing Objective Brief & Paste-Back dialog.
Future<void> showObjectiveBriefDialog(
  BuildContext context, {
  required void Function(String studioToolId, {ToolIoEnvelope? envelope})
      onRouteToStudio,
  int initialTab = 0,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => ObjectiveBriefDialog(
      onRouteToStudio: onRouteToStudio,
      initialTab: initialTab,
    ),
  );
}

class ObjectiveBriefDialog extends StatefulWidget {
  final void Function(String studioToolId, {ToolIoEnvelope? envelope})
      onRouteToStudio;
  final int initialTab;

  const ObjectiveBriefDialog({
    super.key,
    required this.onRouteToStudio,
    this.initialTab = 0,
  });

  @override
  State<ObjectiveBriefDialog> createState() => _ObjectiveBriefDialogState();
}

class _ObjectiveBriefDialogState extends State<ObjectiveBriefDialog> {
  static const String _objectivePrefsKey = 'fc_investing_objective_v1';

  late int _tab = widget.initialTab;
  InvestingObjective _objective = const InvestingObjective();
  ExternalAiContextOptions _options = const ExternalAiContextOptions();

  final TextEditingController _horizonCtrl = TextEditingController(text: '15');
  final TextEditingController _goalCtrl = TextEditingController();
  final TextEditingController _riskCtrl = TextEditingController();
  final TextEditingController _acctCtrl = TextEditingController();
  final TextEditingController _notesCtrl = TextEditingController();
  final TextEditingController _pasteCtrl = TextEditingController();

  String? _selectedPortfolioId;
  final Set<String> _selectedRunIds = {};
  List<String> _availableTickers = const [];
  ParsedPastedAiPayload? _parsed;
  String? _pasteError;
  String _status = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await PortfolioStore.instance.ensureLoaded();
    await RunJournalService.instance.ensureLoaded();
    await HypothesisStore.instance.ensureLoaded();
    await BalanceSheetStore.instance.ensureLoaded();
    await RetirementPlanStore.instance.ensureLoaded();
    await TaxLotsStore.instance.ensureLoaded();

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_objectivePrefsKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _objective =
              InvestingObjective.fromJson(Map<String, dynamic>.from(decoded));
        }
      }
    } catch (_) {}

    final tickers = <String>{};
    if (!kIsWeb) {
      try {
        tickers.addAll(await market_db.listMarketDbTickers());
      } catch (_) {}
    }
    try {
      final ds = await loadFactorDatasetFromAssets();
      tickers.addAll(ds.preloadedFunds.map((f) => f.ticker.toUpperCase()));
    } catch (_) {}

    final portfolios = PortfolioStore.instance.portfolios;
    if (!mounted) return;
    setState(() {
      _horizonCtrl.text = _objective.horizonYears.toString();
      _goalCtrl.text = _objective.targetGoal;
      _riskCtrl.text = _objective.riskTolerance;
      _acctCtrl.text = _objective.accountMix;
      _notesCtrl.text = _objective.constraintsAndQuestions;
      _selectedPortfolioId =
          portfolios.isNotEmpty ? portfolios.first.id : null;
      _availableTickers = tickers.toList()..sort();
    });
  }

  @override
  void dispose() {
    _horizonCtrl.dispose();
    _goalCtrl.dispose();
    _riskCtrl.dispose();
    _acctCtrl.dispose();
    _notesCtrl.dispose();
    _pasteCtrl.dispose();
    super.dispose();
  }

  InvestingObjective _currentObjective() => _objective.copyWith(
        horizonYears: int.tryParse(_horizonCtrl.text.trim()) ?? 15,
        targetGoal: _goalCtrl.text.trim(),
        riskTolerance: _riskCtrl.text.trim(),
        accountMix: _acctCtrl.text.trim(),
        constraintsAndQuestions: _notesCtrl.text.trim(),
        updatedAt: DateTime.now().toUtc().toIso8601String(),
      );

  Future<void> _persistObjective() async {
    final next = _currentObjective();
    _objective = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_objectivePrefsKey, jsonEncode(next.toJson()));
    } catch (_) {}
  }

  ExternalAiWorkspaceBundle _buildBundle() {
    final portfolios = PortfolioStore.instance.portfolios;
    final selectedPort = _selectedPortfolioId == null
        ? null
        : portfolios.where((p) => p.id == _selectedPortfolioId).firstOrNull;
    final pinnedEntries = RunJournalService.instance.entries
        .where((e) => e.pinned && _selectedRunIds.contains(e.runId))
        .take(3)
        .map((e) => {
              'runId': e.runId,
              'tool': e.envelope.tool,
              'note': e.note,
              'asOfDate': e.envelope.asOfDate,
              if (e.envelope.outputs != null) 'outputs': e.envelope.outputs,
            })
        .toList();

    final ret = RetirementPlanStore.instance;
    final retSummary = {
      'currentAge': ret.currentAge,
      'retirementAge': ret.retirementAge,
      'lifeExpectancy': ret.lifeExpectancy,
      'annualIncome': ret.annualIncome,
      'annualExpenses': ret.annualExpenses,
      'currentSavings': ret.currentSavings,
      'monthlyContribution': ret.monthlyContribution,
      'swrPct': ret.swrPct,
      'inflationPct': ret.inflationPct,
      'ssAnnual': ret.ssAnnual,
      'ssStartAge': ret.ssStartAge,
      'tipsFloorAnnual': ret.tipsFloorAnnual,
      'tipsFloorYears': ret.tipsFloorYears,
    };

    return ExternalAiWorkspaceBundle(
      selectedPortfolio: selectedPort?.toJson(),
      availableTickers: _availableTickers,
      pinnedRuns: pinnedEntries,
      balanceSheetSummary: BalanceSheetStore.instance.data.toJson(),
      retirementPlanSummary: retSummary,
      taxLotsSummary: [
        for (final l in TaxLotsStore.instance.lots) l.toJson(),
      ],
      hypotheses: [
        for (final h in HypothesisStore.instance.dueForReview()) h.toJson(),
      ],
    );
  }

  String _compileBrief() => buildExternalAiBrief(
        objective: _currentObjective(),
        options: _options,
        bundle: _buildBundle(),
      );

  Future<void> _copyMasterPrompt() async {
    await _persistObjective();
    final md = _compileBrief();
    await Clipboard.setData(ClipboardData(text: md));
    GuidedHelpService.instance.markObjectiveBriefCopied();
    if (!mounted) return;
    setState(() => _status = 'Copied Master Prompt (${AiChatService.formatTokenCount(AiChatService.estimateTokens(md))} est. tok).');
  }

  Future<void> _downloadMarkdown() async {
    await _persistObjective();
    final md = _compileBrief();
    final msg = await saver.saveExportText(
      fileName: 'investing_objective_brief.md',
      content: md,
    );
    GuidedHelpService.instance.markObjectiveBriefCopied();
    if (!mounted) return;
    setState(() => _status = msg);
  }

  void _inspectPasted() {
    try {
      final parsed = parsePastedAiPayload(_pasteCtrl.text);
      setState(() {
        _parsed = parsed;
        _pasteError = null;
      });
    } catch (e) {
      setState(() {
        _parsed = null;
        _pasteError = e.toString();
      });
    }
  }

  Future<void> _copyLatestRun({required bool memo}) async {
    final latest = RunJournalService.instance.entries.firstOrNull;
    if (latest == null) {
      setState(() => _status = 'No runs saved in Run Journal yet.');
      return;
    }
    final text = memo
        ? RunMemoExporter.toMarkdown(latest.envelope)
        : latest.envelope.toPrettyJson();
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _status = memo
        ? 'Copied latest run Memo Markdown.'
        : 'Copied latest run JSON.');
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final w = math.max(0.0, math.min(760.0, size.width - 32));
    final h = math.max(0.0, math.min(640.0, size.height - 48));
    final brief = _compileBrief();
    final estTok = AiChatService.estimateTokens(brief);

    return Dialog(
      backgroundColor: AppColors.surface,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: AppColors.border, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: w,
        height: h,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 8),
              child: Row(
                children: [
                  Icon(Icons.assignment_outlined, color: AppColors.accent, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Investing Objective & External AI Brief',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 0, label: Text('Objective & Brief')),
                  ButtonSegment(value: 1, label: Text('Paste AI Plan / JSON')),
                ],
                selected: {_tab},
                onSelectionChanged: (s) => setState(() => _tab = s.first),
              ),
            ),
            const SizedBox(height: 8),
            Divider(height: 1, color: AppColors.border),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: _tab == 0
                    ? _buildObjectiveTab(brief, estTok)
                    : _buildPasteBackTab(),
              ),
            ),
            if (_status.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.bg.withValues(alpha: 0.6),
                  border: Border(top: BorderSide(color: AppColors.border)),
                ),
                child: Text(
                  _status,
                  style: TextStyle(fontSize: 11.5, color: AppColors.positive),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildObjectiveTab(String brief, int estTok) {
    final portfolios = PortfolioStore.instance.portfolios;
    final pinnedRuns =
        RunJournalService.instance.entries.where((e) => e.pinned).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '1. Investing Objective',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<ObjectivePreset>(
          initialValue: _objective.preset,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Goal Preset',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: [
            for (final p in ObjectivePreset.values)
              DropdownMenuItem(value: p, child: Text(p.label)),
          ],
          onChanged: (p) {
            if (p != null) {
              setState(() => _objective = _objective.copyWith(preset: p));
            }
          },
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            SizedBox(
              width: 140,
              child: TextField(
                controller: _horizonCtrl,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Horizon (yrs)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            SizedBox(
              width: 240,
              child: TextField(
                controller: _goalCtrl,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Target Goal / Spend',
                  hintText: 'e.g. \$85k/yr spend or 7% real',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            SizedBox(
              width: 260,
              child: TextField(
                controller: _riskCtrl,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Risk / Max Drawdown',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _acctCtrl,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Account Mix (Taxable / Traditional / Roth)',
            hintText: 'e.g. 40% taxable, 40% 401k, 20% Roth',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _notesCtrl,
          minLines: 2,
          maxLines: 3,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Constraints & Open Questions',
            hintText: 'e.g. Keep emergency fund in T-bills; no leveraged ETFs',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            const Expanded(
              child: Text(
                '2. Workspace Context (Opt-In Privacy Gates)',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
            ),
            Text(
              '~${AiChatService.formatTokenCount(estTok)} est. tok',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: estTok > 6000
                    ? AppColors.warning
                    : AppColors.textSecondary,
              ),
            ),
          ],
        ),
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: _options.includePortfolio,
          title: const Text('Selected Saved Portfolio', style: TextStyle(fontSize: 12)),
          onChanged: (v) => setState(
            () => _options = _options.copyWith(includePortfolio: v ?? false),
          ),
        ),
        if (_options.includePortfolio && portfolios.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: DropdownButtonFormField<String>(
              initialValue: _selectedPortfolioId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Portfolio',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                for (final p in portfolios)
                  DropdownMenuItem(value: p.id, child: Text(p.name)),
              ],
              onChanged: (v) => setState(() => _selectedPortfolioId = v),
            ),
          ),
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: _options.includeTickers,
          title: Text(
            'Available Local Tickers (${_availableTickers.length})',
            style: const TextStyle(fontSize: 12),
          ),
          onChanged: (v) => setState(
            () => _options = _options.copyWith(includeTickers: v ?? false),
          ),
        ),
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: _options.includePinnedRuns,
          title: Text(
            'Pinned Run Journal Snapshots (${pinnedRuns.length} available)',
            style: const TextStyle(fontSize: 12),
          ),
          onChanged: (v) => setState(
            () => _options = _options.copyWith(includePinnedRuns: v ?? false),
          ),
        ),
        if (_options.includePinnedRuns && pinnedRuns.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final r in pinnedRuns.take(6))
                FilterChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    '${r.envelope.tool} (${r.runId.length > 8 ? r.runId.substring(0, 8) : r.runId})',
                    style: const TextStyle(fontSize: 10.5),
                  ),
                  selected: _selectedRunIds.contains(r.runId),
                  onSelected: (sel) => setState(() {
                    if (sel && _selectedRunIds.length < 3) {
                      _selectedRunIds.add(r.runId);
                    } else {
                      _selectedRunIds.remove(r.runId);
                    }
                  }),
                ),
            ],
          ),
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: _options.includePersonalFinances,
          title: const Text(
            'Balance Sheet, Retirement Plan & Tax Lots (off by default)',
            style: TextStyle(fontSize: 12),
          ),
          onChanged: (v) => setState(
            () => _options =
                _options.copyWith(includePersonalFinances: v ?? false),
          ),
        ),
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: _options.includeHypotheses,
          title: const Text('Open / Due Hypotheses', style: TextStyle(fontSize: 12)),
          onChanged: (v) => setState(
            () => _options = _options.copyWith(includeHypotheses: v ?? false),
          ),
        ),
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: _options.includeToolManifest,
          title: Text(
            'Goal-Scoped Tool Schemas (${_objective.preset.scopedToolIds.length} engines)',
            style: const TextStyle(fontSize: 12),
          ),
          onChanged: (v) => setState(
            () => _options = _options.copyWith(includeToolManifest: v ?? false),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            FilledButton.icon(
              onPressed: _copyMasterPrompt,
              icon: const Icon(Icons.copy_all_outlined, size: 16),
              label: const Text('Copy Master Prompt'),
            ),
            OutlinedButton.icon(
              onPressed: _downloadMarkdown,
              icon: const Icon(Icons.download_outlined, size: 16),
              label: const Text('Download .md'),
            ),
            TextButton(
              onPressed: () async {
                await _persistObjective();
                if (!mounted) return;
                setState(() => _status = 'Saved investing objective locally.');
              },
              child: const Text('Save Objective'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Text(
          '3. Master Prompt Preview',
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxHeight: 190),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.bg.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.border),
          ),
          child: SingleChildScrollView(
            child: SelectableText(
              brief,
              style: TextStyle(
                fontSize: 10.5,
                fontFamily: 'monospace',
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPasteBackTab() {
    final parsed = _parsed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Paste a JSON code block returned by your external AI (single ToolIoEnvelope or multi-step pipeline recipe). Code fences are stripped automatically.',
          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _pasteCtrl,
          minLines: 6,
          maxLines: 10,
          decoration: const InputDecoration(
            hintText: '```json\n{"schemaVersion": 1, "tool": "retirement_fire", "inputs": {...}}\n```',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            FilledButton.tonalIcon(
              onPressed: _inspectPasted,
              icon: const Icon(Icons.fact_check_outlined, size: 16),
              label: const Text('Inspect JSON'),
            ),
            TextButton.icon(
              onPressed: () => _copyLatestRun(memo: false),
              icon: const Icon(Icons.copy, size: 15),
              label: const Text('Copy Latest (Min)'),
            ),
            TextButton.icon(
              onPressed: () => _copyLatestRun(memo: true),
              icon: const Icon(Icons.description_outlined, size: 15),
              label: const Text('Copy Latest (Memo)'),
            ),
          ],
        ),
        if (_pasteError != null) ...[
          const SizedBox(height: 10),
          Text(
            _pasteError!,
            style: TextStyle(fontSize: 12, color: AppColors.negative),
          ),
        ],
        if (parsed != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.bg.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: parsed.safeForAutomation
                    ? AppColors.positive
                    : AppColors.warning,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  parsed.kind == PastedAiPayloadKind.pipelineRecipe
                      ? 'Detected: Pipeline Recipe (${parsed.stepCount} steps)${parsed.recipeName != null ? ' — ${parsed.recipeName}' : ''}'
                      : 'Detected: Single Envelope — ${parsed.toolId}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (parsed.audit != null && parsed.audit!.flags.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  for (final f in parsed.audit!.flags)
                    Text(
                      '• [${f.severity.name.toUpperCase()}] ${f.message}',
                      style: TextStyle(
                        fontSize: 11,
                        color: f.severity.name == 'critical'
                            ? AppColors.negative
                            : AppColors.warning,
                      ),
                    ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (parsed.kind == PastedAiPayloadKind.envelope &&
                        parsed.envelope != null)
                      FilledButton.icon(
                        onPressed: () {
                          final target =
                              studioToolIdForEnvelopeTool(parsed.toolId!);
                          Navigator.of(context).pop();
                          widget.onRouteToStudio(
                            target,
                            envelope: parsed.envelope,
                          );
                        },
                        icon: const Icon(Icons.open_in_new, size: 16),
                        label: const Text('Apply to Studio'),
                      )
                    else
                      FilledButton.icon(
                        onPressed: () async {
                          final nav = Navigator.of(context);
                          await Clipboard.setData(
                            ClipboardData(
                              text: const JsonEncoder.withIndent('  ')
                                  .convert(parsed.rawJson),
                            ),
                          );
                          if (!mounted) return;
                          nav.pop();
                          widget.onRouteToStudio('pipeline-studio');
                        },
                        icon: const Icon(Icons.account_tree_outlined, size: 16),
                        label: const Text('Copy & Open Pipeline Studio'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

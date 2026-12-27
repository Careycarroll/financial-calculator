import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../engine/hypothesis_evaluation_engine.dart';
import '../engine/trading_friction_engine.dart';
import '../models/cross_engine_sanity.dart';
import '../models/market_hypothesis.dart';
import '../models/run_diff.dart';
import '../models/run_memo_exporter.dart';
import '../models/run_pdf_exporter.dart';
import '../models/tool_io_envelope.dart';
import '../services/diagnostics_log.dart';
import '../services/export_service.dart';
import '../services/hypothesis_context_service.dart';
import '../services/hypothesis_store.dart';
import '../services/market_snapshot_service.dart';
import '../services/run_journal_service.dart';
import '../services/market_db_loader_stub.dart'
    if (dart.library.io) '../services/market_db_loader_io.dart'
    as market_db;
import '../theme/app_theme.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/studio_templates.dart';
import '../widgets/ticker_picker_dialog.dart';
import '../widgets/tool_json_io_dialog.dart';

part 'hypothesis_journal_review_dialog.dart';
part 'hypothesis_journal_thesis_tab.dart';
part 'hypothesis_journal_queue_tab.dart';
part 'hypothesis_journal_analytics_tabs.dart';
part 'hypothesis_journal_runs_tab.dart';

/// Studio for logging immutable [MarketHypothesis] records, appending
/// post-mortem [HypothesisReview]s, tracking calibration hit rates, and
/// testing swap-vs-hold trading friction (`#224` + `#225`).
class HypothesisJournalScreen extends StatefulWidget {
  const HypothesisJournalScreen({super.key});

  @override
  State<HypothesisJournalScreen> createState() =>
      _HypothesisJournalScreenState();
}

class _HypothesisJournalScreenState extends State<HypothesisJournalScreen> {
  final HypothesisStore _store = HypothesisStore.instance;
  final RunJournalService _runJournal = RunJournalService.instance;

  int _activeTab = 0; // 0 = Queue, 1 = New Thesis, 2 = Calibration, 3 = Friction Lab, 4 = Runs & Diff
  HypothesisStatus? _statusFilter; // null = All
  String? _runToolFilter; // null = All tools
  String? _diffBeforeRunId;
  String? _diffAfterRunId;

  // New Hypothesis sidebar form state
  final _asOfCtrl = TextEditingController(text: _todayIso());
  final _tickersCtrl = TextEditingController(text: 'SMH');
  final _benchmarkCtrl = TextEditingController(text: 'SPY');
  final _counterfactualCtrl = TextEditingController();
  final _summaryCtrl = TextEditingController();
  final _reasoningCtrl = TextEditingController();
  final _invalidationCtrl = TextEditingController();
  final _dataLabelCtrl = TextEditingController();
  final _dataValueCtrl = TextEditingController();
  final _articleTitleCtrl = TextEditingController();
  final _articleUrlCtrl = TextEditingController();
  final _articleExcerptCtrl = TextEditingController();
  final _positionSizeCtrl = TextEditingController();
  final _expectedExcessCtrl = TextEditingController();
  final _stopRuleCtrl = TextEditingController();
  final List<HypothesisDataPoint> _draftDataPoints = [];
  final List<HypothesisArticle> _draftArticles = [];
  final List<String> _draftLinkedRunIds = [];
  HypothesisMacroContext? _draftMacro;
  bool _pullingContext = false;
  bool _evaluatingDue = false;
  final Map<String, HypothesisReview> _autoPreviews = {};
  final Map<String, SnapshotVerification> _snapshotChecks = {};
  HypothesisCategory _category = HypothesisCategory.macro;
  HypothesisDirection _direction = HypothesisDirection.relativeOutperform;
  HypothesisDecision _decision = HypothesisDecision.watch;
  int _horizonDays = 63;
  int _confidence = 3;

  // Friction Lab (#225) state
  final _notionalCtrl = TextEditingController(text: '25000');
  final _fromTickerCtrl = TextEditingController(text: 'SPY');
  final _toTickerCtrl = TextEditingController(text: 'SMH');
  final _edgePctCtrl = TextEditingController(text: '1.5');
  final _gainPctCtrl = TextEditingController(text: '10');
  final _horizonYearsCtrl = TextEditingController(text: '1.0');
  LiquidityTier _fromTier = LiquidityTier.ultraLiquidEtf;
  LiquidityTier _toTier = LiquidityTier.midCap;
  AccountTaxType _accountType = AccountTaxType.taxAdvantaged;
  bool _isLongTermGain = true;
  bool _includeExitRoundTrip = false;

  static String _todayIso() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    _store.addListener(_onStoreChanged);
    _runJournal.addListener(_onStoreChanged);
    _store.ensureLoaded();
    _runJournal.ensureLoaded();
  }

  @override
  void dispose() {
    _store.removeListener(_onStoreChanged);
    _runJournal.removeListener(_onStoreChanged);
    _asOfCtrl.dispose();
    _tickersCtrl.dispose();
    _benchmarkCtrl.dispose();
    _counterfactualCtrl.dispose();
    _summaryCtrl.dispose();
    _reasoningCtrl.dispose();
    _invalidationCtrl.dispose();
    _dataLabelCtrl.dispose();
    _dataValueCtrl.dispose();
    _articleTitleCtrl.dispose();
    _articleUrlCtrl.dispose();
    _articleExcerptCtrl.dispose();
    _positionSizeCtrl.dispose();
    _expectedExcessCtrl.dispose();
    _stopRuleCtrl.dispose();
    _notionalCtrl.dispose();
    _fromTickerCtrl.dispose();
    _toTickerCtrl.dispose();
    _edgePctCtrl.dispose();
    _gainPctCtrl.dispose();
    _horizonYearsCtrl.dispose();
    super.dispose();
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  ToolIoEnvelope _buildEnvelope() {
    final allReviews = [
      for (final h in _store.hypotheses) ..._store.reviewsFor(h.id),
    ];
    return ToolIoEnvelope.now(
      tool: 'hypothesis_journal',
      inputs: {
        'hypotheses': [for (final h in _store.hypotheses) h.toJson()],
        'reviews': [for (final r in allReviews) r.toJson()],
      },
      outputs: {
        'count': _store.hypotheses.length,
        'reviewedCount': _store.reviewed().length,
      },
    );
  }

  ExportPayload _buildExportPayload() {
    final rows = <List<String>>[];
    for (final h in _store.hypotheses) {
      final r = _store.latestReviewFor(h.id);
      rows.add([
        h.id,
        h.asOfDate,
        h.category.name,
        h.affectedTickers.join(';'),
        h.direction.name,
        h.benchmarkTicker,
        h.counterfactualTicker ?? '',
        '${h.horizonDays}',
        '${h.confidence}',
        h.decision.name,
        h.eventSummary,
        _store.statusFor(h).name,
        h.dataSnapshotId ?? '',
        r != null ? (r.grossReturnDecimal * 100).toStringAsFixed(2) : '',
        r != null ? (r.netExcessReturnDecimal * 100).toStringAsFixed(2) : '',
        r != null ? (r.hit ? 'true' : 'false') : '',
      ]);
    }
    return ExportPayload(
      baseFileName: 'hypothesis_journal',
      csvHeaders: const [
        'id',
        'asOfDate',
        'category',
        'tickers',
        'direction',
        'benchmark',
        'counterfactual',
        'horizonDays',
        'confidence',
        'decision',
        'eventSummary',
        'status',
        'dataSnapshotId',
        'grossReturnPct',
        'netExcessReturnPct',
        'hit',
      ],
      csvRows: rows,
      jsonPayload: _buildEnvelope().toJson(),
    );
  }

  void _loadSampleThesis() {
    setState(() {
      _asOfCtrl.text = '2026-01-15';
      _tickersCtrl.text = 'SMH, NVDA';
      _benchmarkCtrl.text = 'SPY';
      _summaryCtrl.text = 'Hyperscaler AI capex guidance raised YoY';
      _reasoningCtrl.text =
          'Multi-quarter backlog expansion should support semiconductor outperformance.';
      _invalidationCtrl.text = 'Capex guidance cut > 10% or book-to-bill < 0.9.';
      _category = HypothesisCategory.industry;
      _direction = HypothesisDirection.relativeOutperform;
      _decision = HypothesisDecision.swap;
      _horizonDays = 63;
      _confidence = 4;
      _draftDataPoints
        ..clear()
        ..addAll(const [
          HypothesisDataPoint(
            label: 'Cloud Capex YoY',
            value: '+32%',
            source: 'Earnings release',
          ),
          HypothesisDataPoint(
            label: 'SMH / SPY 3M Rel',
            value: '+4.8%',
          ),
        ]);
    });
  }

  List<String> _parseTickers(String raw) => raw
      .split(',')
      .map((t) => t.trim().toUpperCase())
      .where((t) => t.isNotEmpty)
      .toList();

  void _openMultiTickerPicker() {
    final current = _parseTickers(_tickersCtrl.text);
    showTickerPickerDialog(
      context,
      activeTickers: current,
      onLoadTickers: (raw) {
        final merged = <String>{
          ..._parseTickers(_tickersCtrl.text),
          ...raw
              .split(RegExp(r'[,\s]+'))
              .map((t) => t.trim().toUpperCase())
              .where((t) => t.isNotEmpty),
        };
        setState(() => _tickersCtrl.text = merged.join(', '));
        _pullMacroAndNews();
      },
      onLoadPortfolio: (portfolio) {
        final tickers = portfolio.holdings
            .map((h) => h.ticker.trim().toUpperCase())
            .where((t) => t.isNotEmpty)
            .toSet();
        setState(() {
          _tickersCtrl.text = tickers.join(', ');
          if (portfolio.benchmarkTicker.trim().isNotEmpty) {
            _benchmarkCtrl.text =
                portfolio.benchmarkTicker.trim().toUpperCase();
          }
        });
        _pullMacroAndNews();
      },
    );
  }

  void _openSingleTickerPicker(TextEditingController ctrl) {
    final current = ctrl.text.trim().toUpperCase();
    showTickerPickerDialog(
      context,
      activeTickers: current.isEmpty ? const [] : [current],
      onLoadTickers: (raw) {
        final first = raw
            .split(RegExp(r'[,\s]+'))
            .map((t) => t.trim().toUpperCase())
            .where((t) => t.isNotEmpty)
            .firstOrNull;
        if (first != null) setState(() => ctrl.text = first);
      },
    );
  }

  Future<void> _pullMacroAndNews({bool forceLiveNews = false}) async {
    final tickers = _parseTickers(_tickersCtrl.text);
    if (_pullingContext) return;
    setState(() => _pullingContext = true);

    final bundle = await HypothesisContextService.fetchContext(
      tickers: tickers,
      asOfDate: _asOfCtrl.text.trim(),
      forceLiveNews: forceLiveNews,
      existingTitles: {for (final a in _draftArticles) a.title},
      existingArticleCount: _draftArticles.length,
    );

    if (!mounted) return;
    setState(() {
      _pullingContext = false;
      if (bundle.macro != null) _draftMacro = bundle.macro;
      _draftArticles.addAll(bundle.articles);
    });
    _showSnack(bundle.statusMessage);
  }

  Future<void> _evaluateAllDue() async {
    if (_evaluatingDue) return;
    final dueList = _store.dueForReview();
    if (dueList.isEmpty) {
      _showSnack('No theses are currently due for review.');
      return;
    }
    setState(() => _evaluatingDue = true);
    try {
      final uniqueSymbols = <String>{
        for (final h in dueList) ...h.affectedTickers,
        for (final h in dueList) h.benchmarkTicker.trim().toUpperCase(),
        for (final h in dueList)
          if (h.counterfactualTicker != null)
            h.counterfactualTicker!.trim().toUpperCase(),
      };
      final seriesMap = <String, List<DailyPricePoint>>{};
      for (final sym in uniqueSymbols) {
        seriesMap[sym] = await market_db.loadMarketDbDailySeries(sym);
      }

      int evaluatedCount = 0;
      int mismatchCount = 0;
      final nextPreviews = <String, HypothesisReview>{..._autoPreviews};
      final nextChecks = <String, SnapshotVerification>{..._snapshotChecks};
      for (final h in dueList) {
        final check = MarketSnapshotService.verifyDailySnapshot(
          pinnedSnapshotId: h.dataSnapshotId,
          asOfDate: h.asOfDate,
          seriesByTicker: seriesMap,
        );
        nextChecks[h.id] = check;
        if (check.isMismatch) {
          mismatchCount++;
          DiagnosticsLog.instance.log(
            'JOURNAL',
            'Snapshot mismatch for "${h.eventSummary}" (${h.id}) as of ${h.asOfDate}: '
                'pinned=${check.shortId(check.pinnedId)} vs current=${check.shortId(check.currentId)}.',
            tag: DiagnosticTag.warn,
          );
        }
        final defaultBps = HypothesisContextService.estimateDefaultFrictionBps(
          h.affectedTickers,
          benchmarkTicker: h.benchmarkTicker,
        );
        final preview = evaluateHypothesisOnDailySeries(
          hypothesis: h,
          priceSeriesByTicker: seriesMap,
          frictionBps: defaultBps,
        );
        if (preview != null) {
          nextPreviews[h.id] = preview;
          evaluatedCount++;
        }
      }
      if (!mounted) return;
      setState(() {
        _evaluatingDue = false;
        _autoPreviews
          ..clear()
          ..addAll(nextPreviews);
        _snapshotChecks
          ..clear()
          ..addAll(nextChecks);
      });
      _showSnack(
        mismatchCount > 0
            ? 'Evaluated $evaluatedCount of ${dueList.length} due thesis(es); $mismatchCount snapshot mismatch(es) detected.'
            : 'Evaluated $evaluatedCount of ${dueList.length} due thesis(es) from Market DB.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _evaluatingDue = false);
      _showSnack('Batch evaluation failed: $e', isError: true);
    }
  }

  Future<void> _copyAiPrompt() async {
    final prompt = HypothesisContextService.buildAiThesisPrompt(
      asOfDate: _asOfCtrl.text.trim(),
    );
    await Clipboard.setData(ClipboardData(text: prompt));
    _showSnack('Copied AI thesis JSON prompt to clipboard.');
  }

  Future<void> _saveHypothesis() async {
    final tickers = _parseTickers(_tickersCtrl.text);
    final summary = _summaryCtrl.text.trim();
    if (summary.isEmpty) {
      _showSnack('Enter an event summary before saving.', isError: true);
      return;
    }
    try {
      final nowIso = DateTime.now().toIso8601String();
      final asOf = _asOfCtrl.text.trim();
      final bench = _benchmarkCtrl.text.trim().isEmpty
          ? 'SPY'
          : _benchmarkCtrl.text.trim().toUpperCase();
      final cf = _counterfactualCtrl.text.trim().isEmpty
          ? null
          : _counterfactualCtrl.text.trim().toUpperCase();
      final snapshotId = await MarketSnapshotService.tryPinDailySnapshotFromDb(
        tickers: tickers,
        asOfDate: asOf,
        benchmarkTicker: bench,
        counterfactualTicker: cf,
      );
      final hyp = MarketHypothesis(
        id: 'hyp_${DateTime.now().microsecondsSinceEpoch}',
        asOfDate: asOf,
        category: _category,
        eventSummary: summary,
        reasoning: _reasoningCtrl.text.trim(),
        invalidationNote: _invalidationCtrl.text.trim(),
        dataPoints: List.of(_draftDataPoints),
        articles: List.of(_draftArticles),
        affectedTickers: tickers,
        direction: _direction,
        benchmarkTicker: bench,
        counterfactualTicker: cf,
        horizonDays: _horizonDays,
        confidence: _confidence,
        decision: _decision,
        positionSizePct: double.tryParse(_positionSizeCtrl.text.trim()),
        expectedExcessDecimal:
            double.tryParse(_expectedExcessCtrl.text.trim()) != null
                ? double.parse(_expectedExcessCtrl.text.trim()) / 100.0
                : null,
        stopRule: _stopRuleCtrl.text.trim().isEmpty
            ? null
            : _stopRuleCtrl.text.trim(),
        linkedRunIds: List.of(_draftLinkedRunIds),
        dataSnapshotId: snapshotId,
        macroContext: _draftMacro,
        createdAt: nowIso,
      );
      await _store.addHypothesis(hyp);
      if (!mounted) return;
      setState(() {
        _summaryCtrl.clear();
        _reasoningCtrl.clear();
        _invalidationCtrl.clear();
        _positionSizeCtrl.clear();
        _expectedExcessCtrl.clear();
        _stopRuleCtrl.clear();
        _draftDataPoints.clear();
        _draftArticles.clear();
        _draftLinkedRunIds.clear();
        _draftMacro = null;
        _activeTab = 0;
      });
      _showSnack('Hypothesis locked & saved.');
    } catch (e) {
      _showSnack('$e', isError: true);
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Row(
            children: [
              Icon(
                isError ? Icons.error_outline : Icons.check_circle_outline,
                size: 18,
                color: isError ? AppColors.negative : AppColors.positive,
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(message)),
            ],
          ),
        ),
      );
  }

  Future<void> _importEnvelope(ToolIoEnvelope env) async {
    int addedHyp = 0;
    int skippedHyp = 0;
    int addedRev = 0;
    int skippedRev = 0;

    try {
      await _store.ensureLoaded();
      final rawHyps = env.inputs['hypotheses'];
      if (rawHyps is List) {
        final existingIds = {for (final h in _store.hypotheses) h.id};
        for (final entry in rawHyps) {
          if (entry is! Map) {
            skippedHyp++;
            continue;
          }
          final hyp =
              MarketHypothesis.fromJson(Map<String, dynamic>.from(entry));
          if (existingIds.contains(hyp.id)) {
            skippedHyp++;
            continue;
          }
          await _store.addHypothesis(hyp);
          existingIds.add(hyp.id);
          addedHyp++;
        }
      }

      final rawReviews = env.inputs['reviews'];
      if (rawReviews is List) {
        final existingIds = {for (final h in _store.hypotheses) h.id};
        for (final entry in rawReviews) {
          if (entry is! Map) {
            skippedRev++;
            continue;
          }
          final rev =
              HypothesisReview.fromJson(Map<String, dynamic>.from(entry));
          if (!existingIds.contains(rev.hypothesisId)) {
            skippedRev++;
            continue;
          }
          final dup = _store
              .reviewsFor(rev.hypothesisId)
              .any((r) => r.reviewedAt == rev.reviewedAt);
          if (dup) {
            skippedRev++;
            continue;
          }
          await _store.appendReview(rev);
          addedRev++;
        }
      }

      final skipped = skippedHyp + skippedRev;
      final skipNote = skipped > 0 ? ' ($skipped skipped)' : '';
      _showSnack(
        'Imported $addedHyp hypothesis(es), $addedRev review(s)$skipNote.',
      );
      if (mounted && addedHyp > 0) {
        setState(() => _activeTab = 0);
      }
    } catch (e) {
      _showSnack('Import failed: $e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StudioScaffold(
      title: 'Hypothesis & Event Journal',
      subtitle:
          'Immutable thesis snapshots, post-mortem reviews, calibration & swap friction check',
      jsonIoButton: ToolJsonIoButton(
        toolId: 'hypothesis_journal',
        buildExportEnvelope: _buildEnvelope,
        onImportEnvelope: _importEnvelope,
      ),
      headerActions: [
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            minimumSize: const Size(0, 28),
          ),
          onPressed: _copyAiPrompt,
          icon: const Icon(Icons.content_copy_outlined, size: 13),
          label: const Text('Copy AI Prompt', style: TextStyle(fontSize: 11)),
        ),
      ],
      exportButton: ExportMenuButton(buildPayload: _buildExportPayload),
      sections: [
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(
              value: 0,
              icon: Icon(Icons.fact_check_outlined, size: 16),
              label: Text('Queue'),
            ),
            ButtonSegment(
              value: 1,
              icon: Icon(Icons.add_box_outlined, size: 16),
              label: Text('New Thesis'),
            ),
            ButtonSegment(
              value: 2,
              icon: Icon(Icons.analytics_outlined, size: 16),
              label: Text('Calibration'),
            ),
            ButtonSegment(
              value: 3,
              icon: Icon(Icons.swap_horiz, size: 16),
              label: Text('Friction Lab'),
            ),
            ButtonSegment(
              value: 4,
              icon: Icon(Icons.compare_arrows, size: 16),
              label: Text('Runs & Diff'),
            ),
          ],
          selected: {_activeTab},
          onSelectionChanged: (s) => setState(() => _activeTab = s.first),
        ),
        if (_activeTab == 0) _buildQueueTab(),
        if (_activeTab == 1) _buildNewThesisTab(),
        if (_activeTab == 2) _buildCalibrationTab(),
        if (_activeTab == 3) _buildFrictionLabTab(),
        if (_activeTab == 4) _buildRunsTab(),
      ],
    );
  }

  void _rebuild(VoidCallback fn) => setState(fn);
}

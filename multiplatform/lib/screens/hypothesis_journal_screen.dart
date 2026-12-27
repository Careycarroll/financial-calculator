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

  Future<void> _openReviewDialog(MarketHypothesis h) async {
    final cached = _autoPreviews[h.id];
    final defaultBps = HypothesisContextService.estimateDefaultFrictionBps(
      h.affectedTickers,
      benchmarkTicker: h.benchmarkTicker,
    );
    final grossCtrl = TextEditingController(
      text: cached != null
          ? (cached.grossReturnDecimal * 100).toStringAsFixed(2)
          : '0.0',
    );
    final benchCtrl = TextEditingController(
      text: cached != null
          ? (cached.benchmarkReturnDecimal * 100).toStringAsFixed(2)
          : '0.0',
    );
    final cfTicker = h.counterfactualTicker;
    final cfCtrl = cfTicker != null
        ? TextEditingController(
            text: cached?.counterfactualReturnDecimal != null
                ? (cached!.counterfactualReturnDecimal! * 100)
                    .toStringAsFixed(2)
                : '',
          )
        : null;
    final ddCtrl = TextEditingController(
      text: cached != null
          ? (cached.maxDrawdownDecimal * 100).toStringAsFixed(2)
          : '0.0',
    );
    final frictionCtrl = TextEditingController(
      text: (cached?.frictionBps ?? defaultBps).toStringAsFixed(1),
    );
    final noteCtrl = TextEditingController();
    bool invalidationTriggered = false;
    bool pullingDb = false;
    String? dbStatus = cached != null
        ? 'Pre-filled from batch check: ${cached.entryDate} → ${cached.exitDate} (${cached.tradingDaysElapsed}d).'
        : 'Default friction est.: ${defaultBps.toStringAsFixed(1)} bps (from LiquidityTier).';
    String entryDate = cached?.entryDate ?? h.asOfDate;
    String exitDate = _todayIso();
    int tradingDaysElapsed = h.horizonDays;
    SnapshotVerification? snapshotCheck = _snapshotChecks[h.id];
    String? reviewSnapshotId;

    Future<void> pullFromMarketDb(StateSetter setLocal) async {
      setLocal(() {
        pullingDb = true;
        dbStatus = null;
      });
      try {
        final seriesMap = <String, List<DailyPricePoint>>{};
        final symbols = <String>{
          ...h.affectedTickers,
          h.benchmarkTicker.trim().toUpperCase(),
          if (cfTicker != null) cfTicker.trim().toUpperCase(),
        };
        for (final sym in symbols) {
          seriesMap[sym] = await market_db.loadMarketDbDailySeries(sym);
        }
        final check = MarketSnapshotService.verifyDailySnapshot(
          pinnedSnapshotId: h.dataSnapshotId,
          asOfDate: h.asOfDate,
          seriesByTicker: seriesMap,
        );
        snapshotCheck = check;
        if (mounted) setState(() => _snapshotChecks[h.id] = check);
        if (check.isMismatch) {
          DiagnosticsLog.instance.log(
            'JOURNAL',
            'Snapshot mismatch during review of "${h.eventSummary}" (${h.id}): '
                'pinned=${check.shortId(check.pinnedId)} vs current=${check.shortId(check.currentId)}.',
            tag: DiagnosticTag.warn,
          );
        }
        final frictionBps = (double.tryParse(frictionCtrl.text) ?? 0.0)
            .clamp(0.0, 10000.0)
            .toDouble();
        final evaluated = evaluateHypothesisOnDailySeries(
          hypothesis: h,
          priceSeriesByTicker: seriesMap,
          frictionBps: frictionBps,
        );
        if (evaluated == null) {
          setLocal(() {
            pullingDb = false;
            dbStatus =
                'Insufficient Market DB daily prices for ${h.horizonDays}d from ${h.asOfDate} — enter manually.';
          });
          return;
        }
        grossCtrl.text = (evaluated.grossReturnDecimal * 100).toStringAsFixed(2);
        benchCtrl.text =
            (evaluated.benchmarkReturnDecimal * 100).toStringAsFixed(2);
        if (cfCtrl != null && evaluated.counterfactualReturnDecimal != null) {
          cfCtrl.text =
              (evaluated.counterfactualReturnDecimal! * 100).toStringAsFixed(2);
        }
        ddCtrl.text = (evaluated.maxDrawdownDecimal * 100).toStringAsFixed(2);
        entryDate = evaluated.entryDate;
        exitDate = evaluated.exitDate;
        tradingDaysElapsed = evaluated.tradingDaysElapsed;
        reviewSnapshotId = MarketSnapshotService.idForDailySeries(
          seriesMap,
          asOfDate: exitDate,
        );
        setLocal(() {
          pullingDb = false;
          dbStatus =
              'Loaded from Market DB: $entryDate → $exitDate ($tradingDaysElapsed trading days).';
        });
      } catch (e) {
        setLocal(() {
          pullingDb = false;
          dbStatus = 'Market DB lookup failed: $e';
        });
      }
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Append Post-Mortem Review'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    h.eventSummary,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: pullingDb ? null : () => pullFromMarketDb(setLocal),
                    icon: pullingDb
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.storage_outlined, size: 15),
                    label: Text(
                      pullingDb
                          ? 'Loading Market DB...'
                          : 'Auto-Evaluate from Market DB',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  if (dbStatus != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      dbStatus!,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                  if (snapshotCheck != null && snapshotCheck!.isMismatch) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.warning.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: AppColors.warning.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        'Data snapshot mismatch as of ${h.asOfDate}: pinned '
                        '${snapshotCheck!.shortId(snapshotCheck!.pinnedId)} vs current '
                        '${snapshotCheck!.shortId(snapshotCheck!.currentId)}. '
                        'Historical prices on/before entry may have been restated (split/dividend).',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.warning,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: grossCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Gross Return (%)',
                            isDense: true,
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                              signed: true, decimal: true),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: benchCtrl,
                          decoration: InputDecoration(
                            labelText: '${h.benchmarkTicker} Return (%)',
                            isDense: true,
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                              signed: true, decimal: true),
                        ),
                      ),
                    ],
                  ),
                  if (cfCtrl != null && cfTicker != null) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: cfCtrl,
                      decoration: InputDecoration(
                        labelText: '$cfTicker Counterfactual Return (%)',
                        hintText: 'Optional do-nothing hurdle',
                        isDense: true,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                          signed: true, decimal: true),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: ddCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Max Drawdown (%)',
                            isDense: true,
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                              signed: true, decimal: true),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: frictionCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Friction (bps)',
                            isDense: true,
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Invalidation rule triggered'),
                    value: invalidationTriggered,
                    onChanged: (v) =>
                        setLocal(() => invalidationTriggered = v ?? false),
                  ),
                  TextField(
                    controller: noteCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Post-mortem note',
                      hintText: 'What worked, what surprised you?',
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save Review'),
            ),
          ],
        ),
      ),
    );

    if (saved != true) {
      grossCtrl.dispose();
      benchCtrl.dispose();
      cfCtrl?.dispose();
      ddCtrl.dispose();
      frictionCtrl.dispose();
      noteCtrl.dispose();
      return;
    }

    final gross = (double.tryParse(grossCtrl.text) ?? 0.0) / 100.0;
    final bench = (double.tryParse(benchCtrl.text) ?? 0.0) / 100.0;
    final cfParsed =
        cfCtrl != null ? double.tryParse(cfCtrl.text.trim()) : null;
    final cfReturn = cfParsed != null ? cfParsed / 100.0 : null;
    final cfExcess = cfReturn != null ? gross - cfReturn : null;
    final dd = (double.tryParse(ddCtrl.text) ?? 0.0) / 100.0;
    final frictionBps = (double.tryParse(frictionCtrl.text) ?? 0.0)
        .clamp(0.0, 10000.0)
        .toDouble();
    final excess = gross - bench;
    final frictionDec = frictionBps / 10000.0;
    final netExcess = switch (h.direction) {
      HypothesisDirection.bearish => -gross - frictionDec,
      HypothesisDirection.bullish ||
      HypothesisDirection.relativeOutperform =>
        excess - frictionDec,
    };
    final hit = switch (h.direction) {
      HypothesisDirection.bullish => gross > 0,
      HypothesisDirection.bearish => gross < 0,
      HypothesisDirection.relativeOutperform => excess > 0,
    };

    await _store.appendReview(
      HypothesisReview(
        hypothesisId: h.id,
        reviewedAt: DateTime.now().toIso8601String(),
        entryDate: entryDate,
        exitDate: exitDate,
        tradingDaysElapsed: tradingDaysElapsed,
        grossReturnDecimal: gross,
        benchmarkReturnDecimal: bench,
        excessReturnDecimal: excess,
        counterfactualReturnDecimal: cfReturn,
        counterfactualExcessReturnDecimal: cfExcess,
        frictionBps: frictionBps,
        netExcessReturnDecimal: netExcess,
        maxDrawdownDecimal: dd > 0 ? -dd : dd,
        hit: hit,
        invalidationTriggered: invalidationTriggered,
        postMortemNote: noteCtrl.text.trim(),
        dataSnapshotId: reviewSnapshotId,
      ),
    );

    grossCtrl.dispose();
    benchCtrl.dispose();
    cfCtrl?.dispose();
    ddCtrl.dispose();
    frictionCtrl.dispose();
    noteCtrl.dispose();
    _showSnack('Review appended (original thesis preserved).');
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

  Widget _buildNewThesisTab() {
    final leftFields = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Log New Hypothesis',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
            TextButton(
              onPressed: _loadSampleThesis,
              child: const Text('Load Sample',
                  style: TextStyle(fontSize: 11.5)),
            ),
          ],
        ),
            const SizedBox(height: 8),
            TextField(
              controller: _asOfCtrl,
              decoration: const InputDecoration(
                labelText: 'As-Of Date (YYYY-MM-DD)',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _tickersCtrl,
                    decoration: InputDecoration(
                      labelText: 'Tickers',
                      isDense: true,
                      suffixIcon: IconButton(
                        tooltip: 'Browse tickers & saved portfolios',
                        icon: const Icon(Icons.manage_search, size: 18),
                        onPressed: _openMultiTickerPicker,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 96,
                  child: TextField(
                    controller: _benchmarkCtrl,
                    decoration: InputDecoration(
                      labelText: 'Bench',
                      isDense: true,
                      suffixIcon: IconButton(
                        tooltip: 'Pick benchmark ticker',
                        icon: const Icon(Icons.manage_search, size: 16),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: () =>
                            _openSingleTickerPicker(_benchmarkCtrl),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 108,
                  child: TextField(
                    controller: _counterfactualCtrl,
                    decoration: InputDecoration(
                      labelText: 'CF (opt)',
                      hintText: 'SGOV',
                      isDense: true,
                      suffixIcon: IconButton(
                        tooltip: 'Pick counterfactual ticker',
                        icon: const Icon(Icons.manage_search, size: 16),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: () =>
                            _openSingleTickerPicker(_counterfactualCtrl),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<HypothesisCategory>(
              initialValue: _category,
              isDense: true,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Category',
                isDense: true,
              ),
              items: [
                for (final c in HypothesisCategory.values)
                  DropdownMenuItem(
                    value: c,
                    child: Text(c.label, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _category = v);
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<HypothesisDirection>(
              initialValue: _direction,
              isDense: true,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Direction',
                isDense: true,
              ),
              items: [
                for (final d in HypothesisDirection.values)
                  DropdownMenuItem(
                    value: d,
                    child: Text(d.label, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _direction = v);
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _horizonDays,
                    isDense: true,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Horizon',
                      isDense: true,
                    ),
                    items: [
                      for (final h in MarketHypothesis.standardHorizons)
                        DropdownMenuItem(value: h, child: Text('${h}d')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _horizonDays = v);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<HypothesisDecision>(
                    initialValue: _decision,
                    isDense: true,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Decision',
                      isDense: true,
                    ),
                    items: [
                      for (final d in HypothesisDecision.values)
                        DropdownMenuItem(
                          value: d,
                          child: Text(d.label, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _decision = v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  'Confidence: $_confidence / 5',
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary),
                ),
                Expanded(
                  child: Slider(
                    value: _confidence.toDouble(),
                    min: 1,
                    max: 5,
                    divisions: 4,
                    onChanged: (v) =>
                        setState(() => _confidence = v.round()),
                  ),
                ),
              ],
            ),
            TextField(
              controller: _summaryCtrl,
              decoration: const InputDecoration(
                labelText: 'Event Summary',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _reasoningCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Reasoning',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _invalidationCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Invalidation Rule',
                isDense: true,
              ),
            ),
          ],
        );

    final rightContext = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
            const Text(
              'Snapshot Data Points',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _dataLabelCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Metric',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 80,
                  child: TextField(
                    controller: _dataValueCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Value',
                      isDense: true,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Add data point',
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  onPressed: () {
                    final l = _dataLabelCtrl.text.trim();
                    final v = _dataValueCtrl.text.trim();
                    if (l.isEmpty || v.isEmpty) return;
                    setState(() {
                      _draftDataPoints
                          .add(HypothesisDataPoint(label: l, value: v));
                      _dataLabelCtrl.clear();
                      _dataValueCtrl.clear();
                    });
                  },
                ),
              ],
            ),
            if (_draftDataPoints.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (int i = 0; i < _draftDataPoints.length; i++)
                    InputChip(
                      label: Text(
                        '${_draftDataPoints[i].label}: ${_draftDataPoints[i].value}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      onDeleted: () =>
                          setState(() => _draftDataPoints.removeAt(i)),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _pullingContext
                  ? null
                  : () => _pullMacroAndNews(forceLiveNews: true),
              icon: _pullingContext
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_awesome_outlined, size: 15),
              label: Text(
                _pullingContext
                    ? 'Pulling Macro & News...'
                    : 'Auto-Pull Macro & News',
                style: const TextStyle(fontSize: 11.5),
              ),
            ),
            if (_draftMacro != null) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (_draftMacro!.vix != null)
                    Chip(
                      label: Text('VIX ${_draftMacro!.vix!.toStringAsFixed(1)}',
                          style: const TextStyle(fontSize: 10.5)),
                      visualDensity: VisualDensity.compact,
                    ),
                  if (_draftMacro!.spy1mPct != null)
                    Chip(
                      label: Text(
                          'SPY 1M ${(_draftMacro!.spy1mPct! * 100).toStringAsFixed(1)}%',
                          style: const TextStyle(fontSize: 10.5)),
                      visualDensity: VisualDensity.compact,
                    ),
                  if (_draftMacro!.spy3mPct != null)
                    Chip(
                      label: Text(
                          'SPY 3M ${(_draftMacro!.spy3mPct! * 100).toStringAsFixed(1)}%',
                          style: const TextStyle(fontSize: 10.5)),
                      visualDensity: VisualDensity.compact,
                    ),
                  if (_draftMacro!.treasury10yPct != null)
                    Chip(
                      label: Text(
                          '10Y ${(_draftMacro!.treasury10yPct! * 100).toStringAsFixed(2)}%',
                          style: const TextStyle(fontSize: 10.5)),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            const Text(
              'News & Articles (curate before saving)',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _articleTitleCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Add headline/note',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 84,
                  child: TextField(
                    controller: _articleUrlCtrl,
                    decoration: const InputDecoration(
                      hintText: 'URL (opt)',
                      isDense: true,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Add article',
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  onPressed: () {
                    final t = _articleTitleCtrl.text.trim();
                    if (t.isEmpty) return;
                    final u = _articleUrlCtrl.text.trim();
                    final ex = _articleExcerptCtrl.text.trim();
                    setState(() {
                      _draftArticles.add(
                        HypothesisArticle(
                          title: t,
                          url: u.isEmpty ? null : u,
                          source: 'manual',
                          excerpt: ex.isEmpty ? null : ex,
                        ),
                      );
                      _articleTitleCtrl.clear();
                      _articleUrlCtrl.clear();
                      _articleExcerptCtrl.clear();
                    });
                  },
                ),
              ],
            ),
            const SizedBox(height: 4),
            TextField(
              controller: _articleExcerptCtrl,
              decoration: const InputDecoration(
                hintText: 'Key quote / excerpt (optional)',
                isDense: true,
              ),
            ),
            if (_draftArticles.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (int i = 0; i < _draftArticles.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _draftArticles[i].title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove irrelevant article',
                          icon: const Icon(Icons.close, size: 14),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () =>
                              setState(() => _draftArticles.removeAt(i)),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 6),
            _buildDraftLinkedRunsSection(),
            const SizedBox(height: 6),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 6),
              title: const Text(
                'Sizing & Exit Rules (Optional)',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
              ),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _positionSizeCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Size (%)',
                          isDense: true,
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _expectedExcessCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Exp. Excess (%)',
                          isDense: true,
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                            signed: true, decimal: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _stopRuleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Stop / Exit Rule',
                    hintText: 'e.g. Exit at -10% rel drawdown',
                    isDense: true,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _saveHypothesis,
              icon: const Icon(Icons.lock_outline, size: 16),
              label: const Text('Save Immutable Thesis'),
            ),
          ],
        );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 900) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: leftFields),
                  const SizedBox(width: 24),
                  Expanded(child: rightContext),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                leftFields,
                const SizedBox(height: 16),
                rightContext,
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildQueueTab() {
    final all = _store.hypotheses;
    final pendingCount = _store.pending().length;
    final dueCount = _store.dueForReview().length;
    final reviewedCount = _store.reviewed().length;

    final filtered = _statusFilter == null
        ? all
        : all.where((h) => _store.statusFor(h) == _statusFilter).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: Text('All (${all.length})'),
              selected: _statusFilter == null,
              onSelected: (_) => setState(() => _statusFilter = null),
            ),
            ChoiceChip(
              label: Text('Pending ($pendingCount)'),
              selected: _statusFilter == HypothesisStatus.pending,
              onSelected: (_) =>
                  setState(() => _statusFilter = HypothesisStatus.pending),
            ),
            ChoiceChip(
              label: Text('Due for Review ($dueCount)'),
              selected: _statusFilter == HypothesisStatus.dueForReview,
              onSelected: (_) =>
                  setState(() => _statusFilter = HypothesisStatus.dueForReview),
            ),
            ChoiceChip(
              label: Text('Reviewed ($reviewedCount)'),
              selected: _statusFilter == HypothesisStatus.reviewed,
              onSelected: (_) =>
                  setState(() => _statusFilter = HypothesisStatus.reviewed),
            ),
            if (dueCount > 0)
              OutlinedButton.icon(
                onPressed: _evaluatingDue ? null : _evaluateAllDue,
                icon: _evaluatingDue
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.storage_outlined, size: 15),
                label: Text(
                  _evaluatingDue ? 'Evaluating...' : 'Evaluate Due ($dueCount)',
                  style: const TextStyle(fontSize: 11.5),
                ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Icon(Icons.edit_note,
                      size: 36, color: AppColors.textSecondary),
                  const SizedBox(height: 8),
                  const Text(
                    'No hypotheses in this queue yet.',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Create a thesis in the "New Thesis" tab or import one via ⋮ → JSON I/O.',
                    style: TextStyle(
                        fontSize: 12, color: AppColors.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => setState(() => _activeTab = 1),
                    icon: const Icon(Icons.add_box_outlined, size: 16),
                    label: const Text('New Thesis'),
                  ),
                ],
              ),
            ),
          )
        else
          for (final h in filtered) _buildHypothesisCard(h),
      ],
    );
  }

  Widget _buildHypothesisCard(MarketHypothesis h) {
    final status = _store.statusFor(h);
    final review = _store.latestReviewFor(h.id);
    final statusColor = switch (status) {
      HypothesisStatus.pending => AppColors.textSecondary,
      HypothesisStatus.dueForReview => AppColors.warning,
      HypothesisStatus.reviewed =>
        (review?.hit ?? false) ? AppColors.positive : AppColors.negative,
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    h.eventSummary,
                    style: const TextStyle(
                        fontSize: 14.5, fontWeight: FontWeight.w700),
                  ),
                ),
                Chip(
                  label: Text(
                    status == HypothesisStatus.reviewed
                        ? (review!.hit ? 'Reviewed · Hit' : 'Reviewed · Miss')
                        : status.label,
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: statusColor),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(h.asOfDate,
                    style: const TextStyle(
                        fontSize: 11.5, color: AppColors.textSecondary)),
                Text(h.affectedTickers.join(', '),
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w600)),
                Text('vs ${h.benchmarkTicker}',
                    style: const TextStyle(
                        fontSize: 11.5, color: AppColors.textSecondary)),
                if (h.counterfactualTicker != null)
                  Text('CF ${h.counterfactualTicker}',
                      style: const TextStyle(
                          fontSize: 11.5, color: AppColors.textSecondary)),
                Text('${h.horizonDays}d',
                    style: const TextStyle(fontSize: 11.5)),
                Text('${h.category.label} · ${h.direction.label}',
                    style: const TextStyle(fontSize: 11.5)),
                Text('Decision: ${h.decision.label}',
                    style: const TextStyle(
                        fontSize: 11.5, color: AppColors.accent)),
                Text('Conf: ${h.confidence}/5',
                    style: const TextStyle(fontSize: 11.5)),
                if (h.dataSnapshotId != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      _shortRunId(h.dataSnapshotId!),
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
            if (h.reasoning.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(h.reasoning, style: const TextStyle(fontSize: 12.5)),
            ],
            if (h.invalidationNote.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Invalidation: ${h.invalidationNote}',
                style: const TextStyle(
                    fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
            if (h.linkedRunIds.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Runs:',
                    style: TextStyle(
                        fontSize: 11, color: AppColors.textSecondary),
                  ),
                  for (final rid in h.linkedRunIds)
                    ActionChip(
                      avatar: const Icon(Icons.push_pin_outlined, size: 13),
                      label: Text(
                        _shortRunId(rid),
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontFamily: 'monospace',
                        ),
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _jumpToRunInJournal(rid),
                    ),
                ],
              ),
            ],
            if (h.macroContext != null) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (h.macroContext!.vix != null)
                    Text('VIX ${h.macroContext!.vix!.toStringAsFixed(1)}',
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                  if (h.macroContext!.spy1mPct != null)
                    Text(
                        'SPY 1M ${(h.macroContext!.spy1mPct! * 100).toStringAsFixed(1)}%',
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                  if (h.macroContext!.spy3mPct != null)
                    Text(
                        'SPY 3M ${(h.macroContext!.spy3mPct! * 100).toStringAsFixed(1)}%',
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                  if (h.macroContext!.treasury10yPct != null)
                    Text(
                        '10Y ${(h.macroContext!.treasury10yPct! * 100).toStringAsFixed(2)}%',
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                ],
              ),
            ],
            if (h.dataPoints.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final d in h.dataPoints)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${d.label}: ${d.value}${d.unit ?? ''}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                ],
              ),
            ],
            if (h.articles.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final a in h.articles)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: (a.url != null && a.url!.trim().isNotEmpty)
                            ? () {
                                final uri = Uri.tryParse(a.url!.trim());
                                if (uri != null) {
                                  launchUrl(
                                    uri,
                                    mode: LaunchMode.externalApplication,
                                  );
                                }
                              }
                            : null,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                '• ${a.title}${a.source != null ? ' (${a.source})' : ''}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: (a.url != null &&
                                          a.url!.trim().isNotEmpty)
                                      ? AppColors.accent
                                      : AppColors.textSecondary,
                                  decoration: (a.url != null &&
                                          a.url!.trim().isNotEmpty)
                                      ? TextDecoration.underline
                                      : TextDecoration.none,
                                ),
                              ),
                            ),
                            if (a.url != null && a.url!.trim().isNotEmpty) ...[
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.open_in_new,
                                size: 11,
                                color: AppColors.accent,
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (a.excerpt != null && a.excerpt!.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(left: 10, top: 1),
                          child: Text(
                            a.excerpt!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: AppColors.textSecondary,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
            if (review == null && _autoPreviews.containsKey(h.id)) ...[
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Market DB Preview ready: Gross ${(_autoPreviews[h.id]!.grossReturnDecimal * 100).toStringAsFixed(2)}% · Net Excess ${(_autoPreviews[h.id]!.netExcessReturnDecimal * 100).toStringAsFixed(2)}% · Est. Friction ${_autoPreviews[h.id]!.frictionBps.toStringAsFixed(1)} bps'
                  '${_snapshotChecks[h.id]?.isMismatch == true ? ' · ⚠ Snapshot restated (${_snapshotChecks[h.id]!.shortId(_snapshotChecks[h.id]!.pinnedId)} ≠ ${_snapshotChecks[h.id]!.shortId(_snapshotChecks[h.id]!.currentId)})' : ''}',
                  style: TextStyle(
                    fontSize: 11,
                    color: _snapshotChecks[h.id]?.isMismatch == true
                        ? AppColors.warning
                        : AppColors.accent,
                  ),
                ),
              ),
            ],
            if (review != null) ...[
              const Divider(height: 18),
              Wrap(
                spacing: 14,
                runSpacing: 4,
                children: [
                  Text(
                    'Gross: ${(review.grossReturnDecimal * 100).toStringAsFixed(2)}%',
                    style: const TextStyle(fontSize: 12),
                  ),
                  Text(
                    'Net Excess: ${(review.netExcessReturnDecimal * 100).toStringAsFixed(2)}%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: review.netExcessReturnDecimal >= 0
                          ? AppColors.positive
                          : AppColors.negative,
                    ),
                  ),
                  if (review.counterfactualExcessReturnDecimal != null)
                    Text(
                      'vs CF${h.counterfactualTicker != null ? ' (${h.counterfactualTicker})' : ''}: ${(review.counterfactualExcessReturnDecimal! * 100) >= 0 ? '+' : ''}${(review.counterfactualExcessReturnDecimal! * 100).toStringAsFixed(2)}%',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: review.counterfactualExcessReturnDecimal! >= 0
                            ? AppColors.positive
                            : AppColors.negative,
                      ),
                    ),
                  Text(
                    'Max DD: ${(review.maxDrawdownDecimal * 100).toStringAsFixed(2)}%',
                    style: const TextStyle(fontSize: 12),
                  ),
                  Text(
                    'Friction: ${review.frictionBps.toStringAsFixed(1)} bps',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ),
              if (review.postMortemNote.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  'Post-mortem: ${review.postMortemNote}',
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ],
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                PopupMenuButton<String>(
                  tooltip: 'Export Investment Committee Memo',
                  onSelected: (action) => _exportIcMemo(h, action),
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'copy_md',
                      child: ListTile(
                        dense: true,
                        leading: Icon(Icons.content_copy_outlined, size: 16),
                        title: Text('Copy Markdown'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'save_md',
                      child: ListTile(
                        dense: true,
                        leading: Icon(Icons.description_outlined, size: 16),
                        title: Text('Save Markdown (.md)'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'save_pdf',
                      child: ListTile(
                        dense: true,
                        leading: Icon(Icons.picture_as_pdf_outlined, size: 16),
                        title: Text('Save PDF (.pdf)'),
                      ),
                    ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.article_outlined,
                            size: 15, color: AppColors.accent),
                        const SizedBox(width: 4),
                        Text(
                          'IC Memo',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                TextButton.icon(
                  onPressed: () => _openReviewDialog(h),
                  icon: const Icon(Icons.rate_review_outlined, size: 15),
                  label: Text(
                    review == null ? 'Add Review' : 'Append Review',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Delete hypothesis',
                  icon: const Icon(Icons.delete_outline,
                      size: 18, color: AppColors.textSecondary),
                  onPressed: () => _store.deleteHypothesis(h.id),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCalibrationTab() {
    final summary = computeCalibrationSummary(
      hypotheses: _store.hypotheses,
      reviews: _store.latestReviews,
    );

    if (summary.totalReviewed == 0) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Append at least one post-mortem review to see calibration metrics and hit rates.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            _kpiTile('Reviewed', '${summary.totalReviewed}'),
            _kpiTile(
              'Hit Rate',
              '${(summary.overallHitRate * 100).toStringAsFixed(1)}%',
            ),
            _kpiTile(
              'Overconf. Gap',
              '${summary.overconfidenceGap >= 0 ? '+' : ''}${(summary.overconfidenceGap * 100).toStringAsFixed(1)}%',
            ),
            _kpiTile(
              'Brier Score',
              summary.brierScore.toStringAsFixed(3),
            ),
            _kpiTile(
              'Avg Gross Excess',
              '${(summary.avgGrossExcessDecimal * 100).toStringAsFixed(2)}%',
            ),
            _kpiTile(
              'Avg Net Excess',
              '${(summary.avgNetExcessDecimal * 100).toStringAsFixed(2)}%',
            ),
            if (summary.counterfactualCount > 0) ...[
              _kpiTile(
                'Beat Counterfactual',
                '${((summary.counterfactualBeatRate ?? 0.0) * 100).toStringAsFixed(1)}%',
              ),
              _kpiTile(
                'Avg vs CF (${summary.counterfactualCount})',
                '${((summary.avgVsCounterfactualDecimal ?? 0.0) * 100) >= 0 ? '+' : ''}${((summary.avgVsCounterfactualDecimal ?? 0.0) * 100).toStringAsFixed(2)}%',
              ),
            ],
            const InfoBubbleIcon(
              title: 'Calibration Metrics',
              message:
                  'Brier Score = mean((p − outcome)²) where 0.0 is perfect and 0.25 equals coin-flipping at 50%. Overconfidence Gap = avg stated probability minus realized hit rate. Beat Counterfactual compares thesis returns against the saved alternative ticker (e.g., SGOV).',
            ),
          ],
        ),
        const SizedBox(height: 12),
        _bucketCard('By Macro Regime (VIX)', summary.byVixRegime),
        const SizedBox(height: 10),
        _bucketCard('By Confidence (1–5)', summary.byConfidence),
        const SizedBox(height: 10),
        _bucketCard('By Category', summary.byCategory),
        const SizedBox(height: 10),
        _bucketCard('By Horizon (Trading Days)', summary.byHorizonDays),
        const SizedBox(height: 10),
        _bucketCard('By Decision', summary.byDecision),
      ],
    );
  }

  Widget _kpiTile(String label, String value) {
    return SizedBox(
      width: 170,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: const TextStyle(
                      fontSize: 11.5, color: AppColors.textSecondary)),
              const SizedBox(height: 4),
              Text(value,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bucketCard(String title, List<CalibrationBucket> buckets) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Table(
              columnWidths: const {
                0: FlexColumnWidth(2),
                1: FlexColumnWidth(1),
                2: FlexColumnWidth(1.2),
                3: FlexColumnWidth(1.4),
                4: FlexColumnWidth(1.4),
              },
              children: [
                const TableRow(
                  children: [
                    Text('Bucket',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                    Text('Count',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                    Text('Hit Rate',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                    Text('Avg Gross',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                    Text('Avg Net',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                  ],
                ),
                for (final b in buckets)
                  TableRow(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(b.key, style: const TextStyle(fontSize: 12)),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child:
                            Text('${b.count}', style: const TextStyle(fontSize: 12)),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          '${(b.hitRate * 100).toStringAsFixed(0)}%',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          '${(b.avgGrossExcessDecimal * 100).toStringAsFixed(2)}%',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          '${(b.avgNetExcessDecimal * 100).toStringAsFixed(2)}%',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFrictionLabTab() {
    final notional = double.tryParse(_notionalCtrl.text) ?? 25000;
    final edgePct = double.tryParse(_edgePctCtrl.text) ?? 0.0;
    final gainPct = double.tryParse(_gainPctCtrl.text) ?? 0.0;
    final horizonYrs = double.tryParse(_horizonYearsCtrl.text) ?? 1.0;

    SwapEvaluationResult? result;
    String? errorMsg;
    try {
      result = evaluateSwapVsHold(
        SwapEvaluationInput(
          notionalUsd: notional,
          fromCost: TickerExecutionCost.fromTier(
            _fromTickerCtrl.text,
            _fromTier,
          ),
          toCost: TickerExecutionCost.fromTier(
            _toTickerCtrl.text,
            _toTier,
          ),
          expectedGrossEdgeDecimal: edgePct / 100.0,
          horizonYears: horizonYrs,
          accountType: _accountType,
          unrealizedGainFraction: gainPct / 100.0,
          isLongTermGain: _isLongTermGain,
          includeExitRoundTrip: _includeExitRoundTrip,
        ),
      );
    } catch (e) {
      errorMsg = '$e';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Swap vs. Hold Trading Friction Check (#225)',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: 140,
                  child: TextField(
                    controller: _notionalCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Notional (\$)', isDense: true),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SizedBox(
                  width: 128,
                  child: TextField(
                    controller: _fromTickerCtrl,
                    decoration: InputDecoration(
                      labelText: 'Sell Ticker',
                      isDense: true,
                      suffixIcon: IconButton(
                        tooltip: 'Pick sell ticker',
                        icon: const Icon(Icons.manage_search, size: 16),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: () =>
                            _openSingleTickerPicker(_fromTickerCtrl),
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SizedBox(
                  width: 195,
                  child: DropdownButtonFormField<LiquidityTier>(
                    initialValue: _fromTier,
                    isDense: true,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'Sell Tier', isDense: true),
                    items: [
                      for (final t in LiquidityTier.values)
                        if (t != LiquidityTier.custom)
                          DropdownMenuItem(
                            value: t,
                            child: Text(t.label, overflow: TextOverflow.ellipsis),
                          ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _fromTier = v);
                    },
                  ),
                ),
                SizedBox(
                  width: 128,
                  child: TextField(
                    controller: _toTickerCtrl,
                    decoration: InputDecoration(
                      labelText: 'Buy Ticker',
                      isDense: true,
                      suffixIcon: IconButton(
                        tooltip: 'Pick buy ticker',
                        icon: const Icon(Icons.manage_search, size: 16),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: () =>
                            _openSingleTickerPicker(_toTickerCtrl),
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SizedBox(
                  width: 195,
                  child: DropdownButtonFormField<LiquidityTier>(
                    initialValue: _toTier,
                    isDense: true,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'Buy Tier', isDense: true),
                    items: [
                      for (final t in LiquidityTier.values)
                        if (t != LiquidityTier.custom)
                          DropdownMenuItem(
                            value: t,
                            child: Text(t.label, overflow: TextOverflow.ellipsis),
                          ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _toTier = v);
                    },
                  ),
                ),
                SizedBox(
                  width: 130,
                  child: TextField(
                    controller: _edgePctCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Gross Edge (%)', isDense: true),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: TextField(
                    controller: _horizonYearsCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Horizon (yrs)', isDense: true),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: DropdownButtonFormField<AccountTaxType>(
                    initialValue: _accountType,
                    isDense: true,
                    decoration: const InputDecoration(
                        labelText: 'Account Type', isDense: true),
                    items: [
                      for (final a in AccountTaxType.values)
                        DropdownMenuItem(value: a, child: Text(a.label)),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _accountType = v);
                    },
                  ),
                ),
                if (_accountType == AccountTaxType.taxable) ...[
                  SizedBox(
                    width: 140,
                    child: TextField(
                      controller: _gainPctCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Unreal. Gain (%)', isDense: true),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  FilterChip(
                    label: Text(_isLongTermGain ? 'Long-Term' : 'Short-Term'),
                    selected: _isLongTermGain,
                    onSelected: (v) => setState(() => _isLongTermGain = v),
                  ),
                ],
                FilterChip(
                  label: const Text('Include Exit Round-Trip'),
                  selected: _includeExitRoundTrip,
                  onSelected: (v) => setState(() => _includeExitRoundTrip = v),
                ),
              ],
            ),
            const Divider(height: 24),
            if (errorMsg != null)
              Text(errorMsg,
                  style: const TextStyle(color: AppColors.negative))
            else if (result != null) ...[
              Row(
                children: [
                  Chip(
                    label: Text(
                      'Verdict: ${result.verdict.label}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: switch (result.verdict) {
                          SwapVerdict.swap => AppColors.positive,
                          SwapVerdict.marginal => AppColors.warning,
                          SwapVerdict.hold => AppColors.negative,
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(result.reason,
                        style: const TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  _kpiTile(
                    'Execution Cost',
                    '${result.totalExecutionCostBps.toStringAsFixed(1)} bps',
                  ),
                  _kpiTile(
                    'Tax Drag',
                    '${result.estimatedTaxDragBps.toStringAsFixed(1)} bps',
                  ),
                  _kpiTile(
                    'Total Friction',
                    '\$${result.totalFrictionUsd.toStringAsFixed(0)}',
                  ),
                  _kpiTile(
                    'Net Alpha',
                    '${result.netAlphaBps.toStringAsFixed(1)} bps',
                  ),
                  _kpiTile(
                    'Breakeven / yr',
                    '${result.annualizedBreakevenEdgeBps.toStringAsFixed(1)} bps',
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Investment Committee Memo export (#275)
  // ---------------------------------------------------------------------------

  String _buildIcMemoMarkdown(MarketHypothesis h) {
    final status = _store.statusFor(h);
    final latest = _store.latestReviewFor(h.id);
    final statusLabel = status == HypothesisStatus.reviewed
        ? ((latest?.hit ?? false) ? 'Reviewed · Hit' : 'Reviewed · Miss')
        : status.label;
    final runMap = {for (final e in _runJournal.entries) e.runId: e};
    final linkedEnvs = <ToolIoEnvelope>[];
    final linkedNotes = <String, String>{};
    for (final rid in h.linkedRunIds) {
      final entry = runMap[rid];
      if (entry == null) continue;
      linkedEnvs.add(entry.envelope);
      if (entry.note.isNotEmpty) linkedNotes[rid] = entry.note;
    }
    final estFriction = HypothesisContextService.estimateDefaultFrictionBps(
      h.affectedTickers,
      benchmarkTicker: h.benchmarkTicker,
    );
    return RunMemoExporter.toInvestmentCommitteeMarkdown(
      hypothesis: h,
      statusLabel: statusLabel,
      reviews: _store.reviewsFor(h.id),
      linkedRunEnvelopes: linkedEnvs,
      linkedRunNotes: linkedNotes,
      estimatedFrictionBps: estFriction,
    );
  }

  String _safeMemoFileBase(MarketHypothesis h) {
    final clean = h.id
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    return 'ic_memo_$clean';
  }

  Future<void> _exportIcMemo(MarketHypothesis h, String action) async {
    try {
      final md = _buildIcMemoMarkdown(h);
      final baseName = _safeMemoFileBase(h);
      if (action == 'copy_md') {
        await Clipboard.setData(ClipboardData(text: md));
        _showSnack('Copied IC Memo Markdown to clipboard.');
      } else if (action == 'save_md') {
        final msg = await ExportService.exportMarkdown(
          fileName: '$baseName.md',
          content: md,
        );
        _showSnack(msg, isError: msg.startsWith('Save failed'));
      } else if (action == 'save_pdf') {
        final bytes = await RunPdfExporter.fromMarkdown(
          md,
          title: 'IC Memo: ${h.eventSummary}',
          footerLabel: 'Hypothesis ${h.id} · ${h.asOfDate}',
        );
        final msg = await ExportService.exportBytes(
          fileName: '$baseName.pdf',
          bytes: bytes,
        );
        _showSnack(msg, isError: msg.startsWith('Save failed'));
      }
    } catch (e) {
      _showSnack('IC Memo export failed: $e', isError: true);
    }
  }

  // ---------------------------------------------------------------------------
  // Runs & Diff tab (#273)
  // ---------------------------------------------------------------------------

  static String _shortRunId(String runId) =>
      runId.length > 10 ? runId.substring(0, 10) : runId;

  static String _compactVal(Object? v) {
    if (v == null) return '—';
    if (v is num) {
      if (v is int) return '$v';
      final abs = v.abs();
      if (abs >= 1000) return v.toStringAsFixed(1);
      if (abs >= 1) return v.toStringAsFixed(3);
      return v.toStringAsFixed(4);
    }
    final raw = ToolIoEnvelope.canonicalJsonEncode(v);
    return raw.length > 64 ? '${raw.substring(0, 61)}...' : raw;
  }

  static String _formatDelta(double delta) {
    final sign = delta > 0 ? '+' : '';
    final abs = delta.abs();
    if (abs >= 1000) return '$sign${delta.toStringAsFixed(1)}';
    if (abs >= 1) return '$sign${delta.toStringAsFixed(3)}';
    return '$sign${delta.toStringAsFixed(4)}';
  }

  void _jumpToRunInJournal(String runId) {
    final found = _runJournal.entries.any((e) => e.runId == runId);
    if (!found) {
      _showSnack('Run ${_shortRunId(runId)} is no longer in local Run Journal.',
          isError: true);
      return;
    }
    setState(() {
      _activeTab = 4;
      _runToolFilter = null;
      _diffAfterRunId = runId;
    });
  }

  Widget _buildDraftLinkedRunsSection() {
    final availableRuns = _runJournal.entries;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Linked Model Runs',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
              ),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                minimumSize: const Size(0, 26),
              ),
              onPressed: availableRuns.isEmpty ? null : _pickLinkedRunDialog,
              icon: const Icon(Icons.add_link, size: 14),
              label: const Text('Attach Run', style: TextStyle(fontSize: 11)),
            ),
          ],
        ),
        if (_draftLinkedRunIds.isEmpty)
          Text(
            availableRuns.isEmpty
                ? 'Pin runs via any studio\'s JSON I/O → Export JSON → Pin Run.'
                : 'No runs attached yet.',
            style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
          )
        else
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final rid in _draftLinkedRunIds)
                InputChip(
                  avatar: const Icon(Icons.push_pin_outlined, size: 13),
                  label: Text(
                    _shortRunId(rid),
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontFamily: 'monospace',
                    ),
                  ),
                  visualDensity: VisualDensity.compact,
                  onDeleted: () =>
                      setState(() => _draftLinkedRunIds.remove(rid)),
                ),
            ],
          ),
      ],
    );
  }

  Future<void> _pickLinkedRunDialog() async {
    final entries = _runJournal.entries;
    final picked = await showDialog<RunJournalEntry>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Attach Pinned Run as Evidence'),
        content: SizedBox(
          width: 460,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 340),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: entries.length,
              itemBuilder: (_, i) {
                final e = entries[i];
                final already = _draftLinkedRunIds.contains(e.runId);
                return ListTile(
                  dense: true,
                  leading: Icon(
                    e.pinned ? Icons.push_pin : Icons.history,
                    size: 16,
                    color: e.pinned ? AppColors.accent : AppColors.textMuted,
                  ),
                  title: Text(
                    '${e.envelope.tool} · ${_shortRunId(e.runId)}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    e.note.isNotEmpty ? e.note : e.savedAt,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11),
                  ),
                  trailing: already
                      ? const Icon(Icons.check, size: 16)
                      : null,
                  onTap: () => Navigator.of(ctx).pop(e),
                );
              },
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (!_draftLinkedRunIds.contains(picked.runId)) {
        _draftLinkedRunIds.add(picked.runId);
      }
    });
  }

  Future<void> _editRunNoteDialog(RunJournalEntry entry) async {
    final ctrl = TextEditingController(text: entry.note);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit Note · ${_shortRunId(entry.runId)}'),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Thesis Note',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == null) return;
    await _runJournal.updateNote(entry.runId, saved);
  }

  Widget _buildRunsTab() {
    final allEntries = _runJournal.entries;
    final pinnedCount = allEntries.where((e) => e.pinned).length;
    final unpinnedCount = allEntries.length - pinnedCount;
    final tools = allEntries.map((e) => e.envelope.tool).toSet().toList()
      ..sort();
    final filtered = _runToolFilter == null
        ? allEntries
        : allEntries.where((e) => e.envelope.tool == _runToolFilter).toList();

    final beforeEntry = _diffBeforeRunId == null
        ? null
        : allEntries.where((e) => e.runId == _diffBeforeRunId).firstOrNull;
    final afterEntry = _diffAfterRunId == null
        ? null
        : allEntries.where((e) => e.runId == _diffAfterRunId).firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '$pinnedCount pinned · $unpinnedCount auto-logged',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
                if (tools.isNotEmpty)
                  DropdownButtonHideUnderline(
                    child: DropdownButton<String?>(
                      key: ValueKey('run_tool_filter_${_runToolFilter ?? 'all'}'),
                      value: tools.contains(_runToolFilter) ? _runToolFilter : null,
                      hint: const Text('All tools',
                          style: TextStyle(fontSize: 12)),
                      isDense: true,
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('All tools',
                              style: TextStyle(fontSize: 12)),
                        ),
                        for (final t in tools)
                          DropdownMenuItem<String?>(
                            value: t,
                            child: Text(t, style: const TextStyle(fontSize: 12)),
                          ),
                      ],
                      onChanged: (v) => setState(() => _runToolFilter = v),
                    ),
                  ),
                FilterChip(
                  label: const Text('Auto-log runs',
                      style: TextStyle(fontSize: 11.5)),
                  selected: _runJournal.autoLogEnabled,
                  onSelected: (v) => _runJournal.setAutoLogEnabled(v),
                  visualDensity: VisualDensity.compact,
                ),
                Chip(
                  avatar: Icon(
                    Icons.storage_outlined,
                    size: 14,
                    color: _runJournal.isNearQuota
                        ? AppColors.warning
                        : AppColors.textMuted,
                  ),
                  label: Text(
                    '${RunJournalService.formatBytes(_runJournal.estimatedBytes)} / ${RunJournalService.formatBytes(RunJournalService.softQuotaBytes)}',
                    style: const TextStyle(fontSize: 11),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: unpinnedCount == 0
                      ? null
                      : () async {
                          await _runJournal.clearUnpinned();
                          _showSnack('Cleared unpinned runs.');
                        },
                  icon: const Icon(Icons.cleaning_services_outlined, size: 14),
                  label: const Text('Clear Unpinned',
                      style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ),
        ),
        if (_runJournal.lastPersistError != null ||
            _runJournal.isNearQuota ||
            _runJournal.skippedCorruptCount > 0) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: (_runJournal.lastPersistError != null
                      ? AppColors.negative
                      : AppColors.warning)
                  .withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: (_runJournal.lastPersistError != null
                        ? AppColors.negative
                        : AppColors.warning)
                    .withValues(alpha: 0.4),
              ),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 16,
                  color: _runJournal.lastPersistError != null
                      ? AppColors.negative
                      : AppColors.warning,
                ),
                Text(
                  _runJournal.lastPersistError ??
                      (_runJournal.skippedCorruptCount > 0
                          ? 'Skipped ${_runJournal.skippedCorruptCount} unreadable journal entry(ies) during load.'
                          : 'Run journal storage is above 50% of the 4 MB local budget. Consider clearing unpinned runs.'),
                  style: const TextStyle(fontSize: 12),
                ),
                if (_runJournal.lastPersistError != null)
                  TextButton(
                    onPressed: _runJournal.clearLastPersistError,
                    child: const Text('Dismiss'),
                  ),
                if (_runJournal.lastPersistError == null &&
                    _runJournal.skippedCorruptCount > 0)
                  TextButton(
                    onPressed: _runJournal.dismissCorruptWarning,
                    child: const Text('Dismiss'),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (allEntries.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(Icons.push_pin_outlined,
                      size: 32, color: AppColors.textMuted),
                  SizedBox(height: 8),
                  Text(
                    'No runs saved yet',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Open any studio\'s ⋮ → JSON I/O → Export JSON tab and click Pin Run to snapshot inputs, outputs, warnings, and a thesis note for side-by-side diffing.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          )
        else ...[
          _buildRunDiffPanel(allEntries, beforeEntry, afterEntry),
          const SizedBox(height: 12),
          for (final entry in filtered) _buildRunCard(entry),
        ],
      ],
    );
  }

  Widget _buildRunDiffPanel(
    List<RunJournalEntry> entries,
    RunJournalEntry? before,
    RunJournalEntry? after,
  ) {
    Widget picker(
      String label,
      RunJournalEntry? selected,
      ValueChanged<String?> onChanged,
    ) {
      return Expanded(
        child: DropdownButtonFormField<String>(
          key: ValueKey('${label}_${selected?.runId ?? 'none'}'),
          initialValue: selected?.runId,
          isExpanded: true,
          isDense: true,
          decoration: InputDecoration(
            labelText: label,
            isDense: true,
            border: const OutlineInputBorder(),
          ),
          items: [
            for (final e in entries)
              DropdownMenuItem<String>(
                value: e.runId,
                child: Text(
                  '${e.envelope.tool} · ${_shortRunId(e.runId)}${e.note.isNotEmpty ? ' — ${e.note}' : ''}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
          ],
          onChanged: onChanged,
        ),
      );
    }

    Widget diffContent;
    final sanity = (before != null && after != null)
        ? CrossEngineSanity.compare([before.envelope, after.envelope])
        : null;
    final Widget? sanityCard = sanity == null
        ? null
        : Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: (sanity.passed ? AppColors.positive : AppColors.warning)
                  .withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: (sanity.passed ? AppColors.positive : AppColors.warning)
                    .withValues(alpha: 0.35),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(
                      sanity.passed
                          ? Icons.verified_outlined
                          : Icons.warning_amber_rounded,
                      size: 15,
                      color: sanity.passed
                          ? AppColors.positive
                          : AppColors.warning,
                    ),
                    Text(
                      sanity.comparisonsRun == 0
                          ? 'Cross-Engine Sanity: no overlapping metrics'
                          : sanity.passed
                              ? 'Cross-Engine Sanity: PASS (${sanity.comparisonsRun} checked)'
                              : 'Cross-Engine Sanity: ${sanity.discrepancies.length} mismatch(es) / ${sanity.comparisonsRun} checked',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: sanity.passed
                            ? AppColors.positive
                            : AppColors.warning,
                      ),
                    ),
                  ],
                ),
                for (final d in sanity.discrepancies)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '• ${d.metric}: ${d.toolA} ${d.valueA.toStringAsFixed(4)} vs ${d.toolB} ${d.valueB.toStringAsFixed(4)} (|Δ|=${d.absDiff.toStringAsFixed(4)} > ${d.tolerance})',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                for (final n in sanity.notes)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Note: $n',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          );

    if (before == null || after == null) {
      diffContent = const Text(
        'Select two runs (Baseline A and Candidate B) or click Set A / Set B on any run card below to inspect numeric deltas and warning diffs.',
        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
      );
    } else if (before.envelope.tool != after.envelope.tool) {
      diffContent = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border:
                  Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                const Icon(Icons.warning_amber_rounded,
                    size: 16, color: AppColors.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Cannot diff different tools: "${before.envelope.tool}" vs "${after.envelope.tool}". Pick two runs from the same tool for field-level deltas; overlapping metrics are cross-checked below.',
                    style:
                        const TextStyle(fontSize: 12, color: AppColors.warning),
                  ),
                ),
              ],
            ),
          ),
          ?sanityCard,
        ],
      );
    } else {
      final diff = RunDiff.compare(before.envelope, after.envelope);
      diffContent = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${diff.tool} · ${_shortRunId(before.runId)} → ${_shortRunId(after.runId)}',
                style: const TextStyle(
                  fontSize: 12,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w600,
                ),
              ),
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  diff.hasChanges
                      ? '${diff.inputChanges.length} input · ${diff.outputChanges.length} output · ${diff.warningsAdded.length + diff.warningsRemoved.length} warning'
                      : 'Identical runs',
                  style: TextStyle(
                    fontSize: 11,
                    color: diff.hasChanges
                        ? AppColors.accent
                        : AppColors.positive,
                  ),
                ),
              ),
            ],
          ),
          if (diff.warningsAdded.isNotEmpty ||
              diff.warningsRemoved.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final w in diff.warningsAdded)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('+warn: $w',
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.warning)),
                  ),
                for (final w in diff.warningsRemoved)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('-warn: $w',
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.positive)),
                  ),
              ],
            ),
          ],
          if (diff.inputChanges.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text('Input Changes',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            _buildDeltaTable(diff.inputChanges),
          ],
          if (diff.outputChanges.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text('Output Changes',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            _buildDeltaTable(diff.outputChanges),
          ],
          ?sanityCard,
        ],
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.compare_arrows,
                    size: 18, color: AppColors.accent),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Run Diff (Side-by-Side)',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
                if (before != null || after != null)
                  TextButton(
                    onPressed: () => setState(() {
                      _diffBeforeRunId = null;
                      _diffAfterRunId = null;
                    }),
                    child: const Text('Clear', style: TextStyle(fontSize: 11.5)),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                picker('Baseline (A)', before,
                    (id) => setState(() => _diffBeforeRunId = id)),
                const SizedBox(width: 10),
                picker('Candidate (B)', after,
                    (id) => setState(() => _diffAfterRunId = id)),
              ],
            ),
            const SizedBox(height: 12),
            diffContent,
          ],
        ),
      ),
    );
  }

  Widget _buildDeltaTable(List<FieldDelta> changes) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 32,
        dataRowMinHeight: 30,
        dataRowMaxHeight: 40,
        columnSpacing: 20,
        columns: const [
          DataColumn(label: Text('Field', style: TextStyle(fontSize: 11.5))),
          DataColumn(label: Text('Before', style: TextStyle(fontSize: 11.5))),
          DataColumn(label: Text('After', style: TextStyle(fontSize: 11.5))),
          DataColumn(
            label: Text('Delta', style: TextStyle(fontSize: 11.5)),
            numeric: true,
          ),
        ],
        rows: [
          for (final d in changes)
            DataRow(
              cells: [
                DataCell(Text(d.key,
                    style: const TextStyle(
                        fontSize: 11.5, fontFamily: 'monospace'))),
                DataCell(Text(_compactVal(d.before),
                    style: const TextStyle(fontSize: 11.5))),
                DataCell(Text(_compactVal(d.after),
                    style: const TextStyle(fontSize: 11.5))),
                DataCell(Text(
                  d.numericDelta != null ? _formatDelta(d.numericDelta!) : 'changed',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: d.numericDelta == null
                        ? AppColors.textMuted
                        : d.numericDelta! >= 0
                            ? AppColors.positive
                            : AppColors.negative,
                  ),
                )),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildRunCard(RunJournalEntry entry) {
    final isA = _diffBeforeRunId == entry.runId;
    final isB = _diffAfterRunId == entry.runId;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  entry.pinned ? Icons.push_pin : Icons.history,
                  size: 16,
                  color: entry.pinned ? AppColors.accent : AppColors.textMuted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${entry.envelope.tool} · ${_shortRunId(entry.runId)}',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (entry.envelope.seed != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(
                      'seed ${entry.envelope.seed}',
                      style: const TextStyle(
                          fontSize: 11, color: AppColors.textSecondary),
                    ),
                  ),
                if (entry.envelope.dataSnapshotId != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(
                      entry.envelope.dataSnapshotId!,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                Text(
                  entry.savedAt.length >= 10
                      ? entry.savedAt.substring(0, 10)
                      : entry.savedAt,
                  style: const TextStyle(
                      fontSize: 11, color: AppColors.textMuted),
                ),
              ],
            ),
            if (entry.note.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(entry.note, style: const TextStyle(fontSize: 12)),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                ChoiceChip(
                  label: const Text('Set A', style: TextStyle(fontSize: 11)),
                  selected: isA,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() => _diffBeforeRunId = entry.runId),
                ),
                ChoiceChip(
                  label: const Text('Set B', style: TextStyle(fontSize: 11)),
                  selected: isB,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() => _diffAfterRunId = entry.runId),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  ),
                  onPressed: () {
                    setState(() {
                      if (!_draftLinkedRunIds.contains(entry.runId)) {
                        _draftLinkedRunIds.add(entry.runId);
                      }
                      _activeTab = 1;
                    });
                    _showSnack('Run ${_shortRunId(entry.runId)} attached to New Thesis.');
                  },
                  icon: const Icon(Icons.add_link, size: 13),
                  label: const Text('Use as Evidence',
                      style: TextStyle(fontSize: 11)),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  ),
                  onPressed: () => _editRunNoteDialog(entry),
                  icon: const Icon(Icons.edit_note, size: 14),
                  label: const Text('Note', style: TextStyle(fontSize: 11)),
                ),
                if (!entry.pinned)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                    ),
                    onPressed: () =>
                        _runJournal.pinRun(entry.envelope, note: entry.note),
                    icon: const Icon(Icons.push_pin_outlined, size: 13),
                    label: const Text('Pin', style: TextStyle(fontSize: 11)),
                  ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  ),
                  onPressed: () async {
                    final token = entry.envelope.encodeCompactToken();
                    await Clipboard.setData(ClipboardData(text: token));
                    _showSnack('Copied compact token for ${_shortRunId(entry.runId)}.');
                  },
                  icon: const Icon(Icons.link, size: 13),
                  label: const Text('Token', style: TextStyle(fontSize: 11)),
                ),
                IconButton(
                  tooltip: 'Delete run',
                  visualDensity: VisualDensity.compact,
                  onPressed: () async {
                    await _runJournal.remove(entry.runId);
                    if (!mounted) return;
                    setState(() {
                      if (_diffBeforeRunId == entry.runId) {
                        _diffBeforeRunId = null;
                      }
                      if (_diffAfterRunId == entry.runId) {
                        _diffAfterRunId = null;
                      }
                    });
                  },
                  icon: const Icon(Icons.delete_outline, size: 16),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

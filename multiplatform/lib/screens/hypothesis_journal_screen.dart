import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../engine/hypothesis_evaluation_engine.dart';
import '../engine/trading_friction_engine.dart';
import '../models/market_hypothesis.dart';
import '../models/tool_io_envelope.dart';
import '../services/hypothesis_context_service.dart';
import '../services/hypothesis_store.dart';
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

  int _activeTab = 0; // 0 = Queue, 1 = Calibration, 2 = Friction Lab
  HypothesisStatus? _statusFilter; // null = All

  // New Hypothesis sidebar form state
  final _asOfCtrl = TextEditingController(text: _todayIso());
  final _tickersCtrl = TextEditingController(text: 'SMH');
  final _benchmarkCtrl = TextEditingController(text: 'SPY');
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
  HypothesisMacroContext? _draftMacro;
  bool _pullingContext = false;
  bool _evaluatingDue = false;
  final Map<String, HypothesisReview> _autoPreviews = {};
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
    _store.ensureLoaded();
  }

  @override
  void dispose() {
    _store.removeListener(_onStoreChanged);
    _asOfCtrl.dispose();
    _tickersCtrl.dispose();
    _benchmarkCtrl.dispose();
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
        '${h.horizonDays}',
        '${h.confidence}',
        h.decision.name,
        h.eventSummary,
        _store.statusFor(h).name,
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
        'horizonDays',
        'confidence',
        'decision',
        'eventSummary',
        'status',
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
      };
      final seriesMap = <String, List<DailyPricePoint>>{};
      for (final sym in uniqueSymbols) {
        seriesMap[sym] = await market_db.loadMarketDbDailySeries(sym);
      }

      int evaluatedCount = 0;
      final nextPreviews = <String, HypothesisReview>{..._autoPreviews};
      for (final h in dueList) {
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
      });
      _showSnack(
        'Evaluated $evaluatedCount of ${dueList.length} due thesis(es) from Market DB.',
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
      final hyp = MarketHypothesis(
        id: 'hyp_${DateTime.now().microsecondsSinceEpoch}',
        asOfDate: _asOfCtrl.text.trim(),
        category: _category,
        eventSummary: summary,
        reasoning: _reasoningCtrl.text.trim(),
        invalidationNote: _invalidationCtrl.text.trim(),
        dataPoints: List.of(_draftDataPoints),
        articles: List.of(_draftArticles),
        affectedTickers: tickers,
        direction: _direction,
        benchmarkTicker: _benchmarkCtrl.text.trim().isEmpty
            ? 'SPY'
            : _benchmarkCtrl.text.trim().toUpperCase(),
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
        };
        for (final sym in symbols) {
          seriesMap[sym] = await market_db.loadMarketDbDailySeries(sym);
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
        ddCtrl.text = (evaluated.maxDrawdownDecimal * 100).toStringAsFixed(2);
        entryDate = evaluated.entryDate;
        exitDate = evaluated.exitDate;
        tradingDaysElapsed = evaluated.tradingDaysElapsed;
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
      ddCtrl.dispose();
      frictionCtrl.dispose();
      noteCtrl.dispose();
      return;
    }

    final gross = (double.tryParse(grossCtrl.text) ?? 0.0) / 100.0;
    final bench = (double.tryParse(benchCtrl.text) ?? 0.0) / 100.0;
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
        frictionBps: frictionBps,
        netExcessReturnDecimal: netExcess,
        maxDrawdownDecimal: dd > 0 ? -dd : dd,
        hit: hit,
        invalidationTriggered: invalidationTriggered,
        postMortemNote: noteCtrl.text.trim(),
      ),
    );

    grossCtrl.dispose();
    benchCtrl.dispose();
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
          ],
          selected: {_activeTab},
          onSelectionChanged: (s) => setState(() => _activeTab = s.first),
        ),
        if (_activeTab == 0) _buildQueueTab(),
        if (_activeTab == 1) _buildNewThesisTab(),
        if (_activeTab == 2) _buildCalibrationTab(),
        if (_activeTab == 3) _buildFrictionLabTab(),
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
                Text('${h.horizonDays}d',
                    style: const TextStyle(fontSize: 11.5)),
                Text('${h.category.label} · ${h.direction.label}',
                    style: const TextStyle(fontSize: 11.5)),
                Text('Decision: ${h.decision.label}',
                    style: const TextStyle(
                        fontSize: 11.5, color: AppColors.accent)),
                Text('Conf: ${h.confidence}/5',
                    style: const TextStyle(fontSize: 11.5)),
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
                  'Market DB Preview ready: Gross ${(_autoPreviews[h.id]!.grossReturnDecimal * 100).toStringAsFixed(2)}% · Net Excess ${(_autoPreviews[h.id]!.netExcessReturnDecimal * 100).toStringAsFixed(2)}% · Est. Friction ${_autoPreviews[h.id]!.frictionBps.toStringAsFixed(1)} bps',
                  style: const TextStyle(fontSize: 11, color: AppColors.accent),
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
}

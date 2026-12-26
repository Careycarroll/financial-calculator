import 'package:material_ui/material_ui.dart';

import '../models/market_hypothesis.dart';
import '../services/hypothesis_context_service.dart';
import '../services/hypothesis_store.dart';
import '../services/market_snapshot_service.dart';
import '../theme/app_theme.dart';
import 'ticker_picker_dialog.dart';

/// Opens a compact modal to lock in an immutable [MarketHypothesis] from any
/// studio screen without leaving your current workflow.
Future<bool> showQuickLogHypothesisDialog(
  BuildContext context, {
  List<String> initialTickers = const [],
  String initialBenchmark = 'SPY',
  String? initialCounterfactual,
  String? initialAsOfDate,
  String initialSummary = '',
  String initialReasoning = '',
  HypothesisCategory initialCategory = HypothesisCategory.positionThesis,
  HypothesisDirection initialDirection = HypothesisDirection.relativeOutperform,
  HypothesisDecision initialDecision = HypothesisDecision.watch,
  int initialHorizonDays = 63,
  List<HypothesisDataPoint> initialDataPoints = const [],
  List<String> initialLinkedRunIds = const [],
  String? initialDataSnapshotId,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => _QuickLogHypothesisDialog(
      initialTickers: initialTickers,
      initialBenchmark: initialBenchmark,
      initialCounterfactual: initialCounterfactual,
      initialAsOfDate: initialAsOfDate,
      initialSummary: initialSummary,
      initialReasoning: initialReasoning,
      initialCategory: initialCategory,
      initialDirection: initialDirection,
      initialDecision: initialDecision,
      initialHorizonDays: initialHorizonDays,
      initialDataPoints: initialDataPoints,
      initialLinkedRunIds: initialLinkedRunIds,
      initialDataSnapshotId: initialDataSnapshotId,
    ),
  );
  return result == true;
}

class _QuickLogHypothesisDialog extends StatefulWidget {
  final List<String> initialTickers;
  final String initialBenchmark;
  final String? initialCounterfactual;
  final String? initialAsOfDate;
  final String initialSummary;
  final String initialReasoning;
  final HypothesisCategory initialCategory;
  final HypothesisDirection initialDirection;
  final HypothesisDecision initialDecision;
  final int initialHorizonDays;
  final List<HypothesisDataPoint> initialDataPoints;
  final List<String> initialLinkedRunIds;
  final String? initialDataSnapshotId;

  const _QuickLogHypothesisDialog({
    required this.initialTickers,
    required this.initialBenchmark,
    this.initialCounterfactual,
    this.initialAsOfDate,
    required this.initialSummary,
    required this.initialReasoning,
    required this.initialCategory,
    required this.initialDirection,
    required this.initialDecision,
    required this.initialHorizonDays,
    required this.initialDataPoints,
    required this.initialLinkedRunIds,
    this.initialDataSnapshotId,
  });

  @override
  State<_QuickLogHypothesisDialog> createState() =>
      _QuickLogHypothesisDialogState();
}

class _QuickLogHypothesisDialogState extends State<_QuickLogHypothesisDialog> {
  late final TextEditingController _asOfCtrl;
  late final TextEditingController _tickersCtrl;
  late final TextEditingController _benchCtrl;
  late final TextEditingController _counterfactualCtrl;
  late final TextEditingController _summaryCtrl;
  late final TextEditingController _reasoningCtrl;
  final TextEditingController _invalidationCtrl = TextEditingController();
  final TextEditingController _articleTitleCtrl = TextEditingController();
  final List<HypothesisArticle> _draftArticles = [];
  HypothesisMacroContext? _draftMacro;
  bool _pullingContext = false;
  String? _contextNote;

  late HypothesisCategory _category;
  late HypothesisDirection _direction;
  late HypothesisDecision _decision;
  late int _horizonDays;
  int _confidence = 3;
  String? _error;

  static String _todayIso() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    _asOfCtrl = TextEditingController(
      text: (widget.initialAsOfDate != null &&
              widget.initialAsOfDate!.length >= 10)
          ? widget.initialAsOfDate!.substring(0, 10)
          : _todayIso(),
    );
    _tickersCtrl = TextEditingController(
      text: widget.initialTickers
          .map((t) => t.trim().toUpperCase())
          .where((t) => t.isNotEmpty)
          .toSet()
          .join(', '),
    );
    _benchCtrl = TextEditingController(
      text: widget.initialBenchmark.trim().isEmpty
          ? 'SPY'
          : widget.initialBenchmark.trim().toUpperCase(),
    );
    _counterfactualCtrl = TextEditingController(
      text: widget.initialCounterfactual?.trim().toUpperCase() ?? '',
    );
    _summaryCtrl = TextEditingController(text: widget.initialSummary);
    _reasoningCtrl = TextEditingController(text: widget.initialReasoning);
    _category = widget.initialCategory;
    _direction = widget.initialDirection;
    _decision = widget.initialDecision;
    _horizonDays = MarketHypothesis.standardHorizons
            .contains(widget.initialHorizonDays)
        ? widget.initialHorizonDays
        : 63;
  }

  @override
  void dispose() {
    _asOfCtrl.dispose();
    _tickersCtrl.dispose();
    _benchCtrl.dispose();
    _counterfactualCtrl.dispose();
    _summaryCtrl.dispose();
    _reasoningCtrl.dispose();
    _invalidationCtrl.dispose();
    _articleTitleCtrl.dispose();
    super.dispose();
  }

  Future<void> _pullContext({bool forceLiveNews = false}) async {
    if (_pullingContext) return;
    setState(() {
      _pullingContext = true;
      _contextNote = null;
    });
    final bundle = await HypothesisContextService.fetchContext(
      tickers: _parseTickers(_tickersCtrl.text),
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
      _contextNote = bundle.statusMessage;
    });
  }

  List<String> _parseTickers(String raw) => raw
      .split(',')
      .map((t) => t.trim().toUpperCase())
      .where((t) => t.isNotEmpty)
      .toList();

  void _pickTickers() {
    showTickerPickerDialog(
      context,
      activeTickers: _parseTickers(_tickersCtrl.text),
      onLoadTickers: (raw) {
        final merged = <String>{
          ..._parseTickers(_tickersCtrl.text),
          ...raw
              .split(RegExp(r'[,\s]+'))
              .map((t) => t.trim().toUpperCase())
              .where((t) => t.isNotEmpty),
        };
        setState(() => _tickersCtrl.text = merged.join(', '));
        _pullContext();
      },
      onLoadPortfolio: (portfolio) {
        setState(() {
          _tickersCtrl.text = portfolio.holdings
              .map((h) => h.ticker.trim().toUpperCase())
              .where((t) => t.isNotEmpty)
              .toSet()
              .join(', ');
          if (portfolio.benchmarkTicker.trim().isNotEmpty) {
            _benchCtrl.text = portfolio.benchmarkTicker.trim().toUpperCase();
          }
        });
        _pullContext();
      },
    );
  }

  Future<void> _save() async {
    final summary = _summaryCtrl.text.trim();
    if (summary.isEmpty) {
      setState(() => _error = 'Enter a short event/thesis summary.');
      return;
    }
    try {
      final tickers = _parseTickers(_tickersCtrl.text);
      final bench = _benchCtrl.text.trim().isEmpty
          ? 'SPY'
          : _benchCtrl.text.trim().toUpperCase();
      final cf = _counterfactualCtrl.text.trim().isEmpty
          ? null
          : _counterfactualCtrl.text.trim().toUpperCase();
      final asOf = _asOfCtrl.text.trim();
      final snapshotId = widget.initialDataSnapshotId ??
          await MarketSnapshotService.tryPinDailySnapshotFromDb(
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
        dataPoints: List.of(widget.initialDataPoints),
        articles: List.of(_draftArticles),
        affectedTickers: tickers,
        direction: _direction,
        benchmarkTicker: bench,
        counterfactualTicker: cf,
        horizonDays: _horizonDays,
        confidence: _confidence,
        decision: _decision,
        linkedRunIds: List.of(widget.initialLinkedRunIds),
        dataSnapshotId: snapshotId,
        macroContext: _draftMacro,
        createdAt: DateTime.now().toIso8601String(),
      );
      await HypothesisStore.instance.addHypothesis(hyp);
      if (!mounted) return;
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            duration: Duration(seconds: 2),
            content: Text('Thesis saved to Hypothesis Journal.'),
          ),
        );
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.menu_book_outlined, size: 19),
          SizedBox(width: 8),
          Text('Log Thesis to Journal'),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _asOfCtrl,
                      decoration: const InputDecoration(
                        labelText: 'As-Of Date (YYYY-MM-DD)',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 90,
                    child: TextField(
                      controller: _benchCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Bench',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 96,
                    child: TextField(
                      controller: _counterfactualCtrl,
                      decoration: const InputDecoration(
                        labelText: 'CF (opt)',
                        hintText: 'SGOV',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _tickersCtrl,
                decoration: InputDecoration(
                  labelText: 'Tickers',
                  isDense: true,
                  suffixIcon: IconButton(
                    tooltip: 'Browse tickers & saved portfolios',
                    icon: const Icon(Icons.manage_search, size: 18),
                    onPressed: _pickTickers,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<HypothesisCategory>(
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
                            child:
                                Text(c.label, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _category = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<HypothesisDirection>(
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
                            child:
                                Text(d.label, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _direction = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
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
                            child:
                                Text(d.label, overflow: TextOverflow.ellipsis),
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
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      value: _confidence.toDouble(),
                      min: 1,
                      max: 5,
                      divisions: 4,
                      onChanged: (v) => setState(() => _confidence = v.round()),
                    ),
                  ),
                ],
              ),
              TextField(
                controller: _summaryCtrl,
                decoration: const InputDecoration(
                  labelText: 'Event / Thesis Summary',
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
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _pullingContext
                    ? null
                    : () => _pullContext(forceLiveNews: true),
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
                      : 'Auto-Pull Macro, News & SEC',
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
              if (_contextNote != null) ...[
                const SizedBox(height: 4),
                Text(
                  _contextNote!,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
              if (_draftMacro != null) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (_draftMacro!.vix != null)
                      Chip(
                        label: Text(
                          'VIX ${_draftMacro!.vix!.toStringAsFixed(1)}',
                          style: const TextStyle(fontSize: 10.5),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    if (_draftMacro!.spy1mPct != null)
                      Chip(
                        label: Text(
                          'SPY 1M ${(_draftMacro!.spy1mPct! * 100).toStringAsFixed(1)}%',
                          style: const TextStyle(fontSize: 10.5),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    if (_draftMacro!.treasury10yPct != null)
                      Chip(
                        label: Text(
                          '10Y ${(_draftMacro!.treasury10yPct! * 100).toStringAsFixed(2)}%',
                          style: const TextStyle(fontSize: 10.5),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _articleTitleCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Add headline / filing note',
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
                      setState(() {
                        _draftArticles.add(
                          HypothesisArticle(title: t, source: 'manual'),
                        );
                        _articleTitleCtrl.clear();
                      });
                    },
                  ),
                ],
              ),
              if (_draftArticles.isNotEmpty) ...[
                const SizedBox(height: 4),
                for (int i = 0; i < _draftArticles.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _draftArticles[i].title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove article',
                          icon: const Icon(Icons.close, size: 14),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () =>
                              setState(() => _draftArticles.removeAt(i)),
                        ),
                      ],
                    ),
                  ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.negative,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _save,
          icon: const Icon(Icons.lock_outline, size: 15),
          label: const Text('Save Thesis'),
        ),
      ],
    );
  }
}

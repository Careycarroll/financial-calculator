import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/sec_analyzer_service.dart';
import '../../data/sec_filing_diff_service.dart';
import '../../data/sec_statements_service.dart';
import '../../../../theme/app_theme.dart';
import '../../../../widgets/ai_chat_dialog.dart';

class TenKAnalyzerScreen extends StatefulWidget {
  final String ticker;
  final String cik10;
  final bool embedded;

  const TenKAnalyzerScreen({
    super.key,
    required this.ticker,
    required this.cik10,
    this.embedded = false,
  });

  @override
  State<TenKAnalyzerScreen> createState() => _TenKAnalyzerScreenState();
}

class _TenKAnalyzerScreenState extends State<TenKAnalyzerScreen> {
  TenKHealthReport? _report;
  FinancialStatements? _statements;
  String? _error;
  bool _loading = true;

  int _activeTab = 0; // 0 = Health Score, 1 = Compare Filing (Diff)
  final TextEditingController _priorCtrl = TextEditingController();
  final TextEditingController _currentCtrl = TextEditingController();
  FilingDiffReport? _diffReport;
  List<FilingMetadataEntry> _recentFilings = const [];
  String? _filingsError;
  bool _loadingFilings = false;

  @override
  void initState() {
    super.initState();
    final sample = SecFilingDiffService.sampleFilingPair(widget.ticker);
    _priorCtrl.text = sample.prior.trim();
    _currentCtrl.text = sample.current.trim();
    _load();
  }

  @override
  void dispose() {
    _priorCtrl.dispose();
    _currentCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await SecAnalyzerService.analyzeCik(widget.cik10);
      FinancialStatements? stmts;
      try {
        stmts = await SecStatementsService.fetch(widget.cik10);
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _report = r;
        _statements = stmts;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _runFilingDiff() {
    final report = SecFilingDiffService.diffFilingTexts(
      ticker: widget.ticker,
      priorLabel: 'Prior 10-K',
      currentLabel: 'Current 10-K',
      priorHtmlOrText: _priorCtrl.text,
      currentHtmlOrText: _currentCtrl.text,
      statements: _statements,
    );
    setState(() => _diffReport = report);
  }

  Future<void> _fetchRecentFilings() async {
    setState(() {
      _loadingFilings = true;
      _filingsError = null;
    });
    try {
      final list = await SecFilingDiffService.fetchRecentFilings(widget.cik10);
      if (!mounted) return;
      setState(() {
        _recentFilings = list;
        _loadingFilings = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _filingsError = 'Could not load EDGAR list ($e). Paste excerpts below.';
        _loadingFilings = false;
      });
    }
  }

  String _fmtUsd(double? v) {
    if (v == null) return '—';
    final sign = v < 0 ? '-' : '';
    final a = v.abs();
    if (a >= 1e12) return '$sign\$${(a / 1e12).toStringAsFixed(2)}T';
    if (a >= 1e9) return '$sign\$${(a / 1e9).toStringAsFixed(2)}B';
    if (a >= 1e6) return '$sign\$${(a / 1e6).toStringAsFixed(1)}M';
    return '$sign\$${a.toStringAsFixed(0)}';
  }

  String _fmtPct(double? v, {bool signed = false}) {
    if (v == null) return '—';
    return '${signed && v > 0 ? "+" : ""}${v.toStringAsFixed(1)}%';
  }

  /// Color-codes a metric relative to its benchmark.
  /// Higher distance from [benchmark] increases color intensity (alpha).
  ({Color text, Color bg, Color border}) _benchColors(
    double? value, {
    required double benchmark,
    required double scale,
    bool higherIsBetter = true,
  }) {
    if (value == null) {
      return (
        text: AppColors.textPrimary,
        bg: AppColors.surfaceElevated,
        border: const Color(0xFF21262D),
      );
    }
    final rawDiff = (value - benchmark) / scale;
    final signed = higherIsBetter ? rawDiff : -rawDiff;
    final t = signed.clamp(-1.0, 1.0);
    if (t.abs() < 0.08) {
      return (
        text: AppColors.textPrimary,
        bg: AppColors.surfaceElevated,
        border: const Color(0xFF30363D),
      );
    }
    final base = t > 0 ? const Color(0xFF3FB950) : const Color(0xFFF85149);
    final intensity = t.abs();
    return (
      text: Color.lerp(AppColors.textPrimary, base, 0.45 + 0.55 * intensity)!,
      bg: base.withValues(alpha: 0.06 + 0.22 * intensity),
      border: base.withValues(alpha: 0.22 + 0.48 * intensity),
    );
  }

  Widget _metricTile(
    String label,
    String value, {
    ({Color text, Color bg, Color border})? colors,
    String? hint,
    String? formula,
    String? explain,
  }) {
    final c = colors ??
        (
          text: AppColors.textPrimary,
          bg: AppColors.surfaceElevated,
          border: const Color(0xFF21262D),
        );
    final tile = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: c.bg,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 10.5, color: AppColors.textSecondary)),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.text),
          ),
          if (hint != null)
            Text(hint, style: TextStyle(fontSize: 9.5, color: AppColors.textMuted)),
        ],
      ),
    );
    if (formula == null && explain == null) return tile;
    final wrapped = InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              Expanded(child: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
              Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.text)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hint != null) ...[
                Text('Benchmark: $hint', style: const TextStyle(fontSize: 12, color: Color(0xFF58A6FF), fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
              ],
              if (formula != null) ...[
                Text('Calculation', style: TextStyle(fontSize: 11, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(formula, style: const TextStyle(fontSize: 12.5, fontFamily: 'monospace')),
                const SizedBox(height: 10),
              ],
              if (explain != null) ...[
                Text('What it means', style: TextStyle(fontSize: 11, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(explain, style: TextStyle(fontSize: 12.5, color: AppColors.ink(0.72))),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close')),
          ],
        ),
      ),
      child: tile,
    );
    return explain != null ? Tooltip(message: explain, child: wrapped) : wrapped;
  }

  @override
  void didUpdateWidget(covariant TenKAnalyzerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cik10 != widget.cik10) {
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tabBar = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: SegmentedButton<int>(
        segments: const [
          ButtonSegment(
            value: 0,
            icon: Icon(Icons.health_and_safety_outlined, size: 16),
            label: Text('Health Score'),
          ),
          ButtonSegment(
            value: 1,
            icon: Icon(Icons.compare_arrows, size: 16),
            label: Text('Compare Filing (Diff)'),
          ),
        ],
        selected: {_activeTab},
        onSelectionChanged: (s) => setState(() => _activeTab = s.first),
      ),
    );

    final Widget activeBody = _activeTab == 1
        ? _buildDiffTab(context)
        : (_loading
            ? const Center(child: LinearProgressIndicator())
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    ),
                  )
                : () {
                final r = _report!;
                return Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.98),
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        _buildHeader(r),
                        const SizedBox(height: 14),
                        const Text('Profitability & Efficiency', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF58A6FF))),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _metricTile(
                              'Gross Margin',
                              _fmtPct(r.grossMarginPct),
                              hint: 'vs 40%',
                              formula: 'Gross Profit / Revenue\n${_fmtUsd(r.grossProfit)} / ${_fmtUsd(r.revenue)} = ${_fmtPct(r.grossMarginPct)}',
                              explain: 'Share of revenue left after direct production costs. Higher means stronger pricing power or moat.',
                              colors: _benchColors(r.grossMarginPct, benchmark: 40, scale: 30),
                            ),
                            _metricTile(
                              'Op Margin',
                              _fmtPct(r.opMarginPct),
                              hint: 'vs 15%',
                              formula: 'Operating Income / Revenue\n${_fmtUsd(r.operatingIncome)} / ${_fmtUsd(r.revenue)} = ${_fmtPct(r.opMarginPct)}',
                              explain: 'Profit from core operations before interest and taxes. Shows real business efficiency.',
                              colors: _benchColors(r.opMarginPct, benchmark: 15, scale: 20),
                            ),
                            _metricTile(
                              'Net Margin',
                              _fmtPct(r.netMarginPct),
                              hint: 'vs 10%',
                              formula: 'Net Income / Revenue\n${_fmtUsd(r.netIncome)} / ${_fmtUsd(r.revenue)} = ${_fmtPct(r.netMarginPct)}',
                              explain: 'Bottom-line profit kept per dollar of sales after all expenses, interest, and taxes.',
                              colors: _benchColors(r.netMarginPct, benchmark: 10, scale: 20),
                            ),
                            _metricTile(
                              'FCF Margin',
                              _fmtPct(r.fcfMarginPct),
                              hint: 'vs 10%',
                              formula: '(Op Cash Flow - CapEx) / Revenue\n(${_fmtUsd(r.operatingCashFlow)} - ${_fmtUsd(r.capEx)}) / ${_fmtUsd(r.revenue)} = ${_fmtPct(r.fcfMarginPct)}',
                              explain: 'Actual cash generated per dollar of revenue after capital spending. Hard to fake with accounting.',
                              colors: _benchColors(r.fcfMarginPct, benchmark: 10, scale: 20),
                            ),
                            _metricTile(
                              'ROE',
                              _fmtPct(r.roePct),
                              hint: 'vs 15%',
                              formula: 'Net Income / Stockholders\' Equity\n${_fmtUsd(r.netIncome)} / ${_fmtUsd(r.equity)} = ${_fmtPct(r.roePct)}',
                              explain: 'Return generated on shareholders\' equity. Very high ROE can reflect a strong moat or heavy buybacks/leverage.',
                              colors: _benchColors(r.roePct, benchmark: 15, scale: 25),
                            ),
                            _metricTile(
                              'ROA',
                              _fmtPct(r.roaPct),
                              hint: 'vs 5%',
                              formula: 'Net Income / Total Assets\n${_fmtUsd(r.netIncome)} / ${_fmtUsd(r.totalAssets)} = ${_fmtPct(r.roaPct)}',
                              explain: 'How efficiently management turns total assets into profit (less distorted by debt than ROE).',
                              colors: _benchColors(r.roaPct, benchmark: 5, scale: 10),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        const Text('Growth & Shareholder Return', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF58A6FF))),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _metricTile(
                              'Rev Growth',
                              _fmtPct(r.revGrowthPct, signed: true),
                              hint: 'vs 5%',
                              formula: '(Current Rev / Prior Rev - 1) × 100\n(${_fmtUsd(r.revenue)} / ${_fmtUsd(r.revenuePrev)} - 1) × 100 = ${_fmtPct(r.revGrowthPct, signed: true)}',
                              explain: 'Year-over-year top-line sales growth from the latest 10-K.',
                              colors: _benchColors(r.revGrowthPct, benchmark: 5, scale: 15),
                            ),
                            _metricTile(
                              'Dilution YoY',
                              _fmtPct(r.dilutionPct, signed: true),
                              hint: 'vs 0% (lower better)',
                              formula: '(Current Shares / Prior Shares - 1) × 100\n${r.shares != null ? (r.shares! / 1e6).toStringAsFixed(1) : "—"}M vs ${r.sharesPrev != null ? (r.sharesPrev! / 1e6).toStringAsFixed(1) : "—"}M = ${_fmtPct(r.dilutionPct, signed: true)}',
                              explain: 'Negative means buybacks (shrinking share count = bigger slice for you). Positive means dilution.',
                              colors: _benchColors(r.dilutionPct, benchmark: 0, scale: 5, higherIsBetter: false),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        const Text('Balance Sheet & Solvency', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF58A6FF))),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _metricTile(
                              'Debt / Eq',
                              r.debtToEquity != null ? '${r.debtToEquity!.toStringAsFixed(2)}x' : '—',
                              hint: 'vs 1.0x',
                              formula: 'Total Debt / Stockholders\' Equity\n${_fmtUsd(r.totalDebt)} / ${_fmtUsd(r.equity)} = ${r.debtToEquity != null ? "${r.debtToEquity!.toStringAsFixed(2)}x" : "—"}',
                              explain: 'Leverage ratio. Above 2.0x signals heavy debt risk during rate spikes or downturns.',
                              colors: _benchColors(r.debtToEquity, benchmark: 1.0, scale: 1.5, higherIsBetter: false),
                            ),
                            _metricTile(
                              'Current Ratio',
                              r.currentRatio != null ? '${r.currentRatio!.toStringAsFixed(2)}x' : '—',
                              hint: 'vs 1.5x',
                              formula: 'Current Assets / Current Liabilities\n${_fmtUsd(r.currentAssets)} / ${_fmtUsd(r.currentLiabilities)} = ${r.currentRatio != null ? "${r.currentRatio!.toStringAsFixed(2)}x" : "—"}',
                              explain: 'Short-term liquidity cushion. Below 1.0x means near-term bills exceed liquid assets.',
                              colors: _benchColors(r.currentRatio, benchmark: 1.5, scale: 1.0),
                            ),
                            _metricTile(
                              'Int. Coverage',
                              r.interestCoverage != null ? '${r.interestCoverage!.toStringAsFixed(1)}x' : '—',
                              hint: 'vs 5.0x',
                              formula: 'Operating Income / Interest Expense\n${_fmtUsd(r.operatingIncome)} / ${_fmtUsd(r.interestExpense)} = ${r.interestCoverage != null ? "${r.interestCoverage!.toStringAsFixed(1)}x" : "—"}',
                              explain: 'How many times operating profit covers annual interest payments. Higher = safer against debt squeeze.',
                              colors: _benchColors(r.interestCoverage, benchmark: 5.0, scale: 8.0),
                            ),
                            _metricTile(
                              'Net Debt',
                              _fmtUsd(r.netDebt),
                              hint: r.netDebt != null && r.netDebt! < 0 ? 'Net Cash' : 'Debt - Cash',
                              formula: 'Total Debt - Cash & Equivalents\n${_fmtUsd(r.totalDebt)} - ${_fmtUsd(r.cash)} = ${_fmtUsd(r.netDebt)}',
                              explain: 'Negative (Net Cash) means cash exceeds total debt — a fortress balance sheet.',
                              colors: r.netDebt != null
                                  ? _benchColors(r.netDebt, benchmark: 0, scale: (r.revenue ?? 1e9) * 0.5, higherIsBetter: false)
                                  : null,
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text('Annual Financials (Latest 10-K)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.ink(0.72))),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _metricTile('Revenue', _fmtUsd(r.revenue)),
                            _metricTile('Net Income', _fmtUsd(r.netIncome)),
                            _metricTile('Op Cash Flow', _fmtUsd(r.operatingCashFlow)),
                            _metricTile('CapEx', _fmtUsd(r.capEx)),
                            _metricTile(
                              'Free Cash Flow',
                              _fmtUsd(r.freeCashFlow),
                              colors: _benchColors(r.freeCashFlow, benchmark: 0, scale: (r.revenue ?? 1e9) * 0.15),
                            ),
                            _metricTile('Total Debt', _fmtUsd(r.totalDebt)),
                            _metricTile('Cash', _fmtUsd(r.cash)),
                            _metricTile('Equity', _fmtUsd(r.equity)),
                          ],
                        ),
                        if (r.redFlags.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          const Text('Red Flags', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFF85149))),
                          const SizedBox(height: 6),
                          for (final f in r.redFlags)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Row(
                                children: [
                                  const Icon(Icons.warning_amber_rounded, size: 16, color: Color(0xFFF85149)),
                                  const SizedBox(width: 8),
                                  Expanded(child: Text(f, style: const TextStyle(fontSize: 12.5))),
                                ],
                              ),
                            ),
                        ],
                        if (r.greenFlags.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          const Text('Strengths', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF3FB950))),
                          const SizedBox(height: 6),
                          for (final g in r.greenFlags)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Row(
                                children: [
                                  const Icon(Icons.check_circle_outline, size: 16, color: Color(0xFF3FB950)),
                                  const SizedBox(width: 8),
                                  Expanded(child: Text(g, style: const TextStyle(fontSize: 12.5))),
                                ],
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                );
              }());
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(alignment: Alignment.centerLeft, child: tabBar),
        Expanded(child: activeBody),
      ],
    );
    if (widget.embedded) return content;
    return Scaffold(
      body: content,
    );
  }

  Widget _buildDiffTab(BuildContext context) {
    final rep = _diffReport;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: _runFilingDiff,
              icon: const Icon(Icons.difference_outlined, size: 16),
              label: const Text('Run Filing Diff'),
            ),
            OutlinedButton.icon(
              onPressed: _loadingFilings ? null : _fetchRecentFilings,
              icon: const Icon(Icons.cloud_download_outlined, size: 16),
              label: Text(
                _loadingFilings ? 'Fetching EDGAR…' : 'List Recent 10-K/10-Q',
              ),
            ),
            TextButton.icon(
              onPressed: () {
                final sample =
                    SecFilingDiffService.sampleFilingPair(widget.ticker);
                setState(() {
                  _priorCtrl.text = sample.prior.trim();
                  _currentCtrl.text = sample.current.trim();
                });
                _runFilingDiff();
              },
              icon: const Icon(Icons.restart_alt, size: 16),
              label: const Text('Load Sample Diff'),
            ),
            if (rep != null)
              FilledButton.tonalIcon(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(
                      text: SecFilingDiffService.buildFilingDiffAiPrompt(rep),
                    ),
                  );
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      duration: Duration(seconds: 2),
                      content: Text('Copied filing diff AI prompt to clipboard.'),
                    ),
                  );
                },
                icon: const Icon(Icons.copy_all_outlined, size: 16),
                label: const Text('Copy AI Prompt'),
              ),
            if (rep != null && !kIsWeb)
              OutlinedButton.icon(
                onPressed: () => showAiChatDialog(
                  context,
                  initialPrompt:
                      SecFilingDiffService.buildFilingDiffAiPrompt(rep),
                ),
                icon: const Icon(Icons.smart_toy_outlined, size: 16),
                label: const Text('Summarize w/ AI'),
              ),
          ],
        ),
        if (_filingsError != null) ...[
          const SizedBox(height: 8),
          Text(
            _filingsError!,
            style: TextStyle(fontSize: 12, color: AppColors.warning),
          ),
        ],
        if (_recentFilings.isNotEmpty) ...[
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Recent SEC EDGAR Filings',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  for (final f in _recentFilings)
                    Text(
                      '${f.form} · Filed ${f.filingDate} · Period ${f.reportDate} · ${f.primaryDocument}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontFamily: 'monospace',
                        color: AppColors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final twoCol = constraints.maxWidth >= 760;
            final priorBox = TextField(
              controller: _priorCtrl,
              maxLines: 7,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
              decoration: const InputDecoration(
                labelText: 'Prior Filing HTML / Text (Item 1A, Item 7, Notes)',
                border: OutlineInputBorder(),
              ),
            );
            final currBox = TextField(
              controller: _currentCtrl,
              maxLines: 7,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
              decoration: const InputDecoration(
                labelText: 'Current Filing HTML / Text (Item 1A, Item 7, Notes)',
                border: OutlineInputBorder(),
              ),
            );
            if (twoCol) {
              return Row(
                children: [
                  Expanded(child: priorBox),
                  const SizedBox(width: 12),
                  Expanded(child: currBox),
                ],
              );
            }
            return Column(
              children: [priorBox, const SizedBox(height: 10), currBox],
            );
          },
        ),
        if (rep != null) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _metricTile('Added', '+${rep.totalAdded}'),
              _metricTile('Removed', '−${rep.totalRemoved}'),
              _metricTile('Modified', '~${rep.totalModified}'),
              _metricTile('High Materiality', '${rep.highMaterialityCount}'),
            ],
          ),
          if (rep.xbrlDeltas.isNotEmpty) ...[
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'YoY XBRL Numeric Deltas',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowHeight: 32,
                        dataRowMinHeight: 30,
                        dataRowMaxHeight: 38,
                        columns: const [
                          DataColumn(label: Text('Line Item')),
                          DataColumn(label: Text('Prior'), numeric: true),
                          DataColumn(label: Text('Current'), numeric: true),
                          DataColumn(label: Text('YoY %'), numeric: true),
                        ],
                        rows: [
                          for (final d in rep.xbrlDeltas)
                            DataRow(
                              cells: [
                                DataCell(Text(d.label)),
                                DataCell(Text(_fmtUsd(d.priorValue))),
                                DataCell(Text(_fmtUsd(d.currentValue))),
                                DataCell(Text(_fmtPct(d.pctDelta, signed: true))),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          for (final sec in rep.sections)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${sec.sectionName}  (+${sec.addedCount} / −${sec.removedCount} / ~${sec.modifiedCount})',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final c in sec.changes)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            border: Border(
                              left: BorderSide(
                                width: 3,
                                color: switch (c.kind) {
                                  FilingChangeKind.added => AppColors.positive,
                                  FilingChangeKind.removed => AppColors.negative,
                                  FilingChangeKind.modified => AppColors.warning,
                                },
                              ),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${c.kind.name.toUpperCase()} · materiality ${c.materialityScore}'
                                '${c.matchedKeywords.isEmpty ? '' : ' (${c.matchedKeywords.join(', ')})'}',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              if (c.priorText != null)
                                Text(
                                  '− ${c.priorText}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.negative,
                                  ),
                                ),
                              if (c.currentText != null)
                                Text(
                                  '+ ${c.currentText}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.positive,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildHeader(TenKHealthReport r) {
    final s = r.healthScore;
    final color = s >= 70
        ? const Color(0xFF3FB950)
        : s >= 45
            ? const Color(0xFFE3B341)
            : const Color(0xFFF85149);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        border: Border.all(color: const Color(0xFF21262D)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: color, width: 2),
            ),
            child: Text(
              '$s',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.entityName, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  'SEC EDGAR 10-K XBRL • FY End: ${r.fiscalEnd ?? "—"}',
                  style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

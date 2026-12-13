import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../engine/factor_engine.dart';
import '../engine/manager_matching_engine.dart';
import '../models/saved_portfolio.dart';
import '../services/ticker_universe_store.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/portfolio_saver_dialog.dart';
import '../widgets/studio_templates.dart';
import '../widgets/ticker_import_dialog.dart';

enum _ManagerMode { performance, factorMatching }

class ManagerPerformanceScreen extends StatefulWidget {
  const ManagerPerformanceScreen({super.key});

  @override
  State<ManagerPerformanceScreen> createState() =>
      _ManagerPerformanceScreenState();
}

class _ManagerPerformanceScreenState extends State<ManagerPerformanceScreen> {
  FactorDataset? _dataset;
  String? _loadError;
  _ManagerMode _mode = _ManagerMode.performance;
  int _rollingMonths = 36;

  // Target factor betas for Factor Style Matching (FF3: Mkt, SMB, HML)
  double _targetMkt = 1.0;
  double _targetSmb = 0.6;
  double _targetHml = 0.3;

  final TextEditingController _bulkController = TextEditingController();
  final GlobalKey _pageCaptureKey = GlobalKey();
  String _bulkStatus = '';
  List<String> _suggestions = const [];

  WorkspaceContext get _ws => WorkspaceContext.instance;

  @override
  void initState() {
    super.initState();
    _ws.addListener(_onWorkspaceChanged);
    _loadData();
  }

  void _onWorkspaceChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ws.removeListener(_onWorkspaceChanged);
    _bulkController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      final ds = await FactorDataset.loadFromAssets();
      if (!mounted) return;
      setState(() => _dataset = ds);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = e.toString());
    }
  }

  Future<void> _applyBulkTickers(String raw) async {
    final ds = _dataset;
    if (ds == null) return;

    final tokens = raw
        .replaceAll('+', ' ')
        .split(RegExp(r'[,\s]+'))
        .map((s) => s.trim().toUpperCase())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    if (tokens.isEmpty) return;

    final res = await TickerUniverseStore.instance.resolveTickers(
      tokens,
      ds.preloadedFunds,
    );
    if (!mounted) return;

    setState(() {
      if (res.found.isNotEmpty) {
        final foundTickers = res.found.map((f) => f.ticker).toList();
        _ws.setActiveTickers(foundTickers, focus: foundTickers.first);
        _bulkStatus = 'Loaded ${res.found.length} fund${res.found.length == 1 ? '' : 's'}'
            '${res.missing.isNotEmpty ? ' · Not found: ${res.missing.join(', ')}' : ''}';
      } else {
        _bulkStatus = 'No matching funds for: ${res.missing.join(', ')}';
      }
    });
  }

  void _onBulkInputChanged(String raw) {
    final tokens = raw.trim().split(RegExp(r'[,\s]+'));
    final lastToken = tokens.isNotEmpty ? tokens.last : '';
    setState(() {
      _suggestions = TickerUniverseStore.instance.searchIndexedTickers(lastToken);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Failed to load dataset:\n$_loadError',
              style: const TextStyle(color: AppColors.negative)),
        ),
      );
    }

    final ds = _dataset;
    if (ds == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final mktProxy = FactorFund(
      ticker: 'MKT',
      name: 'Broad Market (FF Mkt-RF + RF)',
      returns: [
        for (final pt in ds.factorSeries)
          MonthlyReturnPoint(date: pt.date, ret: pt.mktRf + pt.rf),
      ],
    );

    final allFunds = <FactorFund>[
      mktProxy,
      ...ds.preloadedFunds,
      ...TickerUniverseStore.instance.importedFunds.where(
        (imp) => !ds.preloadedFunds.any((p) => p.ticker == imp.ticker),
      ),
    ];
    final fundMap = {for (final f in allFunds) f.ticker: f};

    final focusFund = fundMap[_ws.focusTicker] ?? ds.preloadedFunds.first;
    final benchFund = fundMap[_ws.benchmarkTicker] ?? mktProxy;

    final managerRes = analyzeManagerPerformance(
      focusFund,
      benchFund,
      annualRf: _ws.riskFreeRateAnnual,
      rollingMonths: _rollingMonths,
      maxMonths: _ws.dateWindow.months,
    );

    // Factor matching across active funds
    final candidateFunds = _ws.activeTickers
        .map((t) => fundMap[t])
        .whereType<FactorFund>()
        .toList();
    MatchExposuresResult? matchRes;
    final candidateNames = <String>[];
    if (candidateFunds.isNotEmpty) {
      final mktLoadings = <double>[];
      final smbLoadings = <double>[];
      final hmlLoadings = <double>[];
      for (final f in candidateFunds) {
        var aligned = alignFundWithFactors(f.returns, ds.factorSeries);
        final w = _ws.dateWindow.months;
        if (w != null && aligned.length > w) {
          aligned = aligned.sublist(aligned.length - w);
        }
        if (aligned.length > 6) {
          final reg = runMultivariateRegression(aligned, const ['mkt_rf', 'smb', 'hml']);
          candidateNames.add(f.ticker);
          mktLoadings.add(reg.loadings[0].beta);
          smbLoadings.add(reg.loadings[1].beta);
          hmlLoadings.add(reg.loadings[2].beta);
        }
      }
      if (candidateNames.isNotEmpty) {
        matchRes = solveMatchExposures(
          [_targetMkt, _targetSmb, _targetHml],
          [mktLoadings, smbLoadings, hmlLoadings],
        );
      }
    }

    return StudioScaffold(
      captureKey: _pageCaptureKey,
      title: 'Manager Performance & Factor Matching',
      subtitle:
          'Active Manager: ${focusFund.ticker} vs. ${benchFund.ticker} · Window: ${_ws.dateWindow.label}',
      headerActions: [
        SegmentedButton<_ManagerMode>(
          segments: const [
            ButtonSegment(value: _ManagerMode.performance, label: Text('Manager Perf')),
            ButtonSegment(value: _ManagerMode.factorMatching, label: Text('Factor Matching')),
          ],
          selected: {_mode},
          onSelectionChanged: (s) => setState(() => _mode = s.first),
        ),
        TickerImportButton(onImported: () => setState(() {})),
        ExportMenuButton(
          buildPayload: managerRes.trailing.isEmpty
              ? null
              : () => ExportPayload(
                    baseFileName: 'manager_${focusFund.ticker}_vs_${benchFund.ticker}',
                    pngBoundaryKey: _pageCaptureKey,
                    csvHeaders: const [
                      'Period',
                      'Fund_CAGR_%',
                      'Bench_CAGR_%',
                      'Excess_%',
                      'TrackingError_%',
                      'InfoRatio',
                      'Alpha_%',
                      'Beta',
                    ],
                    csvRows: [
                      for (final r in managerRes.trailing)
                        [
                          r.label,
                          (r.fundReturn * 100).toStringAsFixed(2),
                          (r.benchReturn * 100).toStringAsFixed(2),
                          (r.excessReturn * 100).toStringAsFixed(2),
                          (r.trackingError * 100).toStringAsFixed(2),
                          r.informationRatio.toStringAsFixed(2),
                          (r.alpha * 100).toStringAsFixed(2),
                          r.beta.toStringAsFixed(2),
                        ],
                    ],
                    jsonPayload: {
                      'manager': focusFund.ticker,
                      'benchmark': benchFund.ticker,
                      'monthlyWinRate': managerRes.monthlyWinRate,
                      'trailing': [
                        for (final r in managerRes.trailing)
                          {
                            'period': r.label,
                            'fundReturn': r.fundReturn,
                            'benchReturn': r.benchReturn,
                            'excessReturn': r.excessReturn,
                            'trackingError': r.trackingError,
                            'informationRatio': r.informationRatio,
                          },
                      ],
                    },
                  ),
        ),
        PortfolioPickerButton(
          currentHoldings: () {
            if (_mode == _ManagerMode.factorMatching &&
                matchRes != null &&
                candidateNames.isNotEmpty) {
              return [
                for (int i = 0; i < candidateNames.length; i++)
                  if (matchRes.weights[i] > 0.005)
                    PortfolioHolding(
                      ticker: candidateNames[i],
                      weightPct: matchRes.weights[i] * 100.0,
                    ),
              ];
            }
            final eq = _ws.activeTickers.isEmpty ? 100.0 : 100.0 / _ws.activeTickers.length;
            return _ws.activeTickers
                .map((t) => PortfolioHolding(ticker: t, weightPct: eq))
                .toList();
          },
          currentBenchmark: () => _ws.benchmarkTicker,
          onLoadPortfolio: (pf) async {
            final res = await TickerUniverseStore.instance.resolveTickers(
              [...pf.holdings.map((h) => h.ticker), pf.benchmarkTicker],
              ds.preloadedFunds,
            );
            if (!mounted) return;
            final loaded = pf.holdings
                .map((h) => h.ticker.toUpperCase())
                .where((t) => res.found.any((f) => f.ticker == t))
                .toList();
            if (loaded.isNotEmpty) {
              _ws.setActiveTickers(loaded, focus: loaded.first);
              _ws.setBenchmarkTicker(pf.benchmarkTicker);
            }
          },
        ),
      ],
      sidebar: _buildSidebar(allFunds, benchFund, ds, focusFund),
      sections: _mode == _ManagerMode.performance
          ? _buildPerformanceSections(focusFund, benchFund, managerRes)
          : _buildMatchingSections(candidateNames, matchRes),
    );
  }

  Widget _buildSidebar(
    List<FactorFund> allFunds,
    FactorFund benchFund,
    FactorDataset ds,
    FactorFund focusFund,
  ) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_mode == _ManagerMode.performance) ...[
              const Text(
                'Benchmark',
                style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: allFunds.any((f) => f.ticker == benchFund.ticker)
                    ? benchFund.ticker
                    : allFunds.first.ticker,
                dropdownColor: AppColors.surfaceElevated,
                items: allFunds
                    .map((f) => DropdownMenuItem(
                          value: f.ticker,
                          child: Text('${f.ticker} — ${f.name}', overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (val) {
                  if (val != null) _ws.setBenchmarkTicker(val);
                },
              ),
              const SizedBox(height: 16),
            ] else ...[
              ParameterSliderGroup(
                title: 'Target FF3 Exposures',
                items: [
                  ParameterSliderItem(
                    id: 'mkt',
                    label: 'Market (MKT-RF)',
                    value: _targetMkt,
                    min: 0.0,
                    max: 1.5,
                    divisions: 30,
                    formatValue: (v) => v.toStringAsFixed(2),
                  ),
                  ParameterSliderItem(
                    id: 'smb',
                    label: 'Size (SMB)',
                    value: _targetSmb,
                    min: -0.5,
                    max: 1.2,
                    divisions: 34,
                    formatValue: (v) => v.toStringAsFixed(2),
                  ),
                  ParameterSliderItem(
                    id: 'hml',
                    label: 'Value (HML)',
                    value: _targetHml,
                    min: -0.5,
                    max: 1.2,
                    divisions: 34,
                    formatValue: (v) => v.toStringAsFixed(2),
                  ),
                ],
                onChanged: (id, val) {
                  setState(() {
                    if (id == 'mkt') _targetMkt = val;
                    if (id == 'smb') _targetSmb = val;
                    if (id == 'hml') _targetHml = val;
                  });
                },
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () {
                    final aligned = alignFundWithFactors(focusFund.returns, ds.factorSeries);
                    if (aligned.length > 6) {
                      final reg = runMultivariateRegression(aligned, const ['mkt_rf', 'smb', 'hml']);
                      setState(() {
                        _targetMkt = reg.loadings[0].beta.clamp(0.0, 1.5);
                        _targetSmb = reg.loadings[1].beta.clamp(-0.5, 1.2);
                        _targetHml = reg.loadings[2].beta.clamp(-0.5, 1.2);
                      });
                    }
                  },
                  child: Text('Copy from ${focusFund.ticker}'),
                ),
              ),
              const SizedBox(height: 12),
            ],
            TickerUniverseBar(
              label: _mode == _ManagerMode.performance
                  ? 'Select Manager Fund'
                  : 'Candidate Replication Pool',
              items: allFunds
                  .map(
                    (f) => UniverseTickerItem(
                      ticker: f.ticker,
                      name: f.name,
                      isActive: _ws.activeTickers.contains(f.ticker),
                      isFocused: f.ticker == _ws.focusTicker,
                    ),
                  )
                  .toList(),
              onSelectTicker: _ws.setFocusTicker,
              bulkController: _bulkController,
              onLoadBulk: _applyBulkTickers,
              onBulkInputChanged: _onBulkInputChanged,
              suggestions: _suggestions,
              indexBadge: indexed > 0
                  ? '$indexed local tickers indexed — type any ticker to search & load'
                  : null,
              bulkStatus: _bulkStatus,
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildPerformanceSections(
    FactorFund focusFund,
    FactorFund benchFund,
    ManagerAnalysisResult res,
  ) {
    if (res.trailing.isEmpty) {
      return const [
        Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('Insufficient overlapping history between manager and benchmark.'),
          ),
        ),
      ];
    }

    final full = res.trailing.last;
    final excessPct = (full.excessReturn * 100).toStringAsFixed(2);
    return [
      ScorecardGrid(
        metrics: [
          ScorecardMetric(
            title: 'Active Excess Return',
            value: '${full.excessReturn >= 0 ? '+' : ''}$excessPct%',
            subtitle: 'vs. ${benchFund.ticker} (${full.label})',
            valueColor: full.excessReturn >= 0 ? AppColors.positive : AppColors.negative,
          ),
          ScorecardMetric(
            title: 'Tracking Error',
            value: '${(full.trackingError * 100).toStringAsFixed(2)}%',
            subtitle: 'Annualized active σ',
            valueColor: AppColors.accent,
          ),
          ScorecardMetric(
            title: 'Information Ratio',
            value: full.informationRatio.toStringAsFixed(2),
            subtitle: 'Excess Return / Tracking Error',
          ),
          ScorecardMetric(
            title: 'Monthly Win Rate',
            value: '${(res.monthlyWinRate * 100).toStringAsFixed(1)}%',
            subtitle: 'Months beating ${benchFund.ticker}',
          ),
        ],
      ),
      ChartCard(
        title: '${focusFund.ticker} Rolling ${_rollingMonths}M Active Excess Return',
        trailing: Wrap(
          spacing: 6,
          children: [24, 36, 48, 60].map((w) {
            return ChoiceChip(
              label: Text('${w}M'),
              selected: _rollingMonths == w,
              onSelected: (_) => setState(() => _rollingMonths = w),
            );
          }).toList(),
        ),
        child: _RollingExcessChart(points: res.rolling),
      ),
      AnalyticsTableCard(
        title: 'Trailing Performance vs. ${benchFund.ticker}',
        columns: const [
          DataColumn(label: Text('Period')),
          DataColumn(label: Text('Fund CAGR'), numeric: true),
          DataColumn(label: Text('Bench CAGR'), numeric: true),
          DataColumn(label: Text('Excess'), numeric: true),
          DataColumn(label: Text('Track Err'), numeric: true),
          DataColumn(label: Text('Info Ratio'), numeric: true),
        ],
        rows: res.trailing.map((r) {
          return DataRow(
            cells: [
              DataCell(Text(r.label, style: const TextStyle(fontWeight: FontWeight.w600))),
              DataCell(Text('${(r.fundReturn * 100).toStringAsFixed(2)}%')),
              DataCell(Text('${(r.benchReturn * 100).toStringAsFixed(2)}%')),
              DataCell(
                Text(
                  '${r.excessReturn >= 0 ? '+' : ''}${(r.excessReturn * 100).toStringAsFixed(2)}%',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: r.excessReturn >= 0 ? AppColors.positive : AppColors.negative,
                  ),
                ),
              ),
              DataCell(Text('${(r.trackingError * 100).toStringAsFixed(2)}%')),
              DataCell(Text(r.informationRatio.toStringAsFixed(2))),
            ],
          );
        }).toList(),
      ),
    ];
  }

  List<Widget> _buildMatchingSections(
    List<String> candidateNames,
    MatchExposuresResult? matchRes,
  ) {
    if (matchRes == null || candidateNames.isEmpty) {
      return const [
        Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('Select at least one candidate fund in the pool.'),
          ),
        ),
      ];
    }

    final labels = ['MKT-RF', 'SMB', 'HML'];
    final targets = [_targetMkt, _targetSmb, _targetHml];

    return [
      ScorecardGrid(
        maxColumns: 3,
        metrics: [
          ScorecardMetric(
            title: 'Factor Match RMSE',
            value: matchRes.rmse.toStringAsFixed(4),
            subtitle: 'Lower = closer style replication',
            valueColor: AppColors.accent,
          ),
          ScorecardMetric(
            title: 'Active Candidates',
            value: '${candidateNames.length}',
            subtitle: 'Long-only simplex weights (sum = 100%)',
          ),
          ScorecardMetric(
            title: 'Matched SMB / HML',
            value:
                '${matchRes.matchedBetas[1].toStringAsFixed(2)} / ${matchRes.matchedBetas[2].toStringAsFixed(2)}',
            subtitle:
                'Target: ${_targetSmb.toStringAsFixed(2)} / ${_targetHml.toStringAsFixed(2)}',
            valueColor: AppColors.positive,
          ),
        ],
      ),
      AnalyticsTableCard(
        title: 'Optimal Replicating Portfolio Weights',
        columns: const [
          DataColumn(label: Text('Candidate Ticker')),
          DataColumn(label: Text('Optimal Weight'), numeric: true),
        ],
        rows: [
          for (int i = 0; i < candidateNames.length; i++)
            DataRow(
              cells: [
                DataCell(Text(candidateNames[i], style: const TextStyle(fontWeight: FontWeight.w700))),
                DataCell(Text('${(matchRes.weights[i] * 100).toStringAsFixed(1)}%')),
              ],
            ),
        ],
      ),
      AnalyticsTableCard(
        title: 'Target vs. Matched Factor Exposures',
        columns: const [
          DataColumn(label: Text('Factor')),
          DataColumn(label: Text('Target β'), numeric: true),
          DataColumn(label: Text('Matched β'), numeric: true),
          DataColumn(label: Text('Tracking Gap'), numeric: true),
        ],
        rows: [
          for (int k = 0; k < 3; k++)
            DataRow(
              cells: [
                DataCell(Text(labels[k], style: const TextStyle(fontWeight: FontWeight.w600))),
                DataCell(Text(targets[k].toStringAsFixed(3))),
                DataCell(Text(matchRes.matchedBetas[k].toStringAsFixed(3))),
                DataCell(Text((matchRes.matchedBetas[k] - targets[k]).toStringAsFixed(3))),
              ],
            ),
        ],
      ),
    ];
  }
}

class _RollingExcessChart extends StatelessWidget {
  final List<RollingManagerPoint> points;

  const _RollingExcessChart({required this.points});

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) {
      return const SizedBox(
        height: 180,
        child: Center(
          child: Text('Insufficient history for rolling window.',
              style: TextStyle(color: AppColors.textSecondary)),
        ),
      );
    }

    return SizedBox(
      height: 220,
      width: double.infinity,
      child: CustomPaint(painter: _RollingExcessPainter(points)),
    );
  }
}

class _RollingExcessPainter extends CustomPainter {
  final List<RollingManagerPoint> points;

  _RollingExcessPainter(this.points);

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 48.0;
    const rightPad = 16.0;
    const topPad = 12.0;
    const bottomPad = 24.0;

    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);

    double minY = 0.0;
    double maxY = 0.0;
    for (final p in points) {
      minY = math.min(minY, p.excessReturn * 100);
      maxY = math.max(maxY, p.excessReturn * 100);
    }
    final pad = math.max(1.0, (maxY - minY) * 0.12);
    minY -= pad;
    maxY += pad;

    double xFor(int idx) => leftPad + (idx / (points.length - 1)) * w;
    double yFor(double val) =>
        topPad + h - ((val - minY) / math.max(0.1, maxY - minY)) * h;

    final gridPaint = Paint()
      ..color = AppColors.border.withValues(alpha: 0.45)
      ..strokeWidth = 1;

    for (final val in [minY, 0.0, maxY]) {
      if (val < minY || val > maxY) continue;
      final y = yFor(val);
      canvas.drawLine(Offset(leftPad, y), Offset(leftPad + w, y), gridPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: '${val.toStringAsFixed(1)}%',
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad - tp.width - 6, y - tp.height / 2));
    }

    final path = Path();
    for (int i = 0; i < points.length; i++) {
      final pt = Offset(xFor(i), yFor(points[i].excessReturn * 100));
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );

    for (final pair in [(0, points.first.date), (points.length - 1, points.last.date)]) {
      final tp = TextPainter(
        text: TextSpan(
          text: pair.$2,
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = pair.$1 == 0 ? leftPad : leftPad + w - tp.width;
      tp.paint(canvas, Offset(dx, topPad + h + 6));
    }
  }

  @override
  bool shouldRepaint(covariant _RollingExcessPainter oldDelegate) => true;
}

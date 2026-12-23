import 'package:material_ui/material_ui.dart';

import '../engine/factor_engine.dart';
import '../engine/portfolio_backtest_engine.dart';
import '../engine/portfolio_optimizer_engine.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';
import '../widgets/backtest_charts.dart';
import '../widgets/factor_charts.dart';
import '../widgets/template_charts.dart';

/// Home-tab playground comparing 3 genuinely different Material 3 layouts
/// for the Portfolio Optimization Studio on live data.
class OptimizerLabScreen extends StatefulWidget {
  const OptimizerLabScreen({super.key});

  @override
  State<OptimizerLabScreen> createState() => _OptimizerLabScreenState();
}

enum _LabLayout { workbench, bento, focus }

class _OptimizerLabScreenState extends State<OptimizerLabScreen> {
  FactorDataset? _dataset;
  String? _loadError;

  _LabLayout _layout = _LabLayout.workbench;
  bool _settingsExpanded = false;
  int _v1DetailTab = 0;
  int _v3View = 0;

  OptimizationGoal _goal = OptimizationGoal.maxSharpe;
  CovarianceEstimator _covEstimator = CovarianceEstimator.ledoitWolf;
  OptimizerBaseline _baseline = OptimizerBaseline.equalWeight;
  bool _robustOptimization = false;
  final double _riskAversion = 3.0;
  double _globalMinPct = 0.0;
  double _globalMaxPct = 100.0;
  double _costBps = 10.0;

  WorkspaceContext get _ws => WorkspaceContext.instance;

  static const _palette = [
    AppColors.accent,
    AppColors.positive,
    AppColors.warning,
    Color(0xFFA855F7),
    Color(0xFFF43F5E),
    Color(0xFF06B6D4),
    Color(0xFF84CC16),
    Color(0xFFF97316),
  ];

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

  PortfolioOptimizationResult? _computeResult(FactorDataset ds) {
    final mktProxy = FactorFund(
      ticker: 'MKT',
      name: 'Broad Market (FF Mkt-RF + RF)',
      returns: [
        for (final pt in ds.factorSeries)
          MonthlyReturnPoint(date: pt.date, ret: pt.mktRf + pt.rf),
      ],
    );
    final allFunds = ds.preloadedFunds;
    final activeFunds = _ws.activeTickers
        .map((t) => allFunds.where((f) => f.ticker == t).firstOrNull)
        .whereType<FactorFund>()
        .toList();
    if (activeFunds.length < 2) return null;

    final benchPool = [mktProxy, ...allFunds];
    final benchFund =
        benchPool.where((f) => f.ticker == _ws.benchmarkTicker).firstOrNull ??
        mktProxy;

    return runMultiObjectiveOptimization(
      funds: activeFunds,
      benchmark: benchFund,
      factorSeries: ds.factorSeries,
      goal: _goal,
      covEstimator: _covEstimator,
      baseline: _baseline,
      workspaceWeights: _ws.weightsPct,
      riskAversion: _riskAversion,
      transactionCostBps: _costBps,
      robustOptimization: _robustOptimization,
      rf: _ws.riskFreeRateAnnual,
      maxMonths: _ws.dateWindow.months,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loadError != null) {
      return Center(
        child: Text(
          'Failed to load dataset: $_loadError',
          style: const TextStyle(color: AppColors.negative),
        ),
      );
    }
    final ds = _dataset;
    if (ds == null) {
      return const Center(child: CircularProgressIndicator());
    }

    PortfolioOptimizationResult? res;
    String? optErr;
    try {
      res = _computeResult(ds);
    } catch (e) {
      optErr = e.toString();
    }

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          _buildTopBar(res),
          if (_settingsExpanded) _buildCollapsibleSettings(),
          Expanded(
            child: optErr != null
                ? Center(
                    child: Text(
                      optErr,
                      style: const TextStyle(color: AppColors.negative),
                    ),
                  )
                : res == null
                    ? const Center(
                        child: Text(
                          'Select at least 2 active tickers to optimize.',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(14),
                        child: switch (_layout) {
                          _LabLayout.workbench => _buildV1Workbench(res),
                          _LabLayout.bento => _buildV2Bento(res),
                          _LabLayout.focus => _buildV3Focus(res),
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(PortfolioOptimizationResult? res) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.auto_awesome_mosaic_outlined,
                  size: 18, color: AppColors.accent),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Optimizer Layout Lab',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (res != null)
                    Text(
                      '${res.tickers.length} assets · ${res.goal.label} · ${res.startDate} → ${res.endDate}',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                ],
              ),
            ],
          ),
          SegmentedButton<_LabLayout>(
            segments: const [
              ButtonSegment(
                value: _LabLayout.workbench,
                label: Text('V1 Workbench'),
                icon: Icon(Icons.view_quilt_outlined, size: 15),
              ),
              ButtonSegment(
                value: _LabLayout.bento,
                label: Text('V2 Bento'),
                icon: Icon(Icons.grid_view_rounded, size: 15),
              ),
              ButtonSegment(
                value: _LabLayout.focus,
                label: Text('V3 Focus'),
                icon: Icon(Icons.center_focus_strong_outlined, size: 15),
              ),
            ],
            selected: {_layout},
            onSelectionChanged: (s) => setState(() => _layout = s.first),
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: () =>
                setState(() => _settingsExpanded = !_settingsExpanded),
            icon: Icon(
              _settingsExpanded ? Icons.expand_less : Icons.tune_rounded,
              size: 16,
            ),
            label: Text(_settingsExpanded ? 'Hide Settings' : 'Settings'),
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCollapsibleSettings() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.75),
        border: const Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Wrap(
        spacing: 14,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _labeledControl(
            'Mandate',
            DropdownButton<OptimizationGoal>(
              value: _goal,
              isDense: true,
              underline: const SizedBox.shrink(),
              items: [
                for (final g in OptimizationGoal.values)
                  DropdownMenuItem(value: g, child: Text(g.label)),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _goal = v);
              },
            ),
          ),
          _labeledControl(
            'Covariance',
            DropdownButton<CovarianceEstimator>(
              value: _covEstimator,
              isDense: true,
              underline: const SizedBox.shrink(),
              items: [
                for (final c in CovarianceEstimator.values)
                  DropdownMenuItem(value: c, child: Text(c.label)),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _covEstimator = v);
              },
            ),
          ),
          _labeledControl(
            'Baseline',
            DropdownButton<OptimizerBaseline>(
              value: _baseline,
              isDense: true,
              underline: const SizedBox.shrink(),
              items: [
                for (final b in OptimizerBaseline.values)
                  DropdownMenuItem(value: b, child: Text(b.label)),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _baseline = v);
              },
            ),
          ),
          FilterChip(
            label: const Text('Robust (Resampled)'),
            selected: _robustOptimization,
            onSelected: (v) => setState(() => _robustOptimization = v),
            visualDensity: VisualDensity.compact,
          ),
          SizedBox(
            width: 170,
            child: _sliderControl(
              'Max Wgt: ${_globalMaxPct.toStringAsFixed(0)}%',
              _globalMaxPct,
              20,
              100,
              (v) => setState(() => _globalMaxPct = v),
            ),
          ),
          SizedBox(
            width: 160,
            child: _sliderControl(
              'Min Wgt: ${_globalMinPct.toStringAsFixed(0)}%',
              _globalMinPct,
              0,
              40,
              (v) => setState(() => _globalMinPct = v),
            ),
          ),
          SizedBox(
            width: 160,
            child: _sliderControl(
              'Cost: ${_costBps.toStringAsFixed(0)} bps',
              _costBps,
              0,
              50,
              (v) => setState(() => _costBps = v),
            ),
          ),
        ],
      ),
    );
  }

  Widget _labeledControl(String label, Widget child) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          child,
        ],
      ),
    );
  }

  Widget _sliderControl(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 10.5, color: AppColors.textSecondary),
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2.5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
          ),
          child: Slider(value: value, min: min, max: max, onChanged: onChanged),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // V1 — Split Workbench: KPIs + Hero Split (Growth | Donut) + Tabbed Details
  // ---------------------------------------------------------------------------
  Widget _buildV1Workbench(PortfolioOptimizationResult res) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _kpiStrip(res),
        const SizedBox(height: 12),
        _responsiveRow(
          flexLeft: 7,
          flexRight: 4,
          left: _panel('Portfolio Growth (\$10,000 Initial)', _growthChart(res, 290)),
          right: _panel('Optimal Allocation', _donutChart(res)),
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: Wrap(
                  spacing: 6,
                  children: [
                    for (final (i, label) in const [
                      (0, 'Mandates'),
                      (1, 'Performance'),
                      (2, 'Frontier & Risk'),
                      (3, 'Annual Returns'),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: _v1DetailTab == i,
                        onSelected: (_) => setState(() => _v1DetailTab = i),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ),
              const Divider(height: 16, color: AppColors.border),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: switch (_v1DetailTab) {
                  0 => _mandatesTable(res),
                  1 => _metricsTable(res),
                  2 => _responsiveRow(
                      flexLeft: 6,
                      flexRight: 4,
                      left: _frontierChart(res),
                      right: _correlationGrid(res),
                    ),
                  _ => _annualChart(res),
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // V2 — Bento Dashboard Grid: Balanced proportional cards, zero dead space
  // ---------------------------------------------------------------------------
  Widget _buildV2Bento(PortfolioOptimizationResult res) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _kpiStrip(res),
        const SizedBox(height: 12),
        _responsiveRow(
          flexLeft: 6,
          flexRight: 4,
          left: _panel('Portfolio Growth', _growthChart(res, 270)),
          right: _panel('Efficient Frontier', _frontierChart(res)),
        ),
        const SizedBox(height: 12),
        _responsiveRow(
          flexLeft: 4,
          flexRight: 6,
          left: _panel('Optimal Allocation', _donutChart(res)),
          right: _panel('All-Mandate Comparison', _mandatesTable(res)),
        ),
        const SizedBox(height: 12),
        _responsiveRow(
          flexLeft: 6,
          flexRight: 4,
          left: _panel('Annual Returns', _annualChart(res)),
          right: _panel('Key Metrics', _metricsTable(res)),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // V3 — Focus Studio: One clean full-screen view at a time
  // ---------------------------------------------------------------------------
  Widget _buildV3Focus(PortfolioOptimizationResult res) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _kpiStrip(res),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Growth')),
              ButtonSegment(value: 1, label: Text('Allocation')),
              ButtonSegment(value: 2, label: Text('Frontier')),
              ButtonSegment(value: 3, label: Text('Matrix')),
            ],
            selected: {_v3View},
            onSelectionChanged: (s) => setState(() => _v3View = s.first),
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
          ),
        ),
        const SizedBox(height: 12),
        switch (_v3View) {
          0 => _panel('Portfolio Growth (\$10,000 Initial)', _growthChart(res, 380)),
          1 => _responsiveRow(
              flexLeft: 5,
              flexRight: 5,
              left: _panel('Optimal Allocation', _donutChart(res)),
              right: _panel('Asset Weights', _weightsTable(res)),
            ),
          2 => _panel('Efficient Frontier & Portfolio Placement', _frontierChart(res)),
          _ => _responsiveRow(
              flexLeft: 7,
              flexRight: 3,
              left: _panel('All-Mandate Comparison', _mandatesTable(res)),
              right: _panel('Correlation', _correlationGrid(res)),
            ),
        },
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Shared Building Blocks
  // ---------------------------------------------------------------------------
  Widget _kpiStrip(PortfolioOptimizationResult res) {
    final o = res.optimalMetrics;
    final b = res.baselineMetrics;
    Widget tile(String label, String value, String sub, Color accent) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 10.5,
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                value,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: accent,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                sub,
                style: const TextStyle(
                  fontSize: 10.5,
                  color: AppColors.textSecondary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, c) {
        final items = [
          tile(
            'Expected CAGR',
            '${(o.cagr * 100).toStringAsFixed(2)}%',
            'Base ${(b.cagr * 100).toStringAsFixed(2)}%',
            AppColors.accent,
          ),
          tile(
            'Annual Volatility',
            '${(o.volatility * 100).toStringAsFixed(2)}%',
            'Base ${(b.volatility * 100).toStringAsFixed(2)}%',
            AppColors.textPrimary,
          ),
          tile(
            'Sharpe / Sortino',
            '${o.sharpe.toStringAsFixed(2)} / ${o.sortino.toStringAsFixed(2)}',
            'Base ${b.sharpe.toStringAsFixed(2)}',
            AppColors.positive,
          ),
          tile(
            'Max Drawdown',
            '${(o.maxDrawdown * 100).toStringAsFixed(1)}%',
            'CVaR ${(o.cvar95 * 100).toStringAsFixed(1)}%',
            AppColors.negative,
          ),
        ];
        if (c.maxWidth < 700) {
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in items) SizedBox(width: (c.maxWidth - 8) / 2, child: t),
            ],
          );
        }
        return Row(
          children: [
            for (int i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              items[i],
            ],
          ],
        );
      },
    );
  }

  Widget _responsiveRow({
    required int flexLeft,
    required int flexRight,
    required Widget left,
    required Widget right,
  }) {
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth < 880) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [left, const SizedBox(height: 12), right],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: flexLeft, child: left),
            const SizedBox(width: 12),
            Expanded(flex: flexRight, child: right),
          ],
        );
      },
    );
  }

  Widget _panel(String title, Widget child) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _growthChart(PortfolioOptimizationResult res, double height) {
    return MultiSeriesLineChart(
      height: height,
      unitSuffix: '',
      series: [
        OverlayLineSeries(
          label: 'Optimal (${res.goal.label})',
          dates: res.dates,
          values: res.optimalGrowth,
          color: AppColors.positive,
        ),
        OverlayLineSeries(
          label: 'Baseline',
          dates: res.dates,
          values: res.baselineGrowth,
          color: AppColors.accent,
        ),
        OverlayLineSeries(
          label: 'Benchmark',
          dates: res.dates,
          values: res.benchmarkGrowth,
          color: AppColors.warning,
        ),
      ],
    );
  }

  Widget _donutChart(PortfolioOptimizationResult res) {
    final slices = <DonutSlice>[];
    for (int i = 0; i < res.assetRows.length; i++) {
      final r = res.assetRows[i];
      if (r.optimalWeight <= 0.001) continue;
      slices.add(
        DonutSlice(
          label: r.ticker,
          valuePct: r.optimalWeight * 100.0,
          color: _palette[i % _palette.length],
        ),
      );
    }
    return AllocationDonutChart(slices: slices);
  }

  Widget _frontierChart(PortfolioOptimizationResult res) {
    final curve = [
      for (final p in res.frontier)
        FrontierPoint(
          label: p.label,
          risk: p.volatility * 100.0,
          ret: p.expectedReturn * 100.0,
        ),
    ];
    final pts = <FrontierPoint>[
      for (final r in res.assetRows)
        FrontierPoint(
          label: r.ticker,
          risk: r.standaloneVol * 100.0,
          ret: r.expectedReturn * 100.0,
        ),
      FrontierPoint(
        label: 'Baseline',
        risk: res.baselineMetrics.volatility * 100.0,
        ret: res.baselineMetrics.expectedReturn * 100.0,
        isPortfolio: true,
      ),
      FrontierPoint(
        label: 'Optimal',
        risk: res.optimalMetrics.volatility * 100.0,
        ret: res.optimalMetrics.expectedReturn * 100.0,
        isPortfolio: true,
      ),
    ];
    return SizedBox(
      height: 260,
      child: EfficientFrontierChart(frontierCurve: curve, assets: pts),
    );
  }

  Widget _annualChart(PortfolioOptimizationResult res) {
    final barRows = [
      for (final r in res.annualRows)
        BacktestAnnualRow(
          year: r.year,
          portfolioReturn: r.optimalReturn,
          benchmarkReturn: r.baselineReturn,
        ),
    ];
    return AnnualComparisonBarChart(
      rows: barRows,
      portfolioLabel: 'Optimal',
      benchmarkLabel: 'Baseline',
    );
  }

  Widget _correlationGrid(PortfolioOptimizationResult res) {
    return CorrelationHeatmapGrid(
      labels: res.tickers,
      matrix: res.corrMatrix,
    );
  }

  Widget _mandatesTable(PortfolioOptimizationResult res) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 30,
        dataRowMinHeight: 28,
        dataRowMaxHeight: 30,
        columnSpacing: 16,
        horizontalMargin: 6,
        columns: const [
          DataColumn(label: Text('Mandate')),
          DataColumn(label: Text('CAGR'), numeric: true),
          DataColumn(label: Text('Vol'), numeric: true),
          DataColumn(label: Text('Sharpe'), numeric: true),
          DataColumn(label: Text('Max DD'), numeric: true),
        ],
        rows: [
          for (final m in res.mandateComparison)
            DataRow(
              selected: m.goal == _goal,
              onSelectChanged: (_) => setState(() => _goal = m.goal),
              cells: [
                DataCell(Text(m.goal.label)),
                DataCell(Text('${(m.cagr * 100).toStringAsFixed(2)}%')),
                DataCell(Text('${(m.volatility * 100).toStringAsFixed(2)}%')),
                DataCell(Text(m.sharpe.toStringAsFixed(2))),
                DataCell(
                  Text(
                    '${(m.maxDrawdown * 100).toStringAsFixed(1)}%',
                    style: const TextStyle(color: AppColors.negative),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _metricsTable(PortfolioOptimizationResult res) {
    final o = res.optimalMetrics;
    final b = res.baselineMetrics;
    final rows = [
      ('CAGR', '${(b.cagr * 100).toStringAsFixed(2)}%', '${(o.cagr * 100).toStringAsFixed(2)}%'),
      ('Annual Vol', '${(b.volatility * 100).toStringAsFixed(2)}%', '${(o.volatility * 100).toStringAsFixed(2)}%'),
      ('Sharpe', b.sharpe.toStringAsFixed(2), o.sharpe.toStringAsFixed(2)),
      ('Sortino', b.sortino.toStringAsFixed(2), o.sortino.toStringAsFixed(2)),
      ('Max DD', '${(b.maxDrawdown * 100).toStringAsFixed(1)}%', '${(o.maxDrawdown * 100).toStringAsFixed(1)}%'),
      ('CVaR 95%', '${(b.cvar95 * 100).toStringAsFixed(1)}%', '${(o.cvar95 * 100).toStringAsFixed(1)}%'),
    ];
    return DataTable(
      headingRowHeight: 30,
      dataRowMinHeight: 28,
      dataRowMaxHeight: 30,
      columnSpacing: 20,
      horizontalMargin: 6,
      columns: const [
        DataColumn(label: Text('Metric')),
        DataColumn(label: Text('Baseline'), numeric: true),
        DataColumn(label: Text('Optimal'), numeric: true),
      ],
      rows: [
        for (final (k, bv, ov) in rows)
          DataRow(cells: [
            DataCell(Text(k)),
            DataCell(Text(bv, style: const TextStyle(color: AppColors.textSecondary))),
            DataCell(Text(ov, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
      ],
    );
  }

  Widget _weightsTable(PortfolioOptimizationResult res) {
    return DataTable(
      headingRowHeight: 30,
      dataRowMinHeight: 28,
      dataRowMaxHeight: 30,
      columnSpacing: 16,
      horizontalMargin: 6,
      columns: const [
        DataColumn(label: Text('Ticker')),
        DataColumn(label: Text('Optimal'), numeric: true),
        DataColumn(label: Text('Baseline'), numeric: true),
        DataColumn(label: Text('Risk %'), numeric: true),
      ],
      rows: [
        for (final r in res.assetRows)
          DataRow(cells: [
            DataCell(Text(r.ticker, style: const TextStyle(fontWeight: FontWeight.w600))),
            DataCell(Text('${(r.optimalWeight * 100).toStringAsFixed(1)}%')),
            DataCell(Text('${(r.baselineWeight * 100).toStringAsFixed(1)}%')),
            DataCell(Text('${(r.optimalRiskContrib * 100).toStringAsFixed(1)}%')),
          ]),
      ],
    );
  }
}

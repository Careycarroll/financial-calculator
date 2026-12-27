import 'package:material_ui/material_ui.dart';

import '../engine/valuation_engine.dart';
import '../models/formula_trace.dart';
import '../models/sensitivity_grid.dart';
import '../models/tool_io_envelope.dart';
import '../services/perf_timer.dart';
import '../theme/app_theme.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/factor_charts.dart';
import '../widgets/sensitivity_heatmap_card.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/studio_templates.dart';
import '../widgets/tool_json_io_dialog.dart';

class ValuationScreen extends StatefulWidget {
  const ValuationScreen({super.key});

  @override
  State<ValuationScreen> createState() => _ValuationScreenState();
}

class _ValuationScreenState extends State<ValuationScreen> {
  String? _cachedDcfGridKey;
  SensitivityGrid? _cachedDcfGrid;
  int _tab = 0;

  // DCF
  double _sharePrice = 145.0;
  double _fcfPerShare = 6.50;
  double _stage1Growth = 12.0;
  double _terminalGrowth = 2.5;
  double _wacc = 9.0;
  double _mos = 20.0;
  double _eps = 7.20;
  double _bvps = 28.0;

  // 10-K ($M)
  double _revenue = 12000;
  double _netIncome = 1800;
  double _ebit = 2300;
  double _totalAssets = 15000;
  double _totalLiab = 7500;
  double _curAssets = 4200;
  double _curLiab = 2100;
  double _retEarn = 5200;
  double _mktCap = 28000;

  @override
  Widget build(BuildContext context) {
    final dcf = computeDcfValuation(
      sharePrice: _sharePrice,
      fcfPerShare: _fcfPerShare,
      stage1GrowthPct: _stage1Growth,
      terminalGrowthPct: _terminalGrowth,
      waccPct: _wacc,
      marginOfSafetyPct: _mos,
      eps: _eps,
      bookValuePerShare: _bvps,
    );
    final tenK = computeTenKAnalysis(
      revenue: _revenue,
      netIncome: _netIncome,
      ebit: _ebit,
      totalAssets: _totalAssets,
      totalLiabilities: _totalLiab,
      currentAssets: _curAssets,
      currentLiabilities: _curLiab,
      retainedEarnings: _retEarn,
      marketCap: _mktCap,
    );

    return StudioScaffold(
      title: 'Equity Valuation & 10-K Analyzer',
      subtitle: 'Multi-Stage DCF · Graham Number · DuPont ROE · Altman Z-Score',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'valuation',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'valuation',
            inputs: {
              'sharePrice': _sharePrice,
              'fcfPerShare': _fcfPerShare,
              'stage1GrowthPct': _stage1Growth,
              'terminalGrowthPct': _terminalGrowth,
              'waccPct': _wacc,
              'marginOfSafetyPct': _mos,
              'eps': _eps,
              'bookValuePerShare': _bvps,
            },
            outputs: {
              'intrinsicValuePerShare': dcf.intrinsicValuePerShare,
            },
          ),
          onImportEnvelope: (env) {
            final inp = env.inputs;
            setState(() {
              _sharePrice = (inp['sharePrice'] as num?)?.toDouble() ?? _sharePrice;
              _fcfPerShare = (inp['fcfPerShare'] as num?)?.toDouble() ?? _fcfPerShare;
              _stage1Growth = (inp['stage1GrowthPct'] as num?)?.toDouble() ?? _stage1Growth;
              _terminalGrowth = (inp['terminalGrowthPct'] as num?)?.toDouble() ?? _terminalGrowth;
              _wacc = (inp['waccPct'] as num?)?.toDouble() ?? _wacc;
              _mos = (inp['marginOfSafetyPct'] as num?)?.toDouble() ?? _mos;
              _eps = (inp['eps'] as num?)?.toDouble() ?? _eps;
              _bvps = (inp['bookValuePerShare'] as num?)?.toDouble() ?? _bvps;
            });
          },
        ),
      exportButton: ExportMenuButton(
        buildPayload: () => ExportPayload(
          baseFileName: 'equity_valuation_dcf',
          csvHeaders: const ['Metric', 'Value'],
          csvRows: [
            ['Share Price', _sharePrice.toStringAsFixed(2)],
            ['DCF Intrinsic Value', dcf.intrinsicValuePerShare.toStringAsFixed(2)],
            ['Upside Pct', dcf.upsidePct.toStringAsFixed(2)],
            ['MoS Price', dcf.marginOfSafetyPrice.toStringAsFixed(2)],
            ['WACC Pct', _wacc.toStringAsFixed(2)],
            ['Terminal Growth Pct', _terminalGrowth.toStringAsFixed(2)],
          ],
          jsonPayload: {
            'sharePrice': _sharePrice,
            'fcfPerShare': _fcfPerShare,
            'intrinsicValuePerShare': dcf.intrinsicValuePerShare,
            'upsidePct': dcf.upsidePct,
            'marginOfSafetyPrice': dcf.marginOfSafetyPrice,
            'waccPct': _wacc,
            'stage1GrowthPct': _stage1Growth,
            'terminalGrowthPct': _terminalGrowth,
          },
        ),
      ),
      sidebar: _buildSidebar(),
      sections: [
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Stock DCF')),
              ButtonSegment(value: 1, label: Text('10-K Analyzer')),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.first),
          ),
        ),
        if (_tab == 0) ...[
          ScorecardGrid(
            metrics: [
              ScorecardMetric(
                title: 'DCF Intrinsic Value',
                value: '\$${dcf.intrinsicValuePerShare.toStringAsFixed(2)}',
                subtitle: 'Market Price: \$${_sharePrice.toStringAsFixed(2)}',
                valueColor: dcf.upsidePct >= 0
                    ? AppColors.positive
                    : AppColors.negative,
                traceBuilder: () => FormulaCatalog.fromCatalog(
                  metric: 'dcf',
                  value: '\$${dcf.intrinsicValuePerShare.toStringAsFixed(2)}',
                  terms: {
                    'PV_stage1': '\$${dcf.pvStage1.toStringAsFixed(2)}',
                    'PV_terminal': '\$${dcf.pvTerminal.toStringAsFixed(2)}',
                    'WACC': '${_wacc.toStringAsFixed(2)}%',
                  },
                )!,
              ),
              ScorecardMetric(
                title: 'Upside / (Downside)',
                value:
                    '${dcf.upsidePct >= 0 ? '+' : ''}${dcf.upsidePct.toStringAsFixed(1)}%',
                subtitle:
                    'MoS Target (${_mos.toStringAsFixed(0)}%): \$${dcf.marginOfSafetyPrice.toStringAsFixed(2)}',
                valueColor: dcf.upsidePct >= 0
                    ? AppColors.positive
                    : AppColors.negative,
              ),
              ScorecardMetric(
                title: 'Graham Number',
                value: '\$${dcf.grahamNumber.toStringAsFixed(2)}',
                subtitle: '√(22.5 × EPS × BVPS)',
                valueColor: AppColors.accent,
                traceBuilder: () => FormulaCatalog.fromCatalog(
                  metric: 'grahamNumber',
                  value: '\$${dcf.grahamNumber.toStringAsFixed(2)}',
                  terms: {
                    'EPS': '\$${_eps.toStringAsFixed(2)}',
                    'BVPS': '\$${_bvps.toStringAsFixed(2)}',
                  },
                )!,
              ),
              ScorecardMetric(
                title: 'Value Breakdown',
                value: 'PV1: \$${dcf.pvStage1.toStringAsFixed(1)}',
                subtitle: 'Terminal PV: \$${dcf.pvTerminal.toStringAsFixed(1)}',
              ),
            ],
          ),
          CustomizableDashboardGrid(
            storageKey: 'valuation_tab0',
            items: [
              DashboardItem(
                id: 'val_fcf_chart',
                title: 'Projected vs. Discounted FCF',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: ChartCard(
                  title: '10-Year Projected vs. Discounted FCF / Share (\$)',
                  infoText: 'Compares undiscounted projected free cash flows per share against present values discounted at WACC. Terminal value typically drives 60–80% of DCF equity value.',
                  child: MultiSeriesLineChart(
                    unitSuffix: '',
                    sortDates: false,
                    series: [
                      OverlayLineSeries(
                        label: 'Projected FCF/sh',
                        color: AppColors.positive,
                        dates: dcf.years,
                        values: dcf.projectedFcfPerShare,
                      ),
                      OverlayLineSeries(
                        label: 'Discounted PV/sh',
                        color: AppColors.accent,
                        dates: dcf.years,
                        values: dcf.discountedFcfPerShare,
                      ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'val_dcf_heatmap',
                title: 'DCF Sensitivity Heatmap',
                defaultFullWidth: true,
                defaultRows: 9,
                canAutoFit: true,
                child: SensitivityHeatmapCard(
                  grid: () {
                    final key =
                        '$_sharePrice|$_fcfPerShare|$_stage1Growth|$_terminalGrowth|'
                        '$_wacc|$_mos|$_eps|$_bvps';
                    if (_cachedDcfGrid == null || _cachedDcfGridKey != key) {
                      _cachedDcfGridKey = key;
                      _cachedDcfGrid = PerfTimer.measure(
                        'Valuation.DCFHeatmap (5x5)',
                        () => SensitivityGrid.compute(
                          xLabel: 'WACC',
                          yLabel: 'Terminal Growth',
                          metricLabel:
                              'Implied Fair Value / Share (vs \$${_sharePrice.toStringAsFixed(0)} price)',
                          xValues: SensitivityGrid.axisRange(
                            center: _wacc,
                            stepSize: 1.0,
                            steps: 5,
                            min: 4.5,
                            max: 20.0,
                          ),
                          yValues: SensitivityGrid.axisRange(
                            center: _terminalGrowth,
                            stepSize: 0.5,
                            steps: 5,
                            min: 0.0,
                            max: 5.0,
                          ),
                          baselineX: _wacc,
                          baselineY: _terminalGrowth,
                          threshold: _sharePrice,
                          evaluate: (wacc, gt) => wacc <= gt + 0.5
                              ? double.nan
                              : computeDcfValuation(
                                  sharePrice: _sharePrice,
                                  fcfPerShare: _fcfPerShare,
                                  stage1GrowthPct: _stage1Growth,
                                  terminalGrowthPct: gt,
                                  waccPct: wacc,
                                  marginOfSafetyPct: _mos,
                                  eps: _eps,
                                  bookValuePerShare: _bvps,
                                ).intrinsicValuePerShare,
                        ),
                      );
                    }
                    return _cachedDcfGrid!;
                  }(),
                  formatX: (x) => '${x.toStringAsFixed(1)}%',
                  formatY: (y) => '${y.toStringAsFixed(1)}%',
                  formatValue: (v) =>
                      v.isFinite ? '\$${v.toStringAsFixed(0)}' : 'N/A',
                ),
              ),
            ],
          ),
        ] else ...[
          ScorecardGrid(
            metrics: [
              ScorecardMetric(
                title: 'DuPont ROE',
                value: '${tenK.dupontRoePct.toStringAsFixed(2)}%',
                subtitle: 'ROA: ${tenK.roaPct.toStringAsFixed(2)}%',
                valueColor: tenK.dupontRoePct >= 15
                    ? AppColors.positive
                    : AppColors.accent,
              ),
              ScorecardMetric(
                title: 'Altman Z-Score',
                value: tenK.altmanZScore.toStringAsFixed(2),
                subtitle: tenK.altmanZone,
                valueColor: tenK.altmanZScore > 2.99
                    ? AppColors.positive
                    : (tenK.altmanZScore >= 1.81
                          ? AppColors.warning
                          : AppColors.negative),
              ),
              ScorecardMetric(
                title: 'Current Ratio',
                value: '${tenK.currentRatio.toStringAsFixed(2)}x',
                subtitle:
                    'Debt / Equity: ${tenK.debtToEquity.toStringAsFixed(2)}x',
              ),
              ScorecardMetric(
                title: 'Net Profit Margin',
                value: '${tenK.netMarginPct.toStringAsFixed(1)}%',
                subtitle:
                    'Asset Turnover: ${tenK.assetTurnover.toStringAsFixed(2)}x',
              ),
            ],
          ),
          AnalyticsTableCard(
            title: 'DuPont 3-Step ROE & Solvency Breakdown',
            infoText: 'Decomposes ROE into Net Margin × Asset Turnover × Equity Multiplier so you can separate operating quality from leverage. Altman Z-Score flags balance-sheet distress (< 1.81 for manufacturers).',
            columns: const [
              DataColumn(label: Text('Component')),
              DataColumn(label: Text('Value'), numeric: true),
              DataColumn(label: Text('Interpretation')),
            ],
            rows: [
              DataRow(
                cells: [
                  const DataCell(Text('Net Profit Margin (NI / Rev)')),
                  DataCell(Text('${tenK.netMarginPct.toStringAsFixed(2)}%')),
                  const DataCell(
                    Text('Operating profitability per dollar of sales'),
                  ),
                ],
              ),
              DataRow(
                cells: [
                  const DataCell(Text('Asset Turnover (Rev / Assets)')),
                  DataCell(Text('${tenK.assetTurnover.toStringAsFixed(2)}x')),
                  const DataCell(Text('Capital efficiency generating revenue')),
                ],
              ),
              DataRow(
                cells: [
                  const DataCell(Text('Equity Multiplier (Assets / Equity)')),
                  DataCell(
                    Text('${tenK.equityMultiplier.toStringAsFixed(2)}x'),
                  ),
                  const DataCell(Text('Financial leverage amplification')),
                ],
              ),
              DataRow(
                cells: [
                  const DataCell(Text('DuPont ROE (Margin × Turn × Mult)')),
                  DataCell(
                    Text(
                      '${tenK.dupontRoePct.toStringAsFixed(2)}%',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.positive,
                      ),
                    ),
                  ),
                  const DataCell(Text('Return on shareholders’ equity')),
                ],
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildSidebar() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: _tab == 0
            ? ParameterSliderGroup(
                title: 'DCF & Valuation Inputs',
                items: [
                  ParameterSliderItem(
                    id: 'px',
                    label: 'Current Share Price',
                    value: _sharePrice,
                    min: 5,
                    max: 600,
                    divisions: 119,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                  ),
                  ParameterSliderItem(
                    id: 'fcf',
                    label: 'FCF per Share',
                    value: _fcfPerShare,
                    min: 0.5,
                    max: 40,
                    divisions: 79,
                    formatValue: (v) => '\$${v.toStringAsFixed(2)}',
                  ),
                  ParameterSliderItem(
                    id: 'g1',
                    label: 'Stage-1 Growth %',
                    value: _stage1Growth,
                    min: 0,
                    max: 30,
                    divisions: 60,
                    formatValue: (v) => '${v.toStringAsFixed(1)}%',
                  ),
                  ParameterSliderItem(
                    id: 'gt',
                    label: 'Terminal Growth %',
                    value: _terminalGrowth,
                    min: 0,
                    max: 5,
                    divisions: 20,
                    formatValue: (v) => '${v.toStringAsFixed(2)}%',
                  ),
                  ParameterSliderItem(
                    id: 'wacc',
                    label: 'Discount Rate (WACC)',
                    value: _wacc,
                    min: 5,
                    max: 16,
                    divisions: 22,
                    formatValue: (v) => '${v.toStringAsFixed(1)}%',
                  ),
                  ParameterSliderItem(
                    id: 'mos',
                    label: 'Margin of Safety %',
                    value: _mos,
                    min: 0,
                    max: 50,
                    divisions: 10,
                    formatValue: (v) => '${v.toStringAsFixed(0)}%',
                  ),
                  ParameterSliderItem(
                    id: 'eps',
                    label: 'EPS (TTM)',
                    value: _eps,
                    min: 0.5,
                    max: 40,
                    divisions: 79,
                    formatValue: (v) => '\$${v.toStringAsFixed(2)}',
                  ),
                  ParameterSliderItem(
                    id: 'bv',
                    label: 'Book Value / Share',
                    value: _bvps,
                    min: 1,
                    max: 150,
                    divisions: 149,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                  ),
                ],
                onChanged: (id, val) => setState(() {
                  if (id == 'px') _sharePrice = val;
                  if (id == 'fcf') _fcfPerShare = val;
                  if (id == 'g1') _stage1Growth = val;
                  if (id == 'gt') _terminalGrowth = val;
                  if (id == 'wacc') _wacc = val;
                  if (id == 'mos') _mos = val;
                  if (id == 'eps') _eps = val;
                  if (id == 'bv') _bvps = val;
                }),
              )
            : ParameterSliderGroup(
                title: '10-K Financials (\$M)',
                items: [
                  ParameterSliderItem(
                    id: 'rev',
                    label: 'Revenue',
                    value: _revenue,
                    min: 500,
                    max: 50000,
                    divisions: 99,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}M',
                  ),
                  ParameterSliderItem(
                    id: 'ni',
                    label: 'Net Income',
                    value: _netIncome,
                    min: -2000,
                    max: 15000,
                    divisions: 85,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}M',
                  ),
                  ParameterSliderItem(
                    id: 'ebit',
                    label: 'EBIT',
                    value: _ebit,
                    min: -2000,
                    max: 18000,
                    divisions: 100,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}M',
                  ),
                  ParameterSliderItem(
                    id: 'ta',
                    label: 'Total Assets',
                    value: _totalAssets,
                    min: 500,
                    max: 60000,
                    divisions: 119,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}M',
                  ),
                  ParameterSliderItem(
                    id: 'tl',
                    label: 'Total Liabilities',
                    value: _totalLiab,
                    min: 100,
                    max: 45000,
                    divisions: 90,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}M',
                  ),
                  ParameterSliderItem(
                    id: 'ca',
                    label: 'Current Assets',
                    value: _curAssets,
                    min: 100,
                    max: 25000,
                    divisions: 100,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}M',
                  ),
                  ParameterSliderItem(
                    id: 'cl',
                    label: 'Current Liabilities',
                    value: _curLiab,
                    min: 100,
                    max: 20000,
                    divisions: 100,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}M',
                  ),
                  ParameterSliderItem(
                    id: 're',
                    label: 'Retained Earnings',
                    value: _retEarn,
                    min: -2000,
                    max: 25000,
                    divisions: 54,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}M',
                  ),
                  ParameterSliderItem(
                    id: 'mc',
                    label: 'Market Cap',
                    value: _mktCap,
                    min: 500,
                    max: 100000,
                    divisions: 99,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}M',
                  ),
                ],
                onChanged: (id, val) => setState(() {
                  if (id == 'rev') _revenue = val;
                  if (id == 'ni') _netIncome = val;
                  if (id == 'ebit') _ebit = val;
                  if (id == 'ta') _totalAssets = val;
                  if (id == 'tl') _totalLiab = val;
                  if (id == 'ca') _curAssets = val;
                  if (id == 'cl') _curLiab = val;
                  if (id == 're') _retEarn = val;
                  if (id == 'mc') _mktCap = val;
                }),
              ),
      ),
    );
  }
}

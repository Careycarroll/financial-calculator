import 'package:material_ui/material_ui.dart';

import '../engine/options_stress_engine.dart';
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

class OptionsStressScreen extends StatefulWidget {
  const OptionsStressScreen({super.key});

  @override
  State<OptionsStressScreen> createState() => _OptionsStressScreenState();
}

class _OptionsStressScreenState extends State<OptionsStressScreen> {
  String? _cachedStressGridKey;
  SensitivityGrid? _cachedStressGrid;
  int _tab = 0;

  // Options
  OptionStrategy _strategy = OptionStrategy.ironCondor;
  double _spot = 100.0;
  double _strike = 100.0;
  double _spreadWidth = 5.0;
  double _dte = 45.0;
  double _ivPct = 24.0;
  double _rfPct = 4.5;

  // Stress
  StressScenario _scenario = StressScenario.gfc2008;
  double _portVal = 250000.0;
  double _eqWeightPct = 70.0;
  double _recReturnPct = 8.5;

  @override
  Widget build(BuildContext context) {
    final opt = evaluateOptionStrategy(
      strategy: _strategy,
      spot: _spot,
      strike: _strike,
      spreadWidth: _spreadWidth,
      daysToExpiry: _dte,
      ivPct: _ivPct,
      rfPct: _rfPct,
    );
    final stress = computeMarketStress(
      portfolioValue: _portVal,
      equityWeightPct: _eqWeightPct,
      scenario: _scenario,
      annualRecoveryReturnPct: _recReturnPct,
    );

    return StudioScaffold(
      title: 'Options & Market Stress Lab',
      subtitle: 'Black-Scholes Greeks & Payoffs · Historical Crash & Recovery Stress Testing',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'options_stress',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'options_stress',
            inputs: {
              'spot': _spot,
              'strike': _strike,
              'spreadWidth': _spreadWidth,
              'dte': _dte,
              'ivPct': _ivPct,
              'rfPct': _rfPct,
              'portfolioValue': _portVal,
              'equityWeightPct': _eqWeightPct,
              'recoveryReturnPct': _recReturnPct,
            },
            outputs: {
              'recoveryYears': stress.recoveryYears,
            },
          ),
          onImportEnvelope: (env) {
            final inp = env.inputs;
            setState(() {
              _spot = (inp['spot'] as num?)?.toDouble() ?? _spot;
              _strike = (inp['strike'] as num?)?.toDouble() ?? _strike;
              _spreadWidth = (inp['spreadWidth'] as num?)?.toDouble() ?? _spreadWidth;
              _dte = (inp['dte'] as num?)?.toDouble() ?? _dte;
              _ivPct = (inp['ivPct'] as num?)?.toDouble() ?? _ivPct;
              _rfPct = (inp['rfPct'] as num?)?.toDouble() ?? _rfPct;
              _portVal = (inp['portfolioValue'] as num?)?.toDouble() ?? _portVal;
              _eqWeightPct = (inp['equityWeightPct'] as num?)?.toDouble() ?? _eqWeightPct;
              _recReturnPct = (inp['recoveryReturnPct'] as num?)?.toDouble() ?? _recReturnPct;
            });
          },
        ),
      exportButton: ExportMenuButton(
        buildPayload: () => ExportPayload(
          baseFileName: 'options_stress_lab',
          csvHeaders: const ['Metric', 'Value'],
          csvRows: [
            ['Spot', _spot.toStringAsFixed(2)],
            ['Strike', _strike.toStringAsFixed(2)],
            ['Call Price', opt.quote.callPrice.toStringAsFixed(4)],
            ['Put Price', opt.quote.putPrice.toStringAsFixed(4)],
            ['Call Delta', opt.quote.callDelta.toStringAsFixed(4)],
            ['Gamma', opt.quote.gamma.toStringAsFixed(4)],
            ['Recovery Years', stress.recoveryYears.toStringAsFixed(2)],
          ],
          jsonPayload: {
            'spot': _spot,
            'strike': _strike,
            'dte': _dte,
            'ivPct': _ivPct,
            'callPrice': opt.quote.callPrice,
            'putPrice': opt.quote.putPrice,
            'probOfProfitPct': opt.probOfProfitPct,
            'recoveryYears': stress.recoveryYears,
          },
        ),
      ),
      sidebar: _buildSidebar(),
      sections: [
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Options Lab')),
              ButtonSegment(value: 1, label: Text('Market Stress')),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.first),
          ),
        ),
        if (_tab == 0) ...[
          ScorecardGrid(
            metrics: [
              ScorecardMetric(
                title: opt.breakevens.length > 1
                    ? 'Breakeven Range'
                    : 'Breakeven Price',
                value: opt.breakevens
                    .map((b) => '\$${b.toStringAsFixed(2)}')
                    .join(' / '),
                subtitle:
                    'Prob. of Profit (PoP): ${opt.probOfProfitPct.toStringAsFixed(1)}%',
                valueColor: AppColors.accent,
              ),
              ScorecardMetric(
                title: 'Max Profit / Max Loss',
                value:
                    '${opt.maxProfitUnlimited ? "Unlimited" : "\$${opt.maxProfit.toStringAsFixed(0)}"} / \$${opt.maxLoss.toStringAsFixed(0)}',
                subtitle:
                    'Net ${opt.netCost <= 0 ? "Credit" : "Debit"}: \$${opt.netCost.abs().toStringAsFixed(0)}',
                valueColor: AppColors.positive,
              ),
              ScorecardMetric(
                title: 'BS Call / Put Price',
                value:
                    '\$${opt.quote.callPrice.toStringAsFixed(2)} / \$${opt.quote.putPrice.toStringAsFixed(2)}',
                subtitle:
                    'Delta Δ: ${opt.quote.callDelta.toStringAsFixed(2)} · Gamma Γ: ${opt.quote.gamma.toStringAsFixed(3)}',
              ),
              ScorecardMetric(
                title: 'Daily Theta (Θ) / Vega (ν)',
                value: '\$${opt.quote.callThetaDaily.toStringAsFixed(3)}/d',
                subtitle:
                    'Vega: \$${opt.quote.vega.toStringAsFixed(2)}/1% IV · Put Θ: \$${opt.quote.putThetaDaily.toStringAsFixed(3)}/d',
                valueColor: AppColors.warning,
              ),
            ],
          ),
          CustomizableDashboardGrid(
            storageKey: 'options_stress_tab0',
            items: [
              DashboardItem(
                id: 'opt_pnl_chart',
                title: 'Expiration P&L Curve',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: ChartCard(
                  title:
                      '${_strategy.label} — Expiration P&L (\$ per 100-share contract)',
                  infoText:
                      'Breakeven(s): ${opt.breakevens.map((b) => "\$${b.toStringAsFixed(2)}").join(" & ")} · Probability of Profit at expiry: ${opt.probOfProfitPct.toStringAsFixed(1)}%.',
                  child: MultiSeriesLineChart(
                    unitSuffix: '',
                    sortDates: false,
                    series: [
                      OverlayLineSeries(
                        label: 'Expiry P&L (\$)',
                        color: AppColors.positive,
                        dates: opt.spotLabels,
                        values: opt.expiryPnl,
                      ),
                      OverlayLineSeries(
                        label: 'Breakeven (\$0)',
                        color: AppColors.warning,
                        dates: opt.spotLabels,
                        values: opt.zeroLine,
                      ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'opt_strategy_guide',
                title: 'Trade Ticket & Strategy Guide',
                defaultFullWidth: true,
                defaultRows: 9,
                canAutoFit: true,
                child: _buildStrategyGuideCard(opt),
              ),
            ],
          ),
        ] else ...[
          ScorecardGrid(
            metrics: [
              ScorecardMetric(
                title: 'Portfolio Shock',
                value: '${stress.portfolioShockPct.toStringAsFixed(1)}%',
                subtitle:
                    '${_eqWeightPct.toStringAsFixed(0)}% Equity / ${(100 - _eqWeightPct).toStringAsFixed(0)}% Bond',
                valueColor: AppColors.negative,
              ),
              ScorecardMetric(
                title: 'Trough Portfolio Value',
                value: '\$${(stress.stressedValue / 1000).toStringAsFixed(1)}k',
                subtitle:
                    'Drawdown: -\$${(stress.dollarLoss / 1000).toStringAsFixed(1)}k',
                valueColor: AppColors.warning,
              ),
              ScorecardMetric(
                title: 'Gain Needed to Breakeven',
                value: '+${stress.gainNeededToRecoverPct.toStringAsFixed(1)}%',
                subtitle: 'Asymmetric loss math',
                valueColor: AppColors.accent,
              ),
              ScorecardMetric(
                title: 'Est. Time to Recover',
                value: '${stress.recoveryYears.toStringAsFixed(1)} yrs',
                subtitle:
                    'At ${_recReturnPct.toStringAsFixed(1)}% recovery CAGR',
              ),
            ],
          ),
          CustomizableDashboardGrid(
            storageKey: 'options_stress_tab1',
            items: [
              DashboardItem(
                id: 'stress_recovery_chart',
                title: 'Crash & Recovery Trajectory',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: ChartCard(
                  title: 'Crash & Recovery Trajectory — ${_scenario.label}',
                  child: MultiSeriesLineChart(
                    unitSuffix: '',
                    sortDates: false,
                    series: [
                      OverlayLineSeries(
                        label: 'Portfolio Value (\$)',
                        color: AppColors.accent,
                        dates: stress.months,
                        values: stress.recoveryCurve,
                      ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'stress_heatmap',
                title: 'Recovery Sensitivity Heatmap',
                defaultFullWidth: true,
                defaultRows: 9,
                canAutoFit: true,
                child: SensitivityHeatmapCard(
                  grid: () {
                    final key =
                        '$_portVal|$_eqWeightPct|${_scenario.name}|$_recReturnPct';
                    if (_cachedStressGrid == null ||
                        _cachedStressGridKey != key) {
                      _cachedStressGridKey = key;
                      _cachedStressGrid = PerfTimer.measure(
                        'OptionsStress.Heatmap (5x5)',
                        () => SensitivityGrid.compute(
                          xLabel: 'Equity Weight',
                          yLabel: 'Recovery CAGR',
                          metricLabel:
                              'Est. Years to Recover (${_scenario.label})',
                          xValues: SensitivityGrid.axisRange(
                            center: _eqWeightPct,
                            stepSize: 15.0,
                            steps: 5,
                            min: 10.0,
                            max: 100.0,
                          ),
                          yValues: SensitivityGrid.axisRange(
                            center: _recReturnPct,
                            stepSize: 2.0,
                            steps: 5,
                            min: 2.0,
                            max: 16.0,
                          ),
                          baselineX: _eqWeightPct,
                          baselineY: _recReturnPct,
                          evaluate: (eqPct, recPct) => computeMarketStress(
                            portfolioValue: _portVal,
                            equityWeightPct: eqPct,
                            scenario: _scenario,
                            annualRecoveryReturnPct: recPct,
                          ).recoveryYears,
                        ),
                      );
                    }
                    return _cachedStressGrid!;
                  }(),
                  formatX: (x) => '${x.toStringAsFixed(0)}%',
                  formatY: (y) => '${y.toStringAsFixed(1)}%',
                  formatValue: (v) => '${v.toStringAsFixed(1)}y',
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildStrategyGuideCard(OptionStrategyResult opt) {
    final g = guideForOptionStrategy(_strategy, _spot, _strike, _spreadWidth);
    return Column(
      children: [
        AnalyticsTableCard(
          title: 'Trade Ticket: Leg Costs, Capital & Breakeven Math',
          infoText: 'Shows the exact Black-Scholes price of each leg (1 contract = 100 shares) and how they sum to your Net Cost and Breakeven.',
          trailing: Text(
            'Capital Required: \$${opt.capitalRequired.toStringAsFixed(0)}',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.accent,
            ),
          ),
          columns: const [
            DataColumn(label: Text('Action')),
            DataColumn(label: Text('Leg / Instrument')),
            DataColumn(label: Text('Price / Sh'), numeric: true),
            DataColumn(label: Text('100-Sh Cash Flow'), numeric: true),
          ],
          rows: [
            for (final leg in opt.legQuotes)
              DataRow(
                cells: [
                  DataCell(
                    Text(
                      leg.action,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  DataCell(Text(leg.instrument)),
                  DataCell(Text('\$${leg.pricePerShare.toStringAsFixed(2)}')),
                  DataCell(
                    Text(
                      '${leg.cashFlow100 >= 0 ? '+' : '-'}\$${leg.cashFlow100.abs().toStringAsFixed(0)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: leg.cashFlow100 >= 0
                            ? AppColors.positive
                            : AppColors.negative,
                      ),
                    ),
                  ),
                ],
              ),
            DataRow(
              cells: [
                const DataCell(
                  Text(
                    'Breakeven',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.accent,
                    ),
                  ),
                ),
                DataCell(
                  Text(
                    opt.breakevenFormula,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const DataCell(Text('—')),
                DataCell(
                  Text(
                    '${opt.netCost <= 0 ? 'Net Credit +' : 'Net Debit -'}\$${opt.netCost.abs().toStringAsFixed(0)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: opt.netCost <= 0
                          ? AppColors.positive
                          : AppColors.warning,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.menu_book_outlined,
                      size: 18,
                      color: AppColors.accent,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Strategy Guide: ${_strategy.label}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    Chip(label: Text('Outlook: ${g.outlook}')),
                    Chip(label: Text('Legs: ${g.legs}')),
                    Chip(label: Text('Greeks: ${g.greeksProfile}')),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  g.explanation,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textPrimary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Key Risk: ${g.keyRisk}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.warning,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSidebar() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_tab == 0) ...[
              const Text(
                'Option Strategy',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 4),
              DropdownButtonFormField<OptionStrategy>(
                isExpanded: true,
                initialValue: _strategy,
                dropdownColor: AppColors.surfaceElevated,
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                ),
                items: OptionStrategy.values
                    .map(
                      (s) => DropdownMenuItem(value: s, child: Text(s.label)),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _strategy = v);
                },
              ),
              const SizedBox(height: 12),
              ParameterSliderGroup(
                title: 'Black-Scholes Parameters',
                items: [
                  ParameterSliderItem(
                    id: 'spot',
                    label: 'Spot Price',
                    value: _spot,
                    min: 20,
                    max: 500,
                    divisions: 96,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                  ),
                  ParameterSliderItem(
                    id: 'strike',
                    label: 'Center Strike',
                    value: _strike,
                    min: 20,
                    max: 500,
                    divisions: 96,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                  ),
                  ParameterSliderItem(
                    id: 'width',
                    label: 'Spread / Wing Width',
                    value: _spreadWidth,
                    min: 1,
                    max: 30,
                    divisions: 29,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                  ),
                  ParameterSliderItem(
                    id: 'dte',
                    label: 'Days to Expiry',
                    value: _dte,
                    min: 5,
                    max: 365,
                    divisions: 72,
                    formatValue: (v) => '${v.toInt()}d',
                  ),
                  ParameterSliderItem(
                    id: 'iv',
                    label: 'Implied Volatility %',
                    value: _ivPct,
                    min: 5,
                    max: 100,
                    divisions: 95,
                    formatValue: (v) => '${v.toStringAsFixed(0)}%',
                  ),
                  ParameterSliderItem(
                    id: 'rf',
                    label: 'Risk-Free Rate %',
                    value: _rfPct,
                    min: 0,
                    max: 10,
                    divisions: 20,
                    formatValue: (v) => '${v.toStringAsFixed(1)}%',
                  ),
                ],
                onChanged: (id, val) => setState(() {
                  if (id == 'spot') _spot = val;
                  if (id == 'strike') _strike = val;
                  if (id == 'width') _spreadWidth = val;
                  if (id == 'dte') _dte = val;
                  if (id == 'iv') _ivPct = val;
                  if (id == 'rf') _rfPct = val;
                }),
              ),
            ] else ...[
              const Text(
                'Historical Stress Scenario',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 4),
              DropdownButtonFormField<StressScenario>(
                isExpanded: true,
                initialValue: _scenario,
                dropdownColor: AppColors.surfaceElevated,
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                ),
                items: StressScenario.values
                    .map(
                      (s) => DropdownMenuItem(
                        value: s,
                        child: Text(s.label, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _scenario = v);
                },
              ),
              const SizedBox(height: 12),
              ParameterSliderGroup(
                title: 'Portfolio Exposure',
                items: [
                  ParameterSliderItem(
                    id: 'val',
                    label: 'Portfolio Value',
                    value: _portVal,
                    min: 25000,
                    max: 2000000,
                    divisions: 79,
                    formatValue: (v) => '\$${(v / 1000).toStringAsFixed(0)}k',
                  ),
                  ParameterSliderItem(
                    id: 'eq',
                    label: 'Equity Allocation %',
                    value: _eqWeightPct,
                    min: 0,
                    max: 100,
                    divisions: 20,
                    formatValue: (v) => '${v.toStringAsFixed(0)}%',
                  ),
                  ParameterSliderItem(
                    id: 'rec',
                    label: 'Recovery Return %/yr',
                    value: _recReturnPct,
                    min: 2,
                    max: 15,
                    divisions: 26,
                    formatValue: (v) => '${v.toStringAsFixed(1)}%',
                  ),
                ],
                onChanged: (id, val) => setState(() {
                  if (id == 'val') _portVal = val;
                  if (id == 'eq') _eqWeightPct = val;
                  if (id == 'rec') _recReturnPct = val;
                }),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../engine/dynamic_withdrawal_engine.dart';
import '../engine/retirement_fire_engine.dart';
import '../models/sensitivity_grid.dart';
import '../models/tool_io_envelope.dart';
import '../services/perf_timer.dart';
import '../theme/app_theme.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/dynamic_withdrawal_card.dart';
import '../widgets/factor_charts.dart';
import '../widgets/sensitivity_heatmap_card.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/studio_templates.dart';
import '../widgets/tool_json_io_dialog.dart';

class RetirementFireScreen extends StatefulWidget {
  const RetirementFireScreen({super.key});

  @override
  State<RetirementFireScreen> createState() => _RetirementFireScreenState();
}

class _RetirementFireScreenState extends State<RetirementFireScreen> {
  int _tab = 0;

  // FIRE & Projections shared inputs
  int _currentAge = 32;
  int _retirementAge = 55;
  double _annualIncome = 140000;
  double _annualExpenses = 72000;
  double _currentSavings = 180000;
  double _monthlyContribution = 2800;
  double _nominalReturnPct = 8.0;
  SensitivityGrid? _cachedFireGrid;
  String? _cachedFireGridKey;
  double _annualVolPct = 14.0;
  double _inflationPct = 2.5;
  double _taxDragPct = 10.0;
  double _swrPct = 4.0;
  int _projYears = 25;
  bool _fatTails = false;

  // Drawdown inputs
  double _retBalance = 1800000;
  double _annualWithdrawal = 72000;
  double _guardrailBandPct = 20.0;
  double _ssAnnual = 28000;
  int _ssStartYear = 5;
  double _healthcareShock = 12000;
  List<WithdrawalStrategyResult>? _dynamicWithdrawalResults;

  String _fmtK(double v) => v >= 1e6
      ? '\$${(v / 1e6).toStringAsFixed(2)}M'
      : '\$${(v / 1000).toStringAsFixed(0)}k';

  @override
  Widget build(BuildContext context) {
    final fire = computeFirePlan(
      currentAge: _currentAge,
      retirementAge: _retirementAge,
      annualIncome: _annualIncome,
      annualExpenses: _annualExpenses,
      currentSavings: _currentSavings,
      monthlyContribution: _monthlyContribution,
      expectedNominalReturnPct: _nominalReturnPct,
      inflationPct: _inflationPct,
      swrPct: _swrPct,
      annualVolPct: _annualVolPct,
      fatTails: _fatTails,
    );
    final proj = computeWealthProjections(
      initialPrincipal: _currentSavings,
      monthlyContribution: _monthlyContribution,
      years: _projYears,
      nominalReturnPct: _nominalReturnPct,
      inflationPct: _inflationPct,
      taxDragPct: _taxDragPct,
    );
    final realRetPct =
        (((1.0 + _nominalReturnPct / 100.0) / (1.0 + _inflationPct / 100.0)) -
            1.0) *
        100.0;
    final dd = computeDrawdownEngine(
      initialBalance: _retBalance,
      annualWithdrawal: _annualWithdrawal,
      horizonYears: 30,
      expectedRealReturnPct: realRetPct,
      guardrailBandPct: _guardrailBandPct,
      socialSecurityAnnual: _ssAnnual,
      socialSecurityStartYear: _ssStartYear,
      annualVolPct: _annualVolPct,
      fatTails: _fatTails,
      healthcareShockAnnual: _healthcareShock,
    );

    return StudioScaffold(
      title: 'Retirement, FIRE & Wealth Projections',
      subtitle: 'Stochastic FIRE Fan Cones · Compounding Crossover · Guardrails & SWR Matrix',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'retirement_fire',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'retirement_fire',
            inputs: {
              'currentAge': _currentAge,
              'retirementAge': _retirementAge,
              'annualIncome': _annualIncome,
              'annualExpenses': _annualExpenses,
              'currentSavings': _currentSavings,
              'monthlyContribution': _monthlyContribution,
              'nominalReturnPct': _nominalReturnPct,
              'annualVolPct': _annualVolPct,
              'inflationPct': _inflationPct,
              'taxDragPct': _taxDragPct,
              'swrPct': _swrPct,
              'projYears': _projYears,
              'fatTails': _fatTails,
            },
            outputs: {
              'regularFireTarget': fire.regularFireTarget,
              'probReachFiByTargetAgePct': fire.probReachFiByTargetAgePct,
              if (_dynamicWithdrawalResults != null)
                'dynamicWithdrawalStrategies': [
                  for (final s in _dynamicWithdrawalResults!)
                    {
                      'strategy': s.strategy.name,
                      'fixedHorizonSurvivalRate': s.fixedHorizonSurvivalRate,
                      'mortalityWeightedSurvivalRate':
                          s.mortalityWeightedSurvivalRate,
                      'p50AnnualSpend': s.p50AnnualSpend,
                      'worst5PctAnnualSpend': s.worst5PctAnnualSpend,
                      'endingWealthP50': s.endingWealthP50,
                    },
                ],
            },
          ),
          onImportEnvelope: (env) {
            final inp = env.inputs;
            setState(() {
              _currentAge = (inp['currentAge'] as num?)?.toInt() ?? _currentAge;
              _retirementAge = (inp['retirementAge'] as num?)?.toInt() ?? _retirementAge;
              _annualIncome = (inp['annualIncome'] as num?)?.toDouble() ?? _annualIncome;
              _annualExpenses = (inp['annualExpenses'] as num?)?.toDouble() ?? _annualExpenses;
              _currentSavings = (inp['currentSavings'] as num?)?.toDouble() ?? _currentSavings;
              _monthlyContribution = (inp['monthlyContribution'] as num?)?.toDouble() ?? _monthlyContribution;
              _nominalReturnPct = (inp['nominalReturnPct'] as num?)?.toDouble() ?? _nominalReturnPct;
              _annualVolPct = (inp['annualVolPct'] as num?)?.toDouble() ?? _annualVolPct;
              _inflationPct = (inp['inflationPct'] as num?)?.toDouble() ?? _inflationPct;
              _taxDragPct = (inp['taxDragPct'] as num?)?.toDouble() ?? _taxDragPct;
              _swrPct = (inp['swrPct'] as num?)?.toDouble() ?? _swrPct;
              _projYears = (inp['projYears'] as num?)?.toInt() ?? _projYears;
              _fatTails = (inp['fatTails'] as bool?) ?? _fatTails;
            });
          },
        ),
      exportButton: ExportMenuButton(
        buildPayload: () => ExportPayload(
          baseFileName: 'retirement_fire_plan',
          csvHeaders: const ['Metric', 'Value'],
          csvRows: [
            ['Regular FIRE Target', fire.regularFireTarget.toStringAsFixed(0)],
            ['Lean FIRE Target', fire.leanFireTarget.toStringAsFixed(0)],
            ['Fat FIRE Target', fire.fatFireTarget.toStringAsFixed(0)],
            ['Prob Reach FI Pct', fire.probReachFiByTargetAgePct.toStringAsFixed(1)],
            ['Years to FI', fire.yearsToFi.toStringAsFixed(1)],
            ['Savings Rate Pct', fire.savingsRatePct.toStringAsFixed(1)],
            if (_dynamicWithdrawalResults != null)
              for (final s in _dynamicWithdrawalResults!)
                [
                  'Dynamic ${s.strategy.name} Longevity Surv Pct',
                  (s.mortalityWeightedSurvivalRate * 100).toStringAsFixed(1),
                ],
          ],
          jsonPayload: {
            'currentAge': _currentAge,
            'retirementAge': _retirementAge,
            'annualIncome': _annualIncome,
            'annualExpenses': _annualExpenses,
            'currentSavings': _currentSavings,
            'regularFireTarget': fire.regularFireTarget,
            'probReachFiByTargetAgePct': fire.probReachFiByTargetAgePct,
            'yearsToFi': fire.yearsToFi,
            if (_dynamicWithdrawalResults != null)
              'dynamicWithdrawalStrategies': [
                for (final s in _dynamicWithdrawalResults!)
                  {
                    'strategy': s.strategy.name,
                    'mortalityTable': s.mortalityTable.name,
                    'fixedHorizonSurvivalRate': s.fixedHorizonSurvivalRate,
                    'mortalityWeightedSurvivalRate':
                        s.mortalityWeightedSurvivalRate,
                    'meanAnnualSpend': s.meanAnnualSpend,
                    'p50AnnualSpend': s.p50AnnualSpend,
                    'worst5PctAnnualSpend': s.worst5PctAnnualSpend,
                    'spendingVolatility': s.spendingVolatility,
                    'endingWealthP5': s.endingWealthP5,
                    'endingWealthP50': s.endingWealthP50,
                    'endingWealthP95': s.endingWealthP95,
                  },
              ],
          },
        ),
      ),
      sidebar: _buildSidebar(),
      sections: [
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('FIRE')),
              ButtonSegment(value: 1, label: Text('Projections')),
              ButtonSegment(value: 2, label: Text('Drawdown')),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.first),
          ),
        ),
        if (_tab == 0) ...[
          ScorecardGrid(
            metrics: [
              ScorecardMetric(
                title: 'Regular FIRE Target',
                value: _fmtK(fire.regularFireTarget),
                subtitle:
                    'Lean: ${_fmtK(fire.leanFireTarget)} · Fat: ${_fmtK(fire.fatFireTarget)}',
                valueColor: AppColors.accent,
              ),
              ScorecardMetric(
                title: 'Prob. of FI by Age $_retirementAge',
                value: '${fire.probReachFiByTargetAgePct.toStringAsFixed(0)}%',
                subtitle:
                    'Median FI: ${fire.yearsToFi.toStringAsFixed(1)} yrs (Age ${fire.fiAge.toStringAsFixed(0)})',
                valueColor: fire.probReachFiByTargetAgePct >= 75
                    ? AppColors.positive
                    : AppColors.warning,
                infoText: 'Monte Carlo probability (800 paths) of reaching Regular FIRE by your target retirement age.',
              ),
              ScorecardMetric(
                title: 'Savings Rate & Crossover',
                value: '${fire.savingsRatePct.toStringAsFixed(1)}%',
                subtitle: fire.crossoverYear != null
                    ? 'Growth > Savings in Yr ${fire.crossoverYear}'
                    : 'Contributions drive early phase',
              ),
              ScorecardMetric(
                title: 'Coast FIRE Target',
                value: _fmtK(fire.coastFireTarget),
                subtitle: fire.coastFireReached
                    ? 'Coast FIRE Reached!'
                    : 'Target at age $_currentAge',
                valueColor: fire.coastFireReached
                    ? AppColors.positive
                    : AppColors.warning,
              ),
            ],
          ),
          CustomizableDashboardGrid(
            storageKey: 'retirement_fire_tab0',
            items: [
              DashboardItem(
                id: 'fire_fan_chart',
                title: 'Stochastic Real FIRE Fan Chart',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: ChartCard(
                  title:
                      'Stochastic Real FIRE Fan Chart (P10 / P50 / P90 vs. Target)',
                  infoText:
                      'Models sequence-of-returns uncertainty (${_annualVolPct.toStringAsFixed(0)}% vol${_fatTails ? ", Student-t fat tails" : ""}). P10 is adverse downside; P50 is median.',
                  child: MultiSeriesLineChart(
                    unitSuffix: '',
                    sortDates: false,
                    series: [
                      OverlayLineSeries(
                        label: 'P90 (Upside)',
                        color: AppColors.positive,
                        dates: fire.ages,
                        values: fire.p90Curve,
                      ),
                      OverlayLineSeries(
                        label: 'P50 (Median)',
                        color: AppColors.accent,
                        dates: fire.ages,
                        values: fire.portfolioCurve,
                      ),
                      OverlayLineSeries(
                        label: 'P10 (Downside)',
                        color: AppColors.negative,
                        dates: fire.ages,
                        values: fire.p10Curve,
                      ),
                      OverlayLineSeries(
                        label: 'FIRE Target',
                        color: AppColors.warning,
                        dates: fire.ages,
                        values: fire.fireTargetCurve,
                      ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'fire_heatmap',
                title: 'FI Probability Sensitivity Heatmap',
                defaultFullWidth: true,
                defaultRows: 9,
                canAutoFit: true,
                child: SensitivityHeatmapCard(
                  grid: () {
                    final key =
                        '$_currentAge|$_retirementAge|$_annualIncome|$_annualExpenses|'
                        '$_currentSavings|$_monthlyContribution|$_nominalReturnPct|'
                        '$_inflationPct|$_swrPct|$_annualVolPct|$_fatTails';
                    if (_cachedFireGrid == null || _cachedFireGridKey != key) {
                      _cachedFireGridKey = key;
                      _cachedFireGrid = PerfTimer.measure(
                        'FIRE.Heatmap (5x5)',
                        () => SensitivityGrid.compute(
                          xLabel: 'Nominal Return',
                          yLabel: 'Inflation',
                          metricLabel:
                              'Prob. Reaching FI by Age $_retirementAge (target ${_fmtK(fire.regularFireTarget)})',
                          xValues: SensitivityGrid.axisRange(
                            center: _nominalReturnPct,
                            stepSize: 1.5,
                            steps: 5,
                            min: 1.0,
                            max: 16.0,
                          ),
                          yValues: SensitivityGrid.axisRange(
                            center: _inflationPct,
                            stepSize: 0.75,
                            steps: 5,
                            min: 0.5,
                            max: 8.0,
                          ),
                          baselineX: _nominalReturnPct,
                          baselineY: _inflationPct,
                          threshold: 80.0,
                          evaluate: (retPct, infPct) => computeFirePlan(
                            currentAge: _currentAge,
                            retirementAge: _retirementAge,
                            annualIncome: _annualIncome,
                            annualExpenses: _annualExpenses,
                            currentSavings: _currentSavings,
                            monthlyContribution: _monthlyContribution,
                            expectedNominalReturnPct: retPct,
                            inflationPct: infPct,
                            swrPct: _swrPct,
                            annualVolPct: _annualVolPct,
                            fatTails: _fatTails,
                            simulations: 200,
                          ).probReachFiByTargetAgePct,
                        ),
                      );
                    }
                    return _cachedFireGrid!;
                  }(),
                  formatX: (x) => '${x.toStringAsFixed(1)}%',
                  formatY: (y) => '${y.toStringAsFixed(2)}%',
                  formatValue: (v) => '${v.toStringAsFixed(0)}%',
                ),
              ),
            ],
          ),
        ] else if (_tab == 1) ...[
          ScorecardGrid(
            metrics: [
              ScorecardMetric(
                title: 'Ending Nominal Balance',
                value: _fmtK(proj.last.nominalBalance),
                subtitle:
                    'Year $_projYears after ${_taxDragPct.toStringAsFixed(0)}% tax drag',
                valueColor: AppColors.positive,
              ),
              ScorecardMetric(
                title: 'Ending Real (CPI-Adj)',
                value: _fmtK(proj.last.realBalance),
                subtitle:
                    '${_inflationPct.toStringAsFixed(1)}% annual inflation',
                valueColor: AppColors.accent,
              ),
              ScorecardMetric(
                title: 'Total Cash Contributed',
                value: _fmtK(proj.last.cashContributed),
                subtitle: 'Principal + contributions',
              ),
              ScorecardMetric(
                title: 'Compounded Gain',
                value: _fmtK(proj.last.growthGain),
                subtitle:
                    '${((proj.last.growthGain / proj.last.nominalBalance) * 100).toStringAsFixed(0)}% of ending balance',
                valueColor: AppColors.positive,
              ),
            ],
          ),
          CustomizableDashboardGrid(
            storageKey: 'retirement_fire_tab1',
            items: [
              DashboardItem(
                id: 'fire_proj_chart',
                title: 'Compounding Breakdown',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: ChartCard(
                  title:
                      'Compounding Breakdown: Nominal vs. Real vs. Cash Contributed',
                  child: MultiSeriesLineChart(
                    unitSuffix: '',
                    sortDates: false,
                    series: [
                      OverlayLineSeries(
                        label: 'Nominal Balance',
                        color: AppColors.positive,
                        dates: [for (final r in proj) 'Yr ${r.year}'],
                        values: [for (final r in proj) r.nominalBalance],
                      ),
                      OverlayLineSeries(
                        label: 'Real (CPI-Adj)',
                        color: AppColors.accent,
                        dates: [for (final r in proj) 'Yr ${r.year}'],
                        values: [for (final r in proj) r.realBalance],
                      ),
                      OverlayLineSeries(
                        label: 'Cash Contributed',
                        color: AppColors.warning,
                        dates: [for (final r in proj) 'Yr ${r.year}'],
                        values: [for (final r in proj) r.cashContributed],
                      ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'fire_proj_table',
                title: '5-Year Milestone Schedule',
                defaultFullWidth: true,
                defaultRows: 8,
                canAutoFit: true,
                child: AnalyticsTableCard(
                  title: '5-Year Compounding Milestone Schedule',
                  columns: const [
                    DataColumn(label: Text('Year'), numeric: true),
                    DataColumn(label: Text('Cash Contributed'), numeric: true),
                    DataColumn(label: Text('Annual Growth'), numeric: true),
                    DataColumn(label: Text('Total Gain'), numeric: true),
                    DataColumn(label: Text('Nominal'), numeric: true),
                    DataColumn(label: Text('Real (CPI-Adj)'), numeric: true),
                  ],
                  rows: proj
                      .where(
                        (r) =>
                            r.year == 0 ||
                            r.year % 5 == 0 ||
                            r.year == proj.last.year,
                      )
                      .map(
                        (r) => DataRow(
                          cells: [
                            DataCell(Text('Yr ${r.year}')),
                            DataCell(Text(_fmtK(r.cashContributed))),
                            DataCell(
                              Text(
                                _fmtK(r.annualGrowth),
                                style: const TextStyle(
                                  color: AppColors.positive,
                                ),
                              ),
                            ),
                            DataCell(Text(_fmtK(r.growthGain))),
                            DataCell(
                              Text(
                                _fmtK(r.nominalBalance),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                _fmtK(r.realBalance),
                                style: const TextStyle(color: AppColors.accent),
                              ),
                            ),
                          ],
                        ),
                      )
                      .toList(),
                ),
              ),
            ],
          ),
        ] else ...[
          ScorecardGrid(
            metrics: [
              ScorecardMetric(
                title: 'Base vs. Guardrail Survival',
                value:
                    '${dd.baseSurvivalPct.toStringAsFixed(0)}% / ${dd.guardrailSurvivalPct.toStringAsFixed(0)}%',
                subtitle:
                    'Median End: ${_fmtK(dd.baseEndingWealth)} vs ${_fmtK(dd.guardrailEndingWealth)}',
                valueColor: dd.guardrailSurvivalPct >= 85
                    ? AppColors.positive
                    : AppColors.warning,
              ),
              ScorecardMetric(
                title: 'Solved Max SWR',
                value: '${dd.solvedMaxSwr95Pct.toStringAsFixed(2)}% (95%)',
                subtitle:
                    '90% Confidence: ${dd.solvedMaxSwr90Pct.toStringAsFixed(2)}%',
                valueColor: AppColors.accent,
                infoText: 'Highest initial withdrawal rate that survives 30 years in 95% (or 90%) of stochastic paths.',
              ),
              ScorecardMetric(
                title: 'Historical Bear Stress',
                value: dd.crashDepletionYear == -1
                    ? 'Survives 30Y'
                    : 'Depletes Yr ${dd.crashDepletionYear}',
                subtitle: '3-yr bear (-14%/-18%/-22%) at start',
                valueColor: dd.crashDepletionYear == -1
                    ? AppColors.positive
                    : AppColors.negative,
              ),
              ScorecardMetric(
                title: 'Guardrail Triggers (Avg)',
                value:
                    '${dd.avgGuardrailCuts.toStringAsFixed(1)} cuts / ${dd.avgGuardrailRaises.toStringAsFixed(1)} raises',
                subtitle:
                    'Init WR: ${((_annualWithdrawal / _retBalance) * 100).toStringAsFixed(2)}%',
              ),
            ],
          ),
          CustomizableDashboardGrid(
            storageKey: 'retirement_fire_tab2',
            items: [
              DashboardItem(
                id: 'fire_dd_fan',
                title: '30-Year Stochastic Drawdown Fan',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: ChartCard(
                  title: '30-Year Stochastic Drawdown Fan (P10 / P50 / Guardrails / Bear Stress)',
                  child: MultiSeriesLineChart(
                    unitSuffix: '',
                    sortDates: false,
                    series: [
                      OverlayLineSeries(
                        label: 'P90 (Upside)',
                        color: AppColors.positive,
                        dates: dd.years,
                        values: dd.p90Path,
                      ),
                      OverlayLineSeries(
                        label:
                            'Guardrail P50 (±${_guardrailBandPct.toStringAsFixed(0)}%)',
                        color: const Color(0xFFA855F7),
                        dates: dd.years,
                        values: dd.guardrailPath,
                      ),
                      OverlayLineSeries(
                        label: 'Base P50 (Fixed)',
                        color: AppColors.accent,
                        dates: dd.years,
                        values: dd.basePath,
                      ),
                      OverlayLineSeries(
                        label: 'P10 (Downside)',
                        color: AppColors.warning,
                        dates: dd.years,
                        values: dd.p10Path,
                      ),
                      OverlayLineSeries(
                        label: '2000-Style Bear Stress',
                        color: AppColors.negative,
                        dates: dd.years,
                        values: dd.crashStressPath,
                      ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'fire_dd_bridge',
                title: 'Cash-Flow Bridge',
                defaultSpan: 7,
                defaultRows: 9,
                preferredAspectRatio: 2.0,
                child: ChartCard(
                  title: 'Annual Cash-Flow Bridge: Portfolio Drawdown vs. Social Security',
                  child: MultiSeriesLineChart(
                    unitSuffix: '',
                    sortDates: false,
                    height: 240,
                    series: [
                      OverlayLineSeries(
                        label: 'Net Portfolio Withdrawal',
                        color: AppColors.warning,
                        dates: dd.years,
                        values: dd.netDrawdownSeries,
                      ),
                      OverlayLineSeries(
                        label: 'Social Security / Pension',
                        color: AppColors.positive,
                        dates: dd.years,
                        values: dd.ssBridgeSeries,
                      ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'fire_dd_swr',
                title: 'SWR Survival Matrix',
                defaultSpan: 5,
                defaultRows: 9,
                canAutoFit: true,
                child: AnalyticsTableCard(
                  title: 'Safe Withdrawal Rate (SWR) Survival Matrix',
                  infoText: 'Probability of portfolio surviving 20, 30, and 40 years across withdrawal rates.',
                  columns: const [
                    DataColumn(label: Text('Initial WR %'), numeric: true),
                    DataColumn(label: Text('20-Year Surv'), numeric: true),
                    DataColumn(label: Text('30-Year Surv'), numeric: true),
                    DataColumn(label: Text('40-Year Surv'), numeric: true),
                  ],
                  rows: dd.swrMatrix.map((r) {
                    Color col(double s) => s >= 90
                        ? AppColors.positive
                        : (s >= 75 ? AppColors.warning : AppColors.negative);
                    return DataRow(
                      cells: [
                        DataCell(
                          Text(
                            '${r.swrPct.toStringAsFixed(1)}%',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        DataCell(
                          Text(
                            '${r.surv20YrPct.toStringAsFixed(0)}%',
                            style: TextStyle(color: col(r.surv20YrPct)),
                          ),
                        ),
                        DataCell(
                          Text(
                            '${r.surv30YrPct.toStringAsFixed(0)}%',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: col(r.surv30YrPct),
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            '${r.surv40YrPct.toStringAsFixed(0)}%',
                            style: TextStyle(color: col(r.surv40YrPct)),
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
              ),
              DashboardItem(
                id: 'fire_dd_dynamic_compare',
                title: 'Dynamic Withdrawal & Longevity Comparison',
                defaultFullWidth: true,
                defaultRows: 11,
                canAutoFit: true,
                child: DynamicWithdrawalCard(
                  initialBalance: _retBalance,
                  initialWithdrawalRate: _annualWithdrawal / _retBalance,
                  horizonYears: 30,
                  meanRealReturn: realRetPct / 100.0,
                  annualVol: _annualVolPct / 100.0,
                  useFatTails: _fatTails,
                  startAge: _retirementAge,
                  onResultsUpdated: (list) => _dynamicWithdrawalResults = list,
                ),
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
        child: Column(
          children: [
            if (_tab != 2)
              ParameterSliderGroup(
                title: 'Accumulation & FIRE Inputs',
                items: [
                  if (_tab == 0) ...[
                    ParameterSliderItem(
                      id: 'age',
                      label: 'Current Age',
                      value: _currentAge.toDouble(),
                      min: 18,
                      max: 70,
                      divisions: 52,
                      formatValue: (v) => '${v.toInt()}',
                    ),
                    ParameterSliderItem(
                      id: 'retAge',
                      label: 'Target Retirement Age',
                      value: _retirementAge.toDouble(),
                      min: 35,
                      max: 75,
                      divisions: 40,
                      formatValue: (v) => '${v.toInt()}',
                    ),
                    ParameterSliderItem(
                      id: 'inc',
                      label: 'Annual Income',
                      value: _annualIncome,
                      min: 30000,
                      max: 500000,
                      divisions: 47,
                      formatValue: _fmtK,
                    ),
                    ParameterSliderItem(
                      id: 'exp',
                      label: 'Annual Expenses',
                      value: _annualExpenses,
                      min: 20000,
                      max: 250000,
                      divisions: 46,
                      formatValue: _fmtK,
                    ),
                    ParameterSliderItem(
                      id: 'swr',
                      label: 'Safe Withdrawal Rate %',
                      value: _swrPct,
                      min: 2.5,
                      max: 6.0,
                      divisions: 14,
                      formatValue: (v) => '${v.toStringAsFixed(2)}%',
                    ),
                  ],
                  ParameterSliderItem(
                    id: 'sav',
                    label: 'Current Portfolio',
                    value: _currentSavings,
                    min: 0,
                    max: 2000000,
                    divisions: 40,
                    formatValue: _fmtK,
                  ),
                  ParameterSliderItem(
                    id: 'mo',
                    label: 'Monthly Contribution',
                    value: _monthlyContribution,
                    min: 0,
                    max: 15000,
                    divisions: 60,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                  ),
                  if (_tab == 1) ...[
                    ParameterSliderItem(
                      id: 'yrs',
                      label: 'Horizon (Years)',
                      value: _projYears.toDouble(),
                      min: 5,
                      max: 45,
                      divisions: 40,
                      formatValue: (v) => '${v.toInt()}y',
                    ),
                    ParameterSliderItem(
                      id: 'tax',
                      label: 'Tax Drag %',
                      value: _taxDragPct,
                      min: 0,
                      max: 35,
                      divisions: 35,
                      formatValue: (v) => '${v.toStringAsFixed(0)}%',
                    ),
                  ],
                  ParameterSliderItem(
                    id: 'ret',
                    label: 'Expected Nominal Return %',
                    value: _nominalReturnPct,
                    min: 2,
                    max: 14,
                    divisions: 24,
                    formatValue: (v) => '${v.toStringAsFixed(1)}%',
                  ),
                  if (_tab == 0)
                    ParameterSliderItem(
                      id: 'vol',
                      label: 'Annual Volatility %',
                      value: _annualVolPct,
                      min: 4,
                      max: 28,
                      divisions: 24,
                      formatValue: (v) => '${v.toStringAsFixed(0)}%',
                      infoText: 'Standard deviation of annual returns. Higher volatility widens the P10–P90 cone and lowers median compounded wealth (volatility drag). Typical: ~15% all-equity, ~10% 60/40, ~6% conservative.',
                    ),
                  ParameterSliderItem(
                    id: 'inf',
                    label: 'Inflation %',
                    value: _inflationPct,
                    min: 0,
                    max: 7,
                    divisions: 14,
                    formatValue: (v) => '${v.toStringAsFixed(1)}%',
                  ),
                ],
                onChanged: (id, val) => setState(() {
                  if (id == 'age') _currentAge = val.round();
                  if (id == 'retAge') _retirementAge = val.round();
                  if (id == 'inc') _annualIncome = val;
                  if (id == 'exp') _annualExpenses = val;
                  if (id == 'swr') _swrPct = val;
                  if (id == 'sav') _currentSavings = val;
                  if (id == 'mo') _monthlyContribution = val;
                  if (id == 'yrs') _projYears = val.round();
                  if (id == 'tax') _taxDragPct = val;
                  if (id == 'ret') _nominalReturnPct = val;
                  if (id == 'vol') _annualVolPct = val;
                  if (id == 'inf') _inflationPct = val;
                }),
              )
            else
              ParameterSliderGroup(
                title: 'Drawdown Engine Inputs',
                items: [
                  ParameterSliderItem(
                    id: 'rbal',
                    label: 'Retirement Portfolio',
                    value: _retBalance,
                    min: 200000,
                    max: 5000000,
                    divisions: 48,
                    formatValue: _fmtK,
                  ),
                  ParameterSliderItem(
                    id: 'rwd',
                    label: 'Annual Spending',
                    value: _annualWithdrawal,
                    min: 20000,
                    max: 250000,
                    divisions: 46,
                    formatValue: _fmtK,
                  ),
                  ParameterSliderItem(
                    id: 'guard',
                    label: 'Guardrail Band %',
                    value: _guardrailBandPct,
                    min: 10,
                    max: 40,
                    divisions: 15,
                    formatValue: (v) => '±${v.toStringAsFixed(0)}%',
                  ),
                  ParameterSliderItem(
                    id: 'vol',
                    label: 'Portfolio Volatility %',
                    value: _annualVolPct,
                    min: 4,
                    max: 25,
                    divisions: 21,
                    formatValue: (v) => '${v.toStringAsFixed(0)}%',
                    infoText: 'Year-to-year return swing in retirement. Higher volatility increases sequence-of-returns risk and lowers your Solved Max Safe Withdrawal Rate.',
                  ),
                  ParameterSliderItem(
                    id: 'ss',
                    label: 'Social Security / Pension',
                    value: _ssAnnual,
                    min: 0,
                    max: 80000,
                    divisions: 40,
                    formatValue: _fmtK,
                  ),
                  ParameterSliderItem(
                    id: 'ssy',
                    label: 'SS Start Year',
                    value: _ssStartYear.toDouble(),
                    min: 1,
                    max: 15,
                    divisions: 14,
                    formatValue: (v) => 'Yr ${v.toInt()}',
                  ),
                  ParameterSliderItem(
                    id: 'hc',
                    label: 'Late-Life Healthcare (+Yr 20)',
                    value: _healthcareShock,
                    min: 0,
                    max: 50000,
                    divisions: 25,
                    formatValue: _fmtK,
                  ),
                ],
                onChanged: (id, val) => setState(() {
                  if (id == 'rbal') _retBalance = val;
                  if (id == 'rwd') _annualWithdrawal = val;
                  if (id == 'guard') _guardrailBandPct = val;
                  if (id == 'vol') _annualVolPct = val;
                  if (id == 'ss') _ssAnnual = val;
                  if (id == 'ssy') _ssStartYear = val.round();
                  if (id == 'hc') _healthcareShock = val;
                }),
              ),
            if (_tab != 1)
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Row(
                  children: [
                    const Flexible(
                      child: Text(
                        'Fat-Tail Student-t (df=5)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    const InfoBubbleIcon(
                      title: 'Fat-Tail Student-t (df=5)',
                      message: 'Normal bell-curve simulations underestimate rare market crashes (2000, 2008, 2020). Student-t (df=5) keeps the same average volatility but injects more extreme tail drops and rebounds so your plan is stress-tested against real-world black swans.',
                      size: 14,
                    ),
                  ],
                ),
                value: _fatTails,
                onChanged: (v) => setState(() => _fatTails = v),
              ),
          ],
        ),
      ),
    );
  }
}

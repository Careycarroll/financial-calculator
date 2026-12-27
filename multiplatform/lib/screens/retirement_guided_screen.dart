import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/retirement_fire_engine.dart';
import '../models/tool_io_envelope.dart';
import '../services/retirement_plan_store.dart';
import '../theme/app_theme.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/factor_charts.dart';
import '../widgets/studio_templates.dart';
import '../widgets/tool_json_io_dialog.dart';

class RetirementGuidedScreen extends StatefulWidget {
  const RetirementGuidedScreen({super.key});

  @override
  State<RetirementGuidedScreen> createState() => _RetirementGuidedScreenState();
}

class _RetirementGuidedScreenState extends State<RetirementGuidedScreen> {
  RetirementPlanStore get _s => RetirementPlanStore.instance;

  int get _step => _s.step;
  set _step(int v) => _s.step = v;
  int get _currentAge => _s.currentAge;
  set _currentAge(int v) => _s.currentAge = v;
  int get _retirementAge => _s.retirementAge;
  set _retirementAge(int v) => _s.retirementAge = v;
  int get _lifeExpectancy => _s.lifeExpectancy;
  set _lifeExpectancy(int v) => _s.lifeExpectancy = v;
  double get _annualIncome => _s.annualIncome;
  set _annualIncome(double v) => _s.annualIncome = v;
  double get _annualExpenses => _s.annualExpenses;
  set _annualExpenses(double v) => _s.annualExpenses = v;
  double get _swrPct => _s.swrPct;
  set _swrPct(double v) => _s.swrPct = v;
  double get _inflationPct => _s.inflationPct;
  set _inflationPct(double v) => _s.inflationPct = v;

  double get _currentSavings => _s.currentSavings;
  set _currentSavings(double v) => _s.currentSavings = v;
  double get _monthlyContribution => _s.monthlyContribution;
  set _monthlyContribution(double v) => _s.monthlyContribution = v;
  double get _nominalReturnPct => _s.nominalReturnPct;
  set _nominalReturnPct(double v) => _s.nominalReturnPct = v;
  double get _annualVolPct => _s.annualVolPct;
  set _annualVolPct(double v) => _s.annualVolPct = v;
  double get _taxDragPct => _s.taxDragPct;
  set _taxDragPct(double v) => _s.taxDragPct = v;
  bool get _fatTails => _s.fatTails;
  set _fatTails(bool v) => _s.fatTails = v;

  double get _ssAnnual => _s.ssAnnual;
  set _ssAnnual(double v) => _s.ssAnnual = v;
  int get _ssStartAge => _s.ssStartAge;
  set _ssStartAge(int v) => _s.ssStartAge = v;
  double get _healthcareShock => _s.healthcareShock;
  set _healthcareShock(double v) => _s.healthcareShock = v;
  double get _guardrailBandPct => _s.guardrailBandPct;
  set _guardrailBandPct(double v) => _s.guardrailBandPct = v;

  @override
  void initState() {
    super.initState();
    _s.ensureLoaded();
  }

  void _update(VoidCallback fn) {
    fn();
    _s.save();
  }

  static const _stepTitles = [
    '1. Profile & Goals',
    '2. Savings & Growth',
    '3. Income & Guardrails',
    '4. Plan & Stress Test',
  ];

  String _fmtK(double v) => v.abs() >= 1e6
      ? '\$${(v / 1e6).toStringAsFixed(2)}M'
      : '\$${(v / 1000).toStringAsFixed(0)}k';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _s,
      builder: (context, _) => _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final yrsToRet = math.max(1, _retirementAge - _currentAge);
    final retHorizon = math.max(10, _lifeExpectancy - _retirementAge);
    final ssStartYear = math.max(0, _ssStartAge - _retirementAge);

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

    final retIdx = yrsToRet.clamp(0, fire.portfolioCurve.length - 1);
    final projectedAtRetP10 = fire.p10Curve[retIdx];
    final projectedAtRetP50 = fire.portfolioCurve[retIdx];
    final projectedAtRetP90 = fire.p90Curve[retIdx];

    final realReturnPct =
        (((1.0 + _nominalReturnPct / 100.0) / (1.0 + _inflationPct / 100.0)) -
            1.0) *
        100.0;

    final drawdown = computeDrawdownEngine(
      initialBalance: math.max(50000.0, projectedAtRetP50),
      annualWithdrawal: _annualExpenses,
      horizonYears: retHorizon,
      expectedRealReturnPct: realReturnPct,
      guardrailBandPct: _guardrailBandPct,
      socialSecurityAnnual: _ssAnnual,
      socialSecurityStartYear: ssStartYear,
      annualVolPct: _annualVolPct,
      fatTails: _fatTails,
      healthcareShockAnnual: _healthcareShock,
      healthcareStartYear: math.min(20, math.max(5, retHorizon - 10)),
    );

    return StudioScaffold(
      guideId: 'retirement_guided',
      title: 'Retirement Guided Flow',
      subtitle:
          'Walk through your timeline, savings, Social Security bridge, and Monte Carlo drawdown stress-test in 4 steps.',
      jsonIoButton: ToolJsonIoButton(
        toolId: 'retirement_fire',
        buildExportEnvelope: () => ToolIoEnvelope.now(
          tool: 'retirement_fire',
          inputs: {
            'currentAge': _currentAge,
            'retirementAge': _retirementAge,
            'lifeExpectancy': _lifeExpectancy,
            'annualIncome': _annualIncome,
            'annualExpenses': _annualExpenses,
            'currentSavings': _currentSavings,
            'monthlyContribution': _monthlyContribution,
            'nominalReturnPct': _nominalReturnPct,
            'annualVolPct': _annualVolPct,
            'inflationPct': _inflationPct,
            'taxDragPct': _taxDragPct,
            'swrPct': _swrPct,
            'fatTails': _fatTails,
            'ssAnnual': _ssAnnual,
            'ssStartAge': _ssStartAge,
            'healthcareShock': _healthcareShock,
            'guardrailBandPct': _guardrailBandPct,
          },
          outputs: {
            'regularFireTarget': fire.regularFireTarget,
            'projectedAtRetP50': projectedAtRetP50,
            'probReachFiByTargetAgePct': fire.probReachFiByTargetAgePct,
          },
        ),
        onImportEnvelope: (env) {
          final inp = env.inputs;
          _update(() {
            _currentAge = (inp['currentAge'] as num?)?.toInt() ?? _currentAge;
            _retirementAge =
                (inp['retirementAge'] as num?)?.toInt() ?? _retirementAge;
            _lifeExpectancy =
                (inp['lifeExpectancy'] as num?)?.toInt() ?? _lifeExpectancy;
            _annualIncome =
                (inp['annualIncome'] as num?)?.toDouble() ?? _annualIncome;
            _annualExpenses =
                (inp['annualExpenses'] as num?)?.toDouble() ?? _annualExpenses;
            _currentSavings =
                (inp['currentSavings'] as num?)?.toDouble() ?? _currentSavings;
            _monthlyContribution =
                (inp['monthlyContribution'] as num?)?.toDouble() ??
                _monthlyContribution;
            _nominalReturnPct =
                (inp['nominalReturnPct'] as num?)?.toDouble() ??
                _nominalReturnPct;
            _annualVolPct =
                (inp['annualVolPct'] as num?)?.toDouble() ?? _annualVolPct;
            _inflationPct =
                (inp['inflationPct'] as num?)?.toDouble() ?? _inflationPct;
            _taxDragPct =
                (inp['taxDragPct'] as num?)?.toDouble() ?? _taxDragPct;
            _swrPct = (inp['swrPct'] as num?)?.toDouble() ?? _swrPct;
            _fatTails = (inp['fatTails'] as bool?) ?? _fatTails;
            _ssAnnual = (inp['ssAnnual'] as num?)?.toDouble() ?? _ssAnnual;
            _ssStartAge = (inp['ssStartAge'] as num?)?.toInt() ?? _ssStartAge;
            _healthcareShock =
                (inp['healthcareShock'] as num?)?.toDouble() ??
                _healthcareShock;
            _guardrailBandPct =
                (inp['guardrailBandPct'] as num?)?.toDouble() ??
                _guardrailBandPct;
          });
        },
      ),
      exportButton: ExportMenuButton(
        buildPayload: () => ExportPayload(
          baseFileName: 'retirement_guided_plan',
          csvHeaders: const ['Metric', 'Value'],
          csvRows: [
            ['Current Age', '$_currentAge'],
            ['Retirement Age', '$_retirementAge'],
            ['Life Expectancy', '$_lifeExpectancy'],
            ['Regular FIRE Target', fire.regularFireTarget.toStringAsFixed(0)],
            ['Projected at Ret P10', projectedAtRetP10.toStringAsFixed(0)],
            ['Projected at Ret P50', projectedAtRetP50.toStringAsFixed(0)],
            ['Projected at Ret P90', projectedAtRetP90.toStringAsFixed(0)],
            [
              'Prob Reach FI Pct',
              fire.probReachFiByTargetAgePct.toStringAsFixed(1),
            ],
          ],
          jsonPayload: {
            'currentAge': _currentAge,
            'retirementAge': _retirementAge,
            'lifeExpectancy': _lifeExpectancy,
            'annualExpenses': _annualExpenses,
            'currentSavings': _currentSavings,
            'regularFireTarget': fire.regularFireTarget,
            'projectedAtRetP10': projectedAtRetP10,
            'projectedAtRetP50': projectedAtRetP50,
            'projectedAtRetP90': projectedAtRetP90,
            'probReachFiByTargetAgePct': fire.probReachFiByTargetAgePct,
          },
        ),
      ),
      sections: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(),
                const SizedBox(height: 16),
                _buildStepperBar(),
                const SizedBox(height: 20),
                if (_step == 0) _buildStep1(fire, yrsToRet, retHorizon),
                if (_step == 1)
                  _buildStep2(
                    fire,
                    yrsToRet,
                    projectedAtRetP10,
                    projectedAtRetP50,
                    projectedAtRetP90,
                  ),
                if (_step == 2)
                  _buildStep3(drawdown, projectedAtRetP50, retHorizon),
                if (_step == 3) ...[
                  _buildStep4(
                    fire,
                    drawdown,
                    computeLifetimeTrajectory(
                      currentAge: _currentAge,
                      retirementAge: _retirementAge,
                      lifeExpectancy: _lifeExpectancy,
                      currentSavings: _currentSavings,
                      monthlyContribution: _monthlyContribution,
                      annualExpenses: _annualExpenses,
                      expectedNominalReturnPct: _nominalReturnPct,
                      inflationPct: _inflationPct,
                      socialSecurityAnnual: _ssAnnual,
                      ssStartAge: _ssStartAge,
                      guardrailBandPct: _guardrailBandPct,
                      annualVolPct: _annualVolPct,
                      fatTails: _fatTails,
                      healthcareShockAnnual: _healthcareShock,
                      healthcareStartOffsetYears: math.min(
                        20,
                        math.max(5, retHorizon - 10),
                      ),
                    ),
                    projectedAtRetP50,
                    retHorizon,
                  ),
                ],
                const SizedBox(height: 20),
                _buildNavFooter(),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader() {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Retirement Guided Flow',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Walk through your timeline, savings, Social Security bridge, and Monte Carlo drawdown stress-test in 4 steps.',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Chip(
              avatar: Icon(
                Icons.save_outlined,
                size: 15,
                color: AppColors.positive,
              ),
              label: Text('Auto-saved locally', style: TextStyle(fontSize: 11)),
              visualDensity: VisualDensity.compact,
            ),
            const SizedBox(width: 8),
            TextButton.icon(
              onPressed: () => _s.resetToDefaults(),
              icon: const Icon(Icons.restart_alt, size: 16),
              label: const Text('Reset'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStepperBar() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Wrap(
          spacing: 10,
          runSpacing: 8,
          children: List.generate(_stepTitles.length, (i) {
            final isActive = i == _step;
            final isDone = i < _step;
            return InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _update(() => _step = i),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: isActive
                      ? AppColors.accent.withValues(alpha: 0.16)
                      : isDone
                      ? AppColors.positive.withValues(alpha: 0.10)
                      : AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isActive
                        ? AppColors.accent
                        : isDone
                        ? AppColors.positive.withValues(alpha: 0.45)
                        : AppColors.border,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isDone
                          ? Icons.check_circle
                          : isActive
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 16,
                      color: isActive
                          ? AppColors.accent
                          : isDone
                          ? AppColors.positive
                          : AppColors.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _stepTitles[i],
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: isActive
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: isActive
                            ? AppColors.accent
                            : AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildStep1(FireProjectionResult fire, int yrsToRet, int retHorizon) {
    final replacementPct = _annualIncome > 0
        ? (_annualExpenses / _annualIncome) * 100.0
        : 0.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 820;
        final inputs = ParameterSliderGroup(
          title: 'Profile & Goals',
          items: [
            ParameterSliderItem(
              id: 'age',
              label: 'Current Age',
              value: _currentAge.toDouble(),
              min: 18,
              max: 75,
              divisions: 57,
              formatValue: (v) => '${v.round()} yrs',
            ),
            ParameterSliderItem(
              id: 'retAge',
              label: 'Target Retirement Age',
              value: _retirementAge.toDouble(),
              min: math.max(25, _currentAge + 1).toDouble(),
              max: 80,
              divisions: math.max(1, 80 - math.max(25, _currentAge + 1)),
              formatValue: (v) => '${v.round()} yrs',
            ),
            ParameterSliderItem(
              id: 'lifeExp',
              label: 'Plan Through Age',
              value: _lifeExpectancy.toDouble(),
              min: math.max(70, _retirementAge + 10).toDouble(),
              max: 100,
              divisions: math.max(1, 100 - math.max(70, _retirementAge + 10)),
              formatValue: (v) => '${v.round()} yrs',
            ),
            ParameterSliderItem(
              id: 'inc',
              label: 'Annual Gross Income',
              value: _annualIncome,
              min: 40000,
              max: 500000,
              divisions: 46,
              formatValue: _fmtK,
            ),
            ParameterSliderItem(
              id: 'exp',
              label: 'Target Spending / yr',
              value: _annualExpenses,
              min: 25000,
              max: 250000,
              divisions: 45,
              formatValue: _fmtK,
            ),
            ParameterSliderItem(
              id: 'swr',
              label: 'Safe Withdrawal Rate',
              value: _swrPct,
              min: 2.5,
              max: 6.0,
              divisions: 14,
              formatValue: (v) => '${v.toStringAsFixed(2)}%',
            ),
            ParameterSliderItem(
              id: 'inf',
              label: 'Expected Inflation %',
              value: _inflationPct,
              min: 0,
              max: 7,
              divisions: 14,
              formatValue: (v) => '${v.toStringAsFixed(1)}%',
            ),
          ],
          onChanged: (id, val) => _update(() {
            if (id == 'age') {
              _currentAge = val.round();
              if (_retirementAge <= _currentAge) {
                _retirementAge = math.min(80, _currentAge + 1);
              }
            } else if (id == 'retAge') {
              _retirementAge = val.round();
              if (_lifeExpectancy < _retirementAge + 10) {
                _lifeExpectancy = math.min(100, _retirementAge + 10);
              }
              if (_ssStartAge < _retirementAge) {
                _ssStartAge = _retirementAge;
              }
            } else if (id == 'lifeExp') {
              _lifeExpectancy = val.round();
            } else if (id == 'inc') {
              _annualIncome = val;
            } else if (id == 'exp') {
              _annualExpenses = val;
            } else if (id == 'swr') {
              _swrPct = val;
            } else if (id == 'inf') {
              _inflationPct = val;
            }
          }),
        );

        final preview = Column(
          children: [
            ScorecardGrid(
              metrics: [
                ScorecardMetric(
                  title: 'Regular FIRE Target',
                  value: _fmtK(fire.regularFireTarget),
                  subtitle: 'At ${_swrPct.toStringAsFixed(2)}% SWR (real)',
                  valueColor: AppColors.accent,
                ),
                ScorecardMetric(
                  title: 'Accumulation / Drawdown',
                  value: '$yrsToRet yrs / $retHorizon yrs',
                  subtitle:
                      'Retire at $_retirementAge · Plan to $_lifeExpectancy',
                ),
                ScorecardMetric(
                  title: 'Lean / Fat FIRE',
                  value:
                      '${_fmtK(fire.leanFireTarget)} / ${_fmtK(fire.fatFireTarget)}',
                  subtitle: '80% / 150% of target spending',
                ),
                ScorecardMetric(
                  title: 'Spending Replacement',
                  value: '${replacementPct.toStringAsFixed(0)}%',
                  subtitle: 'Of current gross income',
                  valueColor: replacementPct <= 75
                      ? AppColors.positive
                      : AppColors.warning,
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
                    Text(
                      'Goal Check',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'To fund ${_fmtK(_annualExpenses)}/yr in today\'s dollars over a $retHorizon-year retirement at a ${_swrPct.toStringAsFixed(2)}% withdrawal rate, your target nest egg is ${_fmtK(fire.regularFireTarget)}. Next, let\'s enter your current savings and contributions.',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );

        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 420, child: inputs),
              const SizedBox(width: 18),
              Expanded(child: preview),
            ],
          );
        }
        return Column(children: [inputs, const SizedBox(height: 16), preview]);
      },
    );
  }

  Widget _buildStep2(
    FireProjectionResult fire,
    int yrsToRet,
    double p10AtRet,
    double p50AtRet,
    double p90AtRet,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 820;
        final inputs = Column(
          children: [
            ParameterSliderGroup(
              title: 'Savings & Returns',
              items: [
                ParameterSliderItem(
                  id: 'sav',
                  label: 'Current Invested Savings',
                  value: _currentSavings,
                  min: 0,
                  max: 2000000,
                  divisions: 80,
                  formatValue: _fmtK,
                ),
                ParameterSliderItem(
                  id: 'mo',
                  label: 'Monthly Contribution',
                  value: _monthlyContribution,
                  min: 0,
                  max: 10000,
                  divisions: 50,
                  formatValue: (v) => '\$${v.toStringAsFixed(0)}/mo',
                ),
                ParameterSliderItem(
                  id: 'ret',
                  label: 'Expected Nominal Return %',
                  value: _nominalReturnPct,
                  min: 3,
                  max: 13,
                  divisions: 20,
                  formatValue: (v) => '${v.toStringAsFixed(1)}%',
                ),
                ParameterSliderItem(
                  id: 'vol',
                  label: 'Annual Volatility %',
                  value: _annualVolPct,
                  min: 4,
                  max: 24,
                  divisions: 20,
                  formatValue: (v) => '${v.toStringAsFixed(0)}%',
                ),
                ParameterSliderItem(
                  id: 'tax',
                  label: 'Annual Tax Drag %',
                  value: _taxDragPct,
                  min: 0,
                  max: 30,
                  divisions: 30,
                  formatValue: (v) => '${v.toStringAsFixed(0)}%',
                ),
              ],
              onChanged: (id, val) => _update(() {
                if (id == 'sav') _currentSavings = val;
                if (id == 'mo') _monthlyContribution = val;
                if (id == 'ret') _nominalReturnPct = val;
                if (id == 'vol') _annualVolPct = val;
                if (id == 'tax') _taxDragPct = val;
              }),
            ),
            const SizedBox(height: 10),
            Card(
              child: SwitchListTile(
                title: const Text(
                  'Fat-Tailed Crash Risk (Student-t)',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Models heavier market drawdowns than normal bell curves.',
                  style: TextStyle(fontSize: 11),
                ),
                value: _fatTails,
                onChanged: (v) => _update(() => _fatTails = v),
              ),
            ),
          ],
        );

        final results = Column(
          children: [
            ScorecardGrid(
              metrics: [
                ScorecardMetric(
                  title: 'Projected at Age $_retirementAge (P50)',
                  value: _fmtK(p50AtRet),
                  subtitle: 'P10: ${_fmtK(p10AtRet)} · P90: ${_fmtK(p90AtRet)}',
                  valueColor: p50AtRet >= fire.regularFireTarget
                      ? AppColors.positive
                      : AppColors.warning,
                ),
                ScorecardMetric(
                  title: 'FI Target Prob. by $_retirementAge',
                  value:
                      '${fire.probReachFiByTargetAgePct.toStringAsFixed(0)}%',
                  subtitle:
                      'Median FI age: ${fire.fiAge.toStringAsFixed(1)} yrs',
                  valueColor: fire.probReachFiByTargetAgePct >= 75
                      ? AppColors.positive
                      : AppColors.warning,
                ),
                ScorecardMetric(
                  title: 'Savings Rate',
                  value: '${fire.savingsRatePct.toStringAsFixed(1)}%',
                  subtitle:
                      '\$${(_monthlyContribution * 12).toStringAsFixed(0)}/yr saved',
                ),
                ScorecardMetric(
                  title: 'Coast FIRE Target',
                  value: _fmtK(fire.coastFireTarget),
                  subtitle: fire.coastFireReached
                      ? 'Reached! Compounding alone suffices'
                      : 'Need ${_fmtK(fire.coastFireTarget - _currentSavings)} more',
                  valueColor: fire.coastFireReached
                      ? AppColors.positive
                      : AppColors.accent,
                ),
              ],
            ),
            const SizedBox(height: 16),
            ChartCard(
              title: 'Accumulation Fan (Real CPI-Adjusted Dollars)',
              infoText: 'P10 / P50 / P90 inflation-adjusted trajectories vs. your FIRE target (Annual Spending / SWR). Focus on conservative lower bands.',
              subtitle: 'P10 / P50 / P90 stochastic paths vs. FIRE target',
              child: MultiSeriesLineChart(
                unitPrefix: r'$',
                unitSuffix: '',
                sortDates: false,
                series: [
                  OverlayLineSeries(
                    label: 'P90 Upside',
                    color: AppColors.positive,
                    dates: fire.ages,
                    values: fire.p90Curve,
                  ),
                  OverlayLineSeries(
                    label: 'P50 Median',
                    color: AppColors.accent,
                    dates: fire.ages,
                    values: fire.portfolioCurve,
                  ),
                  OverlayLineSeries(
                    label: 'P10 Downside',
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
          ],
        );

        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 420, child: inputs),
              const SizedBox(width: 18),
              Expanded(child: results),
            ],
          );
        }
        return Column(children: [inputs, const SizedBox(height: 16), results]);
      },
    );
  }

  Widget _buildStep3(
    DrawdownComparisonResult dd,
    double projectedAtRetP50,
    int retHorizon,
  ) {
    final initWr = projectedAtRetP50 > 0
        ? (_annualExpenses / projectedAtRetP50) * 100.0
        : 0.0;
    final netAfterSs = math.max(0.0, _annualExpenses - _ssAnnual);
    final ssCoveragePct = _annualExpenses > 0
        ? (_ssAnnual / _annualExpenses).clamp(0.0, 1.0) * 100.0
        : 0.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 820;
        final inputs = ParameterSliderGroup(
          title: 'Income & Guardrails',
          items: [
            ParameterSliderItem(
              id: 'ss',
              label: 'Social Security / yr',
              value: _ssAnnual,
              min: 0,
              max: 80000,
              divisions: 40,
              formatValue: _fmtK,
            ),
            ParameterSliderItem(
              id: 'ssAge',
              label: 'SS Start Age',
              value: _ssStartAge.toDouble(),
              min: _retirementAge.toDouble(),
              max: 75,
              divisions: math.max(1, 75 - _retirementAge),
              formatValue: (v) => 'Age ${v.round()}',
            ),
            ParameterSliderItem(
              id: 'hc',
              label: 'Healthcare Shock / yr',
              value: _healthcareShock,
              min: 0,
              max: 40000,
              divisions: 40,
              formatValue: _fmtK,
            ),
            ParameterSliderItem(
              id: 'band',
              label: 'Guardrail Band %',
              value: _guardrailBandPct,
              min: 5,
              max: 35,
              divisions: 12,
              formatValue: (v) => '±${v.toStringAsFixed(0)}%',
            ),
          ],
          onChanged: (id, val) => _update(() {
            if (id == 'ss') _ssAnnual = val;
            if (id == 'ssAge') _ssStartAge = val.round();
            if (id == 'hc') _healthcareShock = val;
            if (id == 'band') _guardrailBandPct = val;
          }),
        );

        final results = Column(
          children: [
            ScorecardGrid(
              metrics: [
                ScorecardMetric(
                  title: 'Starting Nest Egg (P50)',
                  value: _fmtK(projectedAtRetP50),
                  subtitle: 'Projected at age $_retirementAge',
                  valueColor: AppColors.accent,
                ),
                ScorecardMetric(
                  title: 'Initial Gross Withdrawal Rate',
                  value: '${initWr.toStringAsFixed(2)}%',
                  subtitle: '${_fmtK(_annualExpenses)}/yr spending',
                  valueColor: initWr <= _swrPct + 0.5
                      ? AppColors.positive
                      : AppColors.warning,
                ),
                ScorecardMetric(
                  title: 'Net Drawdown After SS',
                  value: '${_fmtK(netAfterSs)}/yr',
                  subtitle:
                      'SS covers ${ssCoveragePct.toStringAsFixed(0)}% once active',
                ),
                ScorecardMetric(
                  title: 'Guardrail Rules',
                  value: '±${_guardrailBandPct.toStringAsFixed(0)}% band',
                  subtitle: _s.tipsFloorAnnual > 0
                      ? 'TIPS floor: ${_fmtK(_s.tipsFloorAnnual)}/yr (${_s.tipsFloorYears}y)'
                      : 'Cuts/raises 10% when WR breaches band',
                ),
              ],
            ),
            const SizedBox(height: 16),
            ChartCard(
              title: 'Annual Portfolio Drawdown vs. Social Security Bridge',
              infoText: 'Illustrates extra portfolio withdrawals required during the bridge years before delayed Social Security benefits begin.',
              subtitle:
                  '$retHorizon-year retirement cash-flow schedule (real dollars)',
              child: MultiSeriesLineChart(
                unitPrefix: r'$',
                unitSuffix: '',
                sortDates: false,
                series: [
                  OverlayLineSeries(
                    label: 'Net Portfolio Draw',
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
          ],
        );

        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 420, child: inputs),
              const SizedBox(width: 18),
              Expanded(child: results),
            ],
          );
        }
        return Column(children: [inputs, const SizedBox(height: 16), results]);
      },
    );
  }

  Widget _buildStep4(
    FireProjectionResult fire,
    DrawdownComparisonResult dd,
    LifetimeTrajectoryResult lifetime,
    double projectedAtRetP50,
    int retHorizon,
  ) {
    final onTrack =
        dd.guardrailSurvivalPct >= 85 && fire.probReachFiByTargetAgePct >= 75;
    final needsAdj = !onTrack && dd.guardrailSurvivalPct >= 65;

    final verdictColor = onTrack
        ? AppColors.positive
        : needsAdj
        ? AppColors.warning
        : AppColors.negative;
    final verdictLabel = onTrack
        ? 'On Track'
        : needsAdj
        ? 'Needs Adjustment'
        : 'At Risk';
    final verdictSummary = onTrack
        ? 'Your plan achieves ${dd.guardrailSurvivalPct.toStringAsFixed(0)}% survival with dynamic guardrails over $retHorizon years and ${fire.probReachFiByTargetAgePct.toStringAsFixed(0)}% probability of reaching FI by age $_retirementAge.'
        : 'Guardrail survival is ${dd.guardrailSurvivalPct.toStringAsFixed(0)}% and FI probability by $_retirementAge is ${fire.probReachFiByTargetAgePct.toStringAsFixed(0)}%. Try one of the quick levers below to strengthen your plan.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: verdictColor.withValues(alpha: 0.6)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: verdictColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        verdictLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: verdictColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Projected Nest Egg: ${_fmtK(projectedAtRetP50)} at Age $_retirementAge',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  verdictSummary,
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.schedule, size: 16),
                      label: const Text('+2 yrs Retirement Age'),
                      onPressed: () => _update(() {
                        _retirementAge = math.min(80, _retirementAge + 2);
                        if (_ssStartAge < _retirementAge) {
                          _ssStartAge = _retirementAge;
                        }
                      }),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.savings_outlined, size: 16),
                      label: const Text('+\$500/mo Savings'),
                      onPressed: () => _update(() {
                        _monthlyContribution = math.min(
                          10000,
                          _monthlyContribution + 500,
                        );
                      }),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.trending_down, size: 16),
                      label: const Text('-10% Retirement Spending'),
                      onPressed: () => _update(() {
                        _annualExpenses = math.max(
                          25000,
                          _annualExpenses * 0.90,
                        );
                      }),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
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
            ),
            ScorecardMetric(
              title: 'Historical Bear Stress',
              value: dd.crashDepletionYear == -1
                  ? 'Survives ${retHorizon}Y'
                  : 'Depletes Yr ${dd.crashDepletionYear}',
              subtitle: '2000-style 3-year bear at start',
              valueColor: dd.crashDepletionYear == -1
                  ? AppColors.positive
                  : AppColors.negative,
            ),
            ScorecardMetric(
              title: 'Avg Guardrail Adjustments',
              value:
                  '${dd.avgGuardrailCuts.toStringAsFixed(1)} cuts / ${dd.avgGuardrailRaises.toStringAsFixed(1)} raises',
              subtitle: 'Over $retHorizon-year horizon',
            ),
          ],
        ),
        const SizedBox(height: 16),
        CustomizableDashboardGrid(
          storageKey: 'retirement_guided_summary',
          items: [
            DashboardItem(
              id: 'rg_lifetime_chart',
              title: 'Lifetime Portfolio Trajectory',
              defaultFullWidth: true,
              defaultRows: 10,
              preferredAspectRatio: 2.5,
              child: ChartCard(
                title:
                    'Lifetime Portfolio Trajectory (Age $_currentAge → Age $_lifeExpectancy)',
                infoText: 'Combines accumulation growth up to retirement with annual drawdown afterward. Watch whether lower percentiles survive full life expectancy.',
                subtitle:
                    'Growth up to Age $_retirementAge followed by annual retirement drawdown (Peak P50: ${_fmtK(lifetime.peakWealthP50)} at Age ${lifetime.peakAge})',
                child: MultiSeriesLineChart(
                  unitPrefix: r'$',
                  unitSuffix: '',
                  sortDates: false,
                  series: [
                    OverlayLineSeries(
                      label: 'P90 Upside',
                      color: AppColors.positive,
                      dates: lifetime.ages,
                      values: lifetime.p90Curve,
                    ),
                    OverlayLineSeries(
                      label: 'Guardrail P50',
                      color: AppColors.accent,
                      dates: lifetime.ages,
                      values: lifetime.guardrailP50Curve,
                    ),
                    OverlayLineSeries(
                      label: 'Fixed Spending P50',
                      color: AppColors.warning,
                      dates: lifetime.ages,
                      values: lifetime.p50Curve,
                    ),
                    OverlayLineSeries(
                      label: 'P10 Downside',
                      color: AppColors.negative,
                      dates: lifetime.ages,
                      values: lifetime.p10Curve,
                    ),
                  ],
                ),
              ),
            ),
            DashboardItem(
              id: 'rg_drawdown_chart',
              title: 'Retirement Drawdown Stress Test',
              defaultSpan: 7,
              defaultRows: 10,
              preferredAspectRatio: 1.9,
              child: ChartCard(
                title: 'Retirement Drawdown Stress Test (Real Dollars)',
                subtitle: 'P10/P50/P90 Fixed Spending vs. Guardrail P50 & 2000-Style Bear Crash',
                child: MultiSeriesLineChart(
                  unitPrefix: r'$',
                  unitSuffix: '',
                  sortDates: false,
                  series: [
                    OverlayLineSeries(
                      label: 'P90 Upside',
                      color: AppColors.positive,
                      dates: dd.years,
                      values: dd.p90Path,
                    ),
                    OverlayLineSeries(
                      label: 'Guardrail P50',
                      color: AppColors.accent,
                      dates: dd.years,
                      values: dd.guardrailPath,
                    ),
                    OverlayLineSeries(
                      label: 'Fixed Base P50',
                      color: AppColors.warning,
                      dates: dd.years,
                      values: dd.basePath,
                    ),
                    OverlayLineSeries(
                      label: 'Crash Stress',
                      color: AppColors.negative,
                      dates: dd.years,
                      values: dd.crashStressPath,
                    ),
                  ],
                ),
              ),
            ),
            DashboardItem(
              id: 'rg_swr_matrix',
              title: 'SWR Sensitivity Matrix',
              defaultSpan: 5,
              defaultRows: 9,
              canAutoFit: true,
              child: AnalyticsTableCard(
                title: 'Safe Withdrawal Rate Sensitivity Matrix',
                columns: const [
                  DataColumn(label: Text('Initial SWR'), numeric: true),
                  DataColumn(label: Text('20-Yr Survival'), numeric: true),
                  DataColumn(label: Text('30-Yr Survival'), numeric: true),
                  DataColumn(label: Text('40-Yr Survival'), numeric: true),
                ],
                rows: dd.swrMatrix
                    .map(
                      (r) => DataRow(
                        cells: [
                          DataCell(
                            Text(
                              '${r.swrPct.toStringAsFixed(1)}%',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          DataCell(Text('${r.surv20YrPct.toStringAsFixed(0)}%')),
                          DataCell(Text('${r.surv30YrPct.toStringAsFixed(0)}%')),
                          DataCell(Text('${r.surv40YrPct.toStringAsFixed(0)}%')),
                        ],
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildNavFooter() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        OutlinedButton.icon(
          onPressed: _step > 0 ? () => _update(() => _step--) : null,
          icon: const Icon(Icons.arrow_back, size: 16),
          label: const Text('Previous'),
        ),
        if (_step < _stepTitles.length - 1)
          FilledButton.icon(
            onPressed: () => _update(() => _step++),
            icon: const Icon(Icons.arrow_forward, size: 16),
            label: Text('Next: ${_stepTitles[_step + 1]}'),
          )
        else
          FilledButton.tonalIcon(
            onPressed: () => _update(() => _step = 0),
            icon: const Icon(Icons.restart_alt, size: 16),
            label: const Text('Review From Step 1'),
          ),
      ],
    );
  }
}

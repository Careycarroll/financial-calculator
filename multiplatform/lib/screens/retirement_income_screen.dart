import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/dynamic_withdrawal_engine.dart';
import '../engine/social_security_engine.dart';
import '../engine/tips_ladder_engine.dart';
import '../models/tool_io_envelope.dart';
import '../services/retirement_plan_store.dart';
import '../theme/app_theme.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/factor_charts.dart';
import '../widgets/studio_templates.dart';
import '../widgets/tool_json_io_dialog.dart';

/// Studio for Social Security claiming optimization (single/married, ages 62–70)
/// and cash-flow-matched real-dollar TIPS bond ladders (#300).
class RetirementIncomeScreen extends StatefulWidget {
  const RetirementIncomeScreen({super.key});

  @override
  State<RetirementIncomeScreen> createState() => _RetirementIncomeScreenState();
}

class _RetirementIncomeScreenState extends State<RetirementIncomeScreen> {
  int _tab = 0; // 0 = Social Security, 1 = TIPS Ladder

  // Social Security parameters
  SocialSecurityFilingMode _mode = SocialSecurityFilingMode.married;
  int _primaryAge = 60;
  double _primaryPia = 3200;
  int _primaryFra = 67;
  MortalityTable _primaryMortality = MortalityTable.male;
  int _spouseAge = 58;
  double _spousePia = 1800;
  int _spouseFra = 67;
  MortalityTable _spouseMortality = MortalityTable.female;
  double _realDiscountPct = 2.0;
  int _horizonAge = 90;
  int _selectedPrimaryClaim = 70;
  int _selectedSpouseClaim = 67;

  // TIPS Ladder parameters
  double _targetRealSpend = 72000;
  int _ladderYears = 15;
  int _startYearOffset = 1;
  double _flatRealYieldPct = 2.0;
  double _couponRatePct = 1.25;
  double _expenseRatioBps = 0;
  double _portfolioBalance = 900000;
  bool _offsetWithSs = true;

  String _fmtDollar(double v) => v.abs() >= 1e6
      ? '\$${(v / 1e6).toStringAsFixed(2)}M'
      : '\$${v.toStringAsFixed(0)}';

  String _fmtK(double v) => v.abs() >= 1e6
      ? '\$${(v / 1e6).toStringAsFixed(2)}M'
      : '\$${(v / 1000).toStringAsFixed(1)}k';

  void _applyToRetirementPlan(
    SocialSecurityClaimSchedule selectedSs,
    TipsLadderResult tips,
  ) {
    final store = RetirementPlanStore.instance;
    store.ssAnnual = selectedSs.combinedAnnualWhenBothClaimed;
    store.ssStartAge = selectedSs.primaryClaimAge;
    store.tipsFloorAnnual = _targetRealSpend;
    store.tipsFloorYears = _ladderYears;
    store.save();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Applied ${selectedSs.strategyLabel} (${_fmtDollar(store.ssAnnual)}/yr) and $_ladderYears-yr TIPS floor (${_fmtDollar(_targetRealSpend)}/yr) to Retirement Plan.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = SocialSecurityPersonInput(
      currentAge: _primaryAge,
      monthlyPiaAtFra: _primaryPia,
      fraAge: _primaryFra,
      mortalityTable: _primaryMortality,
    );
    final spouse = _mode == SocialSecurityFilingMode.married
        ? SocialSecurityPersonInput(
            currentAge: _spouseAge,
            monthlyPiaAtFra: _spousePia,
            fraAge: _spouseFra,
            mortalityTable: _spouseMortality,
          )
        : null;

    final ssResult = compareSocialSecurityStrategies(
      primary: primary,
      spouse: spouse,
      realDiscountRate: _realDiscountPct / 100.0,
      horizonAge: math.max(_horizonAge, _primaryAge + 5),
      maxAge: 100,
    );

    final selectedSs = ssResult.schedules.firstWhere(
      (s) =>
          s.primaryClaimAge == _selectedPrimaryClaim &&
          (_mode == SocialSecurityFilingMode.single ||
              s.spouseClaimAge == _selectedSpouseClaim),
      orElse: () => ssResult.optimalPvSchedule,
    );

    final ssOffsetMap = _offsetWithSs
        ? ssResult.annualBenefitMapFor(
            selectedSs,
            startPrimaryAge: math.max(_primaryAge, 62),
          )
        : const <int, double>{};

    final tipsOffsetForLadder = <int, double>{
      for (int i = 0; i < _ladderYears; i++)
        _startYearOffset + i: ssOffsetMap[i] ?? 0.0,
    };

    final tipsResult = buildTipsLadder(
      targetAnnualRealSpend: _targetRealSpend,
      ladderYears: _ladderYears,
      startYear: DateTime.now().year,
      startYearOffset: _startYearOffset,
      annualOffsetByYear: _offsetWithSs ? tipsOffsetForLadder : const {},
      flatRealYieldPct: _flatRealYieldPct,
      couponRatePct: _couponRatePct,
      expenseRatioBps: _expenseRatioBps,
      portfolioBalance: _portfolioBalance,
    );

    final activeToolId = _tab == 0 ? 'social_security' : 'tips_ladder';
    final jsonIo = ToolJsonIoButton(
      toolId: activeToolId,
      buildExportEnvelope: () => _tab == 0
          ? ToolIoEnvelope.now(
              tool: 'social_security',
              inputs: {
                'mode': _mode.name,
                'primaryCurrentAge': _primaryAge,
                'primaryMonthlyPia': _primaryPia,
                'primaryFraAge': _primaryFra,
                'primaryMortality': _primaryMortality.name,
                'spouseCurrentAge': _spouseAge,
                'spouseMonthlyPia': _spousePia,
                'spouseFraAge': _spouseFra,
                'spouseMortality': _spouseMortality.name,
                'realDiscountRatePct': _realDiscountPct,
                'horizonAge': _horizonAge,
                'maxAge': 100,
              },
              outputs: ssResult.toJson(),
            )
          : ToolIoEnvelope.now(
              tool: 'tips_ladder',
              inputs: {
                'targetAnnualRealSpend': _targetRealSpend,
                'ladderYears': _ladderYears,
                'startYear': DateTime.now().year,
                'startYearOffset': _startYearOffset,
                'flatRealYieldPct': _flatRealYieldPct,
                'couponRatePct': _couponRatePct,
                'expenseRatioBps': _expenseRatioBps,
                'portfolioBalance': _portfolioBalance,
                if (_offsetWithSs)
                  'annualOffsetByYear': {
                    for (final e in tipsOffsetForLadder.entries)
                      '${e.key}': e.value,
                  },
              },
              outputs: tipsResult.toJson(),
            ),
      onImportEnvelope: (env) {
        final inp = env.inputs;
        setState(() {
          if (env.tool == 'social_security') {
            _tab = 0;
            _mode = inp['mode'] == 'single'
                ? SocialSecurityFilingMode.single
                : SocialSecurityFilingMode.married;
            _primaryAge = ((inp['primaryCurrentAge'] as num?)?.toInt() ?? _primaryAge)
                .clamp(18, 90);
            _primaryPia = ((inp['primaryMonthlyPia'] as num?)?.toDouble() ?? _primaryPia)
                .clamp(0.0, 10000.0);
            _primaryFra = ((inp['primaryFraAge'] as num?)?.toInt() ?? _primaryFra)
                .clamp(65, 67);
            _spouseAge = ((inp['spouseCurrentAge'] as num?)?.toInt() ?? _spouseAge)
                .clamp(18, 90);
            _spousePia = ((inp['spouseMonthlyPia'] as num?)?.toDouble() ?? _spousePia)
                .clamp(0.0, 10000.0);
            _spouseFra = ((inp['spouseFraAge'] as num?)?.toInt() ?? _spouseFra)
                .clamp(65, 67);
            _realDiscountPct =
                ((inp['realDiscountRatePct'] as num?)?.toDouble() ?? _realDiscountPct)
                    .clamp(-2.0, 8.0);
            _horizonAge = ((inp['horizonAge'] as num?)?.toInt() ?? _horizonAge)
                .clamp(70, 100);
          } else if (env.tool == 'tips_ladder') {
            _tab = 1;
            _targetRealSpend =
                ((inp['targetAnnualRealSpend'] as num?)?.toDouble() ?? _targetRealSpend)
                    .clamp(0.0, 500000.0);
            _ladderYears = ((inp['ladderYears'] as num?)?.toInt() ?? _ladderYears)
                .clamp(1, 35);
            _startYearOffset =
                ((inp['startYearOffset'] as num?)?.toInt() ?? _startYearOffset)
                    .clamp(1, 20);
            _flatRealYieldPct =
                ((inp['flatRealYieldPct'] as num?)?.toDouble() ?? _flatRealYieldPct)
                    .clamp(-1.0, 6.0);
            _couponRatePct =
                ((inp['couponRatePct'] as num?)?.toDouble() ?? _couponRatePct)
                    .clamp(0.0, 5.0);
            _expenseRatioBps =
                ((inp['expenseRatioBps'] as num?)?.toDouble() ?? _expenseRatioBps)
                    .clamp(0.0, 100.0);
            _portfolioBalance =
                ((inp['portfolioBalance'] as num?)?.toDouble() ?? _portfolioBalance)
                    .clamp(0.0, 10000000.0);
          }
        });
      },
    );

    final exportButton = ExportMenuButton(
      buildPayload: () => _tab == 0
          ? ExportPayload(
              baseFileName: 'social_security_claiming',
              csvHeaders: const [
                'Primary Age',
                'Spouse Age',
                'Annual Combined',
                'Survivor Benefit',
                'PV Lifetime Real',
                'Expected Lifetime Real',
                'Break-Even vs 62',
              ],
              csvRows: [
                for (final s in ssResult.schedules)
                  [
                    '${s.primaryClaimAge}',
                    s.spouseClaimAge?.toString() ?? '-',
                    s.combinedAnnualWhenBothClaimed.toStringAsFixed(0),
                    s.survivorAnnualIfPrimaryDies?.toStringAsFixed(0) ?? '-',
                    s.expectedPvLifetimeReal.toStringAsFixed(0),
                    s.expectedLifetimeReal.toStringAsFixed(0),
                    s.breakEvenAgeVs62?.toString() ?? '-',
                  ],
              ],
              jsonPayload: ssResult.toJson(),
            )
          : ExportPayload(
              baseFileName: 'tips_ladder',
              csvHeaders: const [
                'Year',
                'Maturity',
                'Target Real',
                'SS Offset',
                'Net Gap',
                'Coupons From Longer',
                'Par Needed',
                'Real Cost',
                'Mod Duration',
              ],
              csvRows: [
                for (final r in tipsResult.rungs)
                  [
                    '${r.yearOffset}',
                    '${r.maturityYear}',
                    r.grossTargetReal.toStringAsFixed(0),
                    r.incomeOffsetReal.toStringAsFixed(0),
                    r.netGapReal.toStringAsFixed(0),
                    r.couponIncomeInYear.toStringAsFixed(0),
                    r.parNeeded.toStringAsFixed(0),
                    r.estimatedRealCost.toStringAsFixed(0),
                    r.modifiedDurationYears.toStringAsFixed(2),
                  ],
              ],
              jsonPayload: tipsResult.toJson(),
            ),
    );

    return StudioScaffold(
      title: 'Social Security & TIPS Ladder',
      subtitle:
          'Coordinate claiming ages 62–70 with spousal/survivor mortality weighting and build a real-dollar TIPS income floor.',
      guideId: _tab == 0 ? 'social_security' : 'tips_ladder',
      jsonIoButton: jsonIo,
      exportButton: exportButton,
      sidebar: _buildSidebar(selectedSs, tipsResult),
      sections: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(
                  value: 0,
                  label: Text('Social Security'),
                  icon: Icon(Icons.account_balance_outlined, size: 16),
                ),
                ButtonSegment(
                  value: 1,
                  label: Text('TIPS Ladder'),
                  icon: Icon(Icons.stacked_bar_chart, size: 16),
                ),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
            FilledButton.tonalIcon(
              onPressed: () => _applyToRetirementPlan(selectedSs, tipsResult),
              icon: const Icon(Icons.sync_alt, size: 16),
              label: const Text('Apply to Retirement Plan'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_tab == 0)
          ..._buildSocialSecuritySections(ssResult, selectedSs)
        else
          ..._buildTipsSections(tipsResult, selectedSs),
      ],
    );
  }

  Widget _buildSidebar(
    SocialSecurityClaimSchedule selectedSs,
    TipsLadderResult tipsResult,
  ) {
    if (_tab == 0) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<SocialSecurityFilingMode>(
            segments: const [
              ButtonSegment(
                value: SocialSecurityFilingMode.single,
                label: Text('Single'),
              ),
              ButtonSegment(
                value: SocialSecurityFilingMode.married,
                label: Text('Married'),
              ),
            ],
            selected: {_mode},
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
          const SizedBox(height: 12),
          ParameterSliderGroup(
            title: 'Primary Earner',
            items: [
              ParameterSliderItem(
                id: 'pAge',
                label: 'Current Age',
                value: _primaryAge.toDouble(),
                min: 30,
                max: 70,
                divisions: 40,
                formatValue: (v) => '${v.round()}',
              ),
              ParameterSliderItem(
                id: 'pPia',
                label: 'Monthly PIA (FRA)',
                value: _primaryPia,
                min: 500,
                max: 5500,
                divisions: 50,
                formatValue: (v) => '\$${v.toStringAsFixed(0)}',
              ),
              ParameterSliderItem(
                id: 'pClaim',
                label: 'Inspect Claim Age',
                value: _selectedPrimaryClaim.toDouble(),
                min: 62,
                max: 70,
                divisions: 8,
                formatValue: (v) => 'Age ${v.round()}',
              ),
            ],
            onChanged: (id, val) => setState(() {
              if (id == 'pAge') _primaryAge = val.round();
              if (id == 'pPia') _primaryPia = val;
              if (id == 'pClaim') _selectedPrimaryClaim = val.round();
            }),
          ),
          if (_mode == SocialSecurityFilingMode.married) ...[
            const SizedBox(height: 10),
            ParameterSliderGroup(
              title: 'Spouse',
              items: [
                ParameterSliderItem(
                  id: 'sAge',
                  label: 'Current Age',
                  value: _spouseAge.toDouble(),
                  min: 30,
                  max: 70,
                  divisions: 40,
                  formatValue: (v) => '${v.round()}',
                ),
                ParameterSliderItem(
                  id: 'sPia',
                  label: 'Monthly PIA (FRA)',
                  value: _spousePia,
                  min: 0,
                  max: 5500,
                  divisions: 55,
                  formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                ),
                ParameterSliderItem(
                  id: 'sClaim',
                  label: 'Inspect Claim Age',
                  value: _selectedSpouseClaim.toDouble(),
                  min: 62,
                  max: 70,
                  divisions: 8,
                  formatValue: (v) => 'Age ${v.round()}',
                ),
              ],
              onChanged: (id, val) => setState(() {
                if (id == 'sAge') _spouseAge = val.round();
                if (id == 'sPia') _spousePia = val;
                if (id == 'sClaim') _selectedSpouseClaim = val.round();
              }),
            ),
          ],
          const SizedBox(height: 10),
          ParameterSliderGroup(
            title: 'Valuation & Longevity',
            items: [
              ParameterSliderItem(
                id: 'disc',
                label: 'Real Discount Rate',
                value: _realDiscountPct,
                min: 0.0,
                max: 5.0,
                divisions: 20,
                formatValue: (v) => '${v.toStringAsFixed(2)}%',
              ),
              ParameterSliderItem(
                id: 'hor',
                label: 'Break-Even Horizon',
                value: _horizonAge.toDouble(),
                min: 75,
                max: 100,
                divisions: 25,
                formatValue: (v) => 'Age ${v.round()}',
              ),
            ],
            onChanged: (id, val) => setState(() {
              if (id == 'disc') _realDiscountPct = val;
              if (id == 'hor') _horizonAge = val.round();
            }),
          ),
          const SizedBox(height: 10),
          _buildMortalityDropdown(
            label: 'Primary Mortality',
            value: _primaryMortality,
            onChanged: (v) => setState(() => _primaryMortality = v),
          ),
          if (_mode == SocialSecurityFilingMode.married) ...[
            const SizedBox(height: 8),
            _buildMortalityDropdown(
              label: 'Spouse Mortality',
              value: _spouseMortality,
              onChanged: (v) => setState(() => _spouseMortality = v),
            ),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ParameterSliderGroup(
          title: 'TIPS Ladder Target',
          items: [
            ParameterSliderItem(
              id: 'spend',
              label: 'Annual Real Floor',
              value: _targetRealSpend,
              min: 10000,
              max: 250000,
              divisions: 48,
              formatValue: _fmtK,
            ),
            ParameterSliderItem(
              id: 'yrs',
              label: 'Ladder Length',
              value: _ladderYears.toDouble(),
              min: 3,
              max: 30,
              divisions: 27,
              formatValue: (v) => '${v.round()} yrs',
            ),
            ParameterSliderItem(
              id: 'off',
              label: 'First Maturity Offset',
              value: _startYearOffset.toDouble(),
              min: 1,
              max: 15,
              divisions: 14,
              formatValue: (v) => '+${v.round()} yr',
            ),
            ParameterSliderItem(
              id: 'yld',
              label: 'Flat Real Yield',
              value: _flatRealYieldPct,
              min: -0.5,
              max: 4.5,
              divisions: 20,
              formatValue: (v) => '${v.toStringAsFixed(2)}%',
            ),
            ParameterSliderItem(
              id: 'cpn',
              label: 'Coupon Rate',
              value: _couponRatePct,
              min: 0.0,
              max: 4.0,
              divisions: 16,
              formatValue: (v) => '${v.toStringAsFixed(2)}%',
            ),
            ParameterSliderItem(
              id: 'fee',
              label: 'Fund Fee (bps)',
              value: _expenseRatioBps,
              min: 0,
              max: 50,
              divisions: 10,
              formatValue: (v) => '${v.round()} bps',
            ),
            ParameterSliderItem(
              id: 'port',
              label: 'Available Portfolio',
              value: _portfolioBalance,
              min: 0,
              max: 3000000,
              divisions: 60,
              formatValue: _fmtK,
            ),
          ],
          onChanged: (id, val) => setState(() {
            if (id == 'spend') _targetRealSpend = val;
            if (id == 'yrs') _ladderYears = val.round();
            if (id == 'off') _startYearOffset = val.round();
            if (id == 'yld') _flatRealYieldPct = val;
            if (id == 'cpn') _couponRatePct = val;
            if (id == 'fee') _expenseRatioBps = val;
            if (id == 'port') _portfolioBalance = val;
          }),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text(
            'Offset floor with selected SS',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            'Uses ${selectedSs.strategyLabel} (${_fmtDollar(selectedSs.combinedAnnualWhenBothClaimed)}/yr)',
            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          value: _offsetWithSs,
          onChanged: (v) => setState(() => _offsetWithSs = v),
        ),
        if (tipsResult.fundingRatio != null)
          Text(
            'Remaining portfolio after ladder: ${_fmtDollar(tipsResult.remainingPortfolioAfterLadder ?? 0)}',
            style: TextStyle(
              fontSize: 11.5,
              color: (tipsResult.remainingPortfolioAfterLadder ?? 0) >= 0
                  ? AppColors.positive
                  : AppColors.warning,
              fontWeight: FontWeight.w600,
            ),
          ),
      ],
    );
  }

  Widget _buildMortalityDropdown({
    required String label,
    required MortalityTable value,
    required ValueChanged<MortalityTable> onChanged,
  }) {
    final options = [
      MortalityTable.male,
      MortalityTable.female,
      MortalityTable.unisex,
    ];
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<MortalityTable>(
          value: value,
          isDense: true,
          isExpanded: true,
          items: [
            for (final t in options)
              DropdownMenuItem(value: t, child: Text(t.label, style: const TextStyle(fontSize: 12.5))),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }

  List<Widget> _buildSocialSecuritySections(
    SocialSecurityComparisonResult res,
    SocialSecurityClaimSchedule selected,
  ) {
    final opt = res.optimalPvSchedule;
    final b62 = res.age62Baseline;
    final b67 = res.age67Baseline;
    final pvGainVs62 = opt.expectedPvLifetimeReal - b62.expectedPvLifetimeReal;

    final chartDates = [
      for (final cf in selected.cashFlows) '${cf.primaryAge}',
    ];
    final base62Cum = _cumulativeByAge(b62.cashFlows, chartDates);
    final base67Cum = _cumulativeByAge(b67.cashFlows, chartDates);
    final optCum = _cumulativeByAge(opt.cashFlows, chartDates);

    final topRows = List<SocialSecurityClaimSchedule>.from(res.schedules)
      ..sort((a, b) => b.expectedPvLifetimeReal.compareTo(a.expectedPvLifetimeReal));

    return [
      ScorecardGrid(
        metrics: [
          ScorecardMetric(
            title: 'Optimal PV Strategy',
            value: opt.strategyLabel,
            subtitle: '${_fmtDollar(opt.expectedPvLifetimeReal)} real PV',
            valueColor: AppColors.accent,
          ),
          ScorecardMetric(
            title: 'PV Gain vs. Age 62',
            value: '${pvGainVs62 >= 0 ? '+' : ''}${_fmtDollar(pvGainVs62)}',
            subtitle: '${_realDiscountPct.toStringAsFixed(2)}% real discount rate',
            valueColor: pvGainVs62 >= 0 ? AppColors.positive : AppColors.warning,
          ),
          ScorecardMetric(
            title: 'Selected Annual Benefit',
            value: _fmtDollar(selected.combinedAnnualWhenBothClaimed),
            subtitle: selected.strategyLabel,
          ),
          ScorecardMetric(
            title: selected.survivorAnnualIfPrimaryDies != null
                ? 'Survivor Protection'
                : 'Break-Even vs. 62',
            value: selected.survivorAnnualIfPrimaryDies != null
                ? '${_fmtDollar(selected.survivorAnnualIfPrimaryDies!)}/yr'
                : (selected.breakEvenAgeVs62 != null
                    ? 'Age ${selected.breakEvenAgeVs62}'
                    : '—'),
            subtitle: selected.survivorAnnualIfPrimaryDies != null
                ? 'Max household benefit to survivor'
                : 'Undiscounted cumulative crossover',
          ),
        ],
      ),
      const SizedBox(height: 16),
      ChartCard(
        title: 'Cumulative Real Benefits (Alive Horizon): 62 vs. 67 vs. Optimal',
        subtitle: 'Undiscounted real dollars assuming survival at each age',
        child: MultiSeriesLineChart(
          storageId: 'ss_cum_benefits',
          unitPrefix: r'$',
          unitSuffix: '',
          sortDates: false,
          series: [
            OverlayLineSeries(
              label: 'Claim 62',
              color: AppColors.warning,
              dates: chartDates,
              values: base62Cum,
            ),
            OverlayLineSeries(
              label: 'Claim 67 (FRA)',
              color: AppColors.textSecondary,
              dates: chartDates,
              values: base67Cum,
            ),
            OverlayLineSeries(
              label: 'Optimal (${opt.strategyLabel})',
              color: AppColors.positive,
              dates: chartDates,
              values: optCum,
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _mode == SocialSecurityFilingMode.married
                    ? 'Top 12 Married Claiming Pairs (Ranked by Mortality-Weighted PV)'
                    : 'Claiming Ages 62–70 Comparison (Mortality-Weighted)',
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowHeight: 34,
                  dataRowMinHeight: 30,
                  dataRowMaxHeight: 36,
                  columns: const [
                    DataColumn(label: Text('Strategy')),
                    DataColumn(label: Text('Annual / yr'), numeric: true),
                    DataColumn(label: Text('Spousal Top-Up'), numeric: true),
                    DataColumn(label: Text('Survivor / yr'), numeric: true),
                    DataColumn(label: Text('Expected Real'), numeric: true),
                    DataColumn(label: Text('PV Real'), numeric: true),
                    DataColumn(label: Text('BE vs 62'), numeric: true),
                  ],
                  rows: [
                    for (final s in topRows.take(_mode == SocialSecurityFilingMode.married ? 12 : 9))
                      DataRow(
                        selected: s.primaryClaimAge == selected.primaryClaimAge &&
                            s.spouseClaimAge == selected.spouseClaimAge,
                        onSelectChanged: (_) => setState(() {
                          _selectedPrimaryClaim = s.primaryClaimAge;
                          if (s.spouseClaimAge != null) {
                            _selectedSpouseClaim = s.spouseClaimAge!;
                          }
                        }),
                        cells: [
                          DataCell(Text(s.strategyLabel)),
                          DataCell(Text(_fmtDollar(s.combinedAnnualWhenBothClaimed))),
                          DataCell(Text(_fmtDollar(s.spousalTopUpAnnual))),
                          DataCell(
                            Text(
                              s.survivorAnnualIfPrimaryDies != null
                                  ? _fmtDollar(s.survivorAnnualIfPrimaryDies!)
                                  : '—',
                            ),
                          ),
                          DataCell(Text(_fmtDollar(s.expectedLifetimeReal))),
                          DataCell(Text(_fmtDollar(s.expectedPvLifetimeReal))),
                          DataCell(
                            Text(
                              s.breakEvenAgeVs62 != null
                                  ? 'Age ${s.breakEvenAgeVs62}'
                                  : '—',
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ];
  }

  List<double> _cumulativeByAge(
    List<SocialSecurityYearCashFlow> flows,
    List<String> ages,
  ) {
    final map = {for (final f in flows) '${f.primaryAge}': f.fullAliveAnnualBenefit};
    final out = <double>[];
    double acc = 0.0;
    for (final a in ages) {
      acc += map[a] ?? 0.0;
      out.add(acc);
    }
    return out;
  }

  List<Widget> _buildTipsSections(
    TipsLadderResult res,
    SocialSecurityClaimSchedule selectedSs,
  ) {
    final funding = res.fundingRatio;
    final rem = res.remainingPortfolioAfterLadder ?? 0;

    return [
      ScorecardGrid(
        metrics: [
          ScorecardMetric(
            title: 'Total Real Cost',
            value: _fmtDollar(res.totalRealCost),
            subtitle: 'Par needed: ${_fmtDollar(res.totalParNeeded)}',
            valueColor: AppColors.accent,
          ),
          ScorecardMetric(
            title: 'Weighted Real Yield',
            value: '${(res.weightedAvgRealYieldDecimal * 100).toStringAsFixed(2)}%',
            subtitle: 'Net of ${_expenseRatioBps.round()} bps fee',
          ),
          ScorecardMetric(
            title: 'Ladder Duration',
            value: '${res.portfolioDurationYears.toStringAsFixed(2)} yrs',
            subtitle: '${res.rungs.length} annual rungs',
          ),
          ScorecardMetric(
            title: 'Funding Status',
            value: funding != null ? '${(funding * 100).toStringAsFixed(0)}%' : '—',
            subtitle: rem >= 0
                ? 'Surplus: ${_fmtDollar(rem)}'
                : 'Shortfall: ${_fmtDollar(rem.abs())}',
            valueColor: rem >= 0 ? AppColors.positive : AppColors.warning,
          ),
        ],
      ),
      const SizedBox(height: 16),
      ChartCard(
        title: 'Annual Spending Floor vs. Social Security Offset & TIPS Par',
        subtitle: _offsetWithSs
            ? 'Offset by ${selectedSs.strategyLabel}'
            : 'Un-offset full TIPS real floor',
        child: MultiSeriesLineChart(
          storageId: 'tips_ladder_profile',
          unitPrefix: r'$',
          unitSuffix: '',
          sortDates: false,
          series: [
            OverlayLineSeries(
              label: 'Target Floor',
              color: AppColors.accent,
              dates: [for (final r in res.rungs) '${r.maturityYear}'],
              values: [for (final r in res.rungs) r.grossTargetReal],
            ),
            OverlayLineSeries(
              label: 'Net Gap After SS',
              color: AppColors.warning,
              dates: [for (final r in res.rungs) '${r.maturityYear}'],
              values: [for (final r in res.rungs) r.netGapReal],
            ),
            OverlayLineSeries(
              label: 'Rung Real Cost',
              color: AppColors.positive,
              dates: [for (final r in res.rungs) '${r.maturityYear}'],
              values: [for (final r in res.rungs) r.estimatedRealCost],
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Annual Rung Schedule (Backward-Induction Cash-Flow Match)',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowHeight: 34,
                  dataRowMinHeight: 30,
                  dataRowMaxHeight: 36,
                  columns: const [
                    DataColumn(label: Text('Maturity')),
                    DataColumn(label: Text('Target'), numeric: true),
                    DataColumn(label: Text('SS Offset'), numeric: true),
                    DataColumn(label: Text('Coupons'), numeric: true),
                    DataColumn(label: Text('Par Needed'), numeric: true),
                    DataColumn(label: Text('Real Cost'), numeric: true),
                    DataColumn(label: Text('Mod Dur'), numeric: true),
                  ],
                  rows: [
                    for (final r in res.rungs)
                      DataRow(
                        cells: [
                          DataCell(Text('${r.maturityYear} (+${r.yearOffset}y)')),
                          DataCell(Text(_fmtDollar(r.grossTargetReal))),
                          DataCell(Text(_fmtDollar(r.incomeOffsetReal))),
                          DataCell(Text(_fmtDollar(r.couponIncomeInYear))),
                          DataCell(Text(_fmtDollar(r.parNeeded))),
                          DataCell(Text(_fmtDollar(r.estimatedRealCost))),
                          DataCell(Text('${r.modifiedDurationYears.toStringAsFixed(2)}y')),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ];
  }
}

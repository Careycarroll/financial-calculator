import 'package:material_ui/material_ui.dart';
import '../engine/roth_traditional_engine.dart';
import '../theme/app_theme.dart';
import '../widgets/factor_charts.dart';
import '../widgets/studio_templates.dart';

class RothTraditionalScreen extends StatefulWidget {
  const RothTraditionalScreen({super.key});

  @override
  State<RothTraditionalScreen> createState() => _RothTraditionalScreenState();
}

class _RothTraditionalScreenState extends State<RothTraditionalScreen> {
  bool _useSalaryEstimator = true;
  FilingStatus _filingStatus = FilingStatus.single;
  double _grossSalary = 120000;
  double _stateTaxPct = 5.0;

  int _yearsToRetirement = 28;
  double _annualContribution = 15000;
  double _manualCurrentTaxPct = 24;
  double _retirementTaxPct = 15;
  double _nominalReturnPct = 8.0;
  double _inflationPct = 2.5;
  double _capGainsTaxPct = 15.0;
  bool _investTaxSavings = true;

  String _fmtK(double v) => v.abs() >= 1e6
      ? '\$${(v / 1e6).toStringAsFixed(2)}M'
      : '\$${(v / 1000).toStringAsFixed(0)}k';

  @override
  Widget build(BuildContext context) {
    final taxEst = estimateMarginalTaxRate(
      grossIncome: _grossSalary,
      status: _filingStatus,
      stateTaxPct: _stateTaxPct,
    );
    final effectiveCurrentTaxPct = _useSalaryEstimator
        ? taxEst.totalMarginalPct
        : _manualCurrentTaxPct;

    final res = computeRothVsTraditional(
      yearsToRetirement: _yearsToRetirement,
      annualContribution: _annualContribution,
      currentMarginalTaxPct: effectiveCurrentTaxPct,
      retirementEffectiveTaxPct: _retirementTaxPct,
      expectedNominalReturnPct: _nominalReturnPct,
      inflationPct: _inflationPct,
      sideAccountCapGainsTaxPct: _capGainsTaxPct,
      investTaxSavings: _investTaxSavings,
    );

    final winnerColor = res.winner == 'Roth'
        ? AppColors.accent
        : res.winner == 'Traditional'
            ? AppColors.positive
            : AppColors.warning;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1180),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Roth vs. Traditional Tax Analyzer',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Compare workplace Roth vs. Traditional 401(k)/IRA contributions in real after-tax spendable dollars.',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 18),
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 840;
                  final controls = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  const Text(
                                    'Current Tax Rate Source',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                  Wrap(
                                    spacing: 6,
                                    children: [
                                      ChoiceChip(
                                        label: const Text('From Salary',
                                            style: TextStyle(fontSize: 11)),
                                        selected: _useSalaryEstimator,
                                        visualDensity: VisualDensity.compact,
                                        onSelected: (_) => setState(
                                            () => _useSalaryEstimator = true),
                                      ),
                                      ChoiceChip(
                                        label: const Text('Manual %',
                                            style: TextStyle(fontSize: 11)),
                                        selected: !_useSalaryEstimator,
                                        visualDensity: VisualDensity.compact,
                                        onSelected: (_) => setState(
                                            () => _useSalaryEstimator = false),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              if (_useSalaryEstimator) ...[
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final s in FilingStatus.values)
                                      ChoiceChip(
                                        label: Text(s.label,
                                            style:
                                                const TextStyle(fontSize: 11)),
                                        selected: _filingStatus == s,
                                        visualDensity: VisualDensity.compact,
                                        onSelected: (_) => setState(
                                            () => _filingStatus = s),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color:
                                        AppColors.accent.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                        color: AppColors.accent
                                            .withValues(alpha: 0.35)),
                                  ),
                                  child: Text(
                                    'Taxable: ${_fmtK(taxEst.taxableIncome)} · Fed Marginal: ${taxEst.federalMarginalPct.toStringAsFixed(0)}% + State: ${_stateTaxPct.toStringAsFixed(0)}% = ${taxEst.totalMarginalPct.toStringAsFixed(0)}% (Fed Eff: ${taxEst.federalEffectivePct.toStringAsFixed(1)}%)',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.accent,
                                    ),
                                  ),
                                ),
                              ] else ...[
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final b in [
                                      12.0,
                                      22.0,
                                      24.0,
                                      32.0,
                                      35.0
                                    ])
                                      ChoiceChip(
                                        label: Text('${b.toStringAsFixed(0)}%'),
                                        selected:
                                            (_manualCurrentTaxPct - b).abs() <
                                                0.5,
                                        onSelected: (_) => setState(
                                            () => _manualCurrentTaxPct = b),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      ParameterSliderGroup(
                        title: 'Tax & Contribution Inputs',
                        items: [
                          if (_useSalaryEstimator) ...[
                            ParameterSliderItem(
                              id: 'salary',
                              label: 'Gross Annual Salary',
                              value: _grossSalary,
                              min: 30000,
                              max: 600000,
                              divisions: 57,
                              formatValue: _fmtK,
                            ),
                            ParameterSliderItem(
                              id: 'stateTax',
                              label: 'State Income Tax %',
                              value: _stateTaxPct,
                              min: 0,
                              max: 13,
                              divisions: 26,
                              formatValue: (v) => '${v.toStringAsFixed(1)}%',
                            ),
                          ] else
                            ParameterSliderItem(
                              id: 'curTax',
                              label: 'Current Marginal Tax %',
                              value: _manualCurrentTaxPct,
                              min: 10,
                              max: 45,
                              divisions: 35,
                              formatValue: (v) => '${v.toStringAsFixed(0)}%',
                            ),
                          ParameterSliderItem(
                            id: 'yrs',
                            label: 'Years to Retirement',
                            value: _yearsToRetirement.toDouble(),
                            min: 1,
                            max: 45,
                            divisions: 44,
                            formatValue: (v) => '${v.round()} yrs',
                          ),
                          ParameterSliderItem(
                            id: 'contrib',
                            label: 'Annual Contribution',
                            value: _annualContribution,
                            min: 1000,
                            max: 31000,
                            divisions: 60,
                            formatValue: _fmtK,
                          ),
                          ParameterSliderItem(
                            id: 'retTax',
                            label: 'Retirement Tax Rate %',
                            value: _retirementTaxPct,
                            min: 0,
                            max: 40,
                            divisions: 40,
                            formatValue: (v) => '${v.toStringAsFixed(0)}%',
                          ),
                          ParameterSliderItem(
                            id: 'ret',
                            label: 'Expected Return %',
                            value: _nominalReturnPct,
                            min: 3,
                            max: 13,
                            divisions: 20,
                            formatValue: (v) => '${v.toStringAsFixed(1)}%',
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
                          ParameterSliderItem(
                            id: 'cg',
                            label: 'Capital Gains Tax %',
                            value: _capGainsTaxPct,
                            min: 0,
                            max: 25,
                            divisions: 25,
                            formatValue: (v) => '${v.toStringAsFixed(0)}%',
                          ),
                        ],
                        onChanged: (id, val) => setState(() {
                          if (id == 'salary') _grossSalary = val;
                          if (id == 'stateTax') _stateTaxPct = val;
                          if (id == 'yrs') _yearsToRetirement = val.round();
                          if (id == 'contrib') _annualContribution = val;
                          if (id == 'curTax') _manualCurrentTaxPct = val;
                          if (id == 'retTax') _retirementTaxPct = val;
                          if (id == 'ret') _nominalReturnPct = val;
                          if (id == 'inf') _inflationPct = val;
                          if (id == 'cg') _capGainsTaxPct = val;
                        }),
                      ),
                      const SizedBox(height: 8),
                      Card(
                        child: SwitchListTile(
                          title: const Text(
                            'Invest Traditional Tax Savings',
                            style: TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                          subtitle: const Text(
                            'Adds the upfront tax savings into a taxable brokerage account for an apples-to-apples comparison.',
                            style: TextStyle(fontSize: 11),
                          ),
                          value: _investTaxSavings,
                          onChanged: (v) =>
                              setState(() => _investTaxSavings = v),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.lightbulb_outline,
                                      size: 18, color: AppColors.accent),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'How to Decide: Key Concepts',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 10),
                              Text(
                                '• Marginal Today vs. Effective in Retirement: Your contribution today avoids (or pays) your top marginal bracket. In retirement, withdrawals fill up the standard deduction (0%), 10%, and 12% brackets first—so your effective retirement tax rate is often lower than your working marginal rate.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                  height: 1.45,
                                ),
                              ),
                              SizedBox(height: 8),
                              Text(
                                '• Why "Trad + Side Fund" Matters: Traditional saves you taxes today. If you invest those tax savings in a brokerage account, Traditional often pulls ahead. If you spend those tax savings instead, compare Roth directly against "Trad only".',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                  height: 1.45,
                                ),
                              ),
                              SizedBox(height: 8),
                              Text(
                                '• Employer Match & Tax Diversification: Employer 401(k) matches always go into the Traditional (pre-tax) bucket. Contributing to Roth gives you both buckets in retirement so you can control your taxable income.',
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

                  final output = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Card(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                              color: winnerColor.withValues(alpha: 0.6)),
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
                                        horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color:
                                          winnerColor.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      res.winner == 'Tie'
                                          ? 'Roughly Even'
                                          : '${res.winner} Wins',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: winnerColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      res.winner == 'Tie'
                                          ? 'Difference is under \$500 in real dollars'
                                          : '+${_fmtK(res.advantageDollars)} more after-tax spendable wealth',
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Break-even retirement tax rate is ${res.breakEvenRetirementTaxPct.toStringAsFixed(1)}%. If your effective tax rate in retirement is below ${res.breakEvenRetirementTaxPct.toStringAsFixed(1)}%, Traditional comes out ahead; above it, Roth wins.',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      ScorecardGrid(
                        metrics: [
                          ScorecardMetric(
                            title: 'Roth After-Tax (Real)',
                            value: _fmtK(res.rothFinalAfterTax),
                            subtitle: '100% tax-free in retirement',
                            valueColor: AppColors.accent,
                            infoText:
                                'Contributions are taxed today at your current marginal rate, then grow and are withdrawn 100% tax-free in retirement.',
                          ),
                          ScorecardMetric(
                            title: _investTaxSavings
                                ? 'Trad + Side Fund (Real)'
                                : 'Traditional After-Tax',
                            value: _fmtK(res.tradWithSideFinalAfterTax),
                            subtitle: _investTaxSavings
                                ? 'Trad only: ${_fmtK(res.tradOnlyFinalAfterTax)}'
                                : 'Tax savings spent, not invested',
                            valueColor: AppColors.positive,
                            infoText:
                                'Traditional contributions lower your taxes today. "Trad + Side Fund" assumes you invest those annual tax savings in a taxable brokerage account (subject to capital gains tax).',
                          ),
                          ScorecardMetric(
                            title: 'Break-Even Ret. Tax',
                            value:
                                '${res.breakEvenRetirementTaxPct.toStringAsFixed(1)}%',
                            subtitle:
                                'vs. ${effectiveCurrentTaxPct.toStringAsFixed(0)}% today',
                            infoText:
                                'The retirement tax rate where Roth and Traditional produce the exact same spendable wealth. Below this rate, Traditional wins; above it, Roth wins.',
                          ),
                          ScorecardMetric(
                            title: 'Annual Tax Saved Today',
                            value: _fmtK(res.annualTaxSavedToday),
                            subtitle: 'With Traditional contribution',
                            infoText:
                                'Immediate federal + state income tax reduction this year from contributing pre-tax instead of Roth.',
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      ChartCard(
                        title:
                            'After-Tax Spendable Wealth: Roth vs. Traditional (Real Dollars)',
                        subtitle:
                            '$_yearsToRetirement-year projection in today\'s purchasing power',
                        child: MultiSeriesLineChart(
                          unitPrefix: r'$',
                          unitSuffix: '',
                          sortDates: false,
                          series: [
                            OverlayLineSeries(
                              label: 'Roth (Tax-Free)',
                              color: AppColors.accent,
                              dates: res.years,
                              values: res.rothAfterTaxCurve,
                            ),
                            OverlayLineSeries(
                              label: _investTaxSavings
                                  ? 'Traditional + Side Fund'
                                  : 'Traditional After-Tax',
                              color: AppColors.positive,
                              dates: res.years,
                              values: res.tradWithSideAfterTaxCurve,
                            ),
                            if (_investTaxSavings)
                              OverlayLineSeries(
                                label: 'Traditional Only (No Side Fund)',
                                color: AppColors.warning,
                                dates: res.years,
                                values: res.tradOnlyAfterTaxCurve,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      AnalyticsTableCard(
                        title: 'Retirement Tax Rate Sensitivity',
                        columns: const [
                          DataColumn(label: Text('Ret. Tax'), numeric: true),
                          DataColumn(label: Text('Roth'), numeric: true),
                          DataColumn(label: Text('Trad + Side'), numeric: true),
                          DataColumn(label: Text('Winner')),
                        ],
                        rows: res.sensitivityRows
                            .map(
                              (r) => DataRow(
                                cells: [
                                  DataCell(Text(
                                      '${r.retirementTaxPct.toStringAsFixed(0)}%')),
                                  DataCell(Text(_fmtK(r.rothAfterTax))),
                                  DataCell(Text(_fmtK(r.tradWithSideAfterTax))),
                                  DataCell(
                                    Text(
                                      r.winner,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: r.winner == 'Roth'
                                            ? AppColors.accent
                                            : r.winner == 'Traditional'
                                                ? AppColors.positive
                                                : AppColors.warning,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                      const SizedBox(height: 16),
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.lightbulb_outline,
                                      size: 18, color: AppColors.accent),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'How to Decide: Key Concepts',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 10),
                              Text(
                                '• Marginal Today vs. Effective in Retirement: Your contribution today avoids (or pays) your top marginal bracket. In retirement, withdrawals fill up the standard deduction (0%), 10%, and 12% brackets first—so your effective retirement tax rate is often lower than your working marginal rate.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                  height: 1.45,
                                ),
                              ),
                              SizedBox(height: 8),
                              Text(
                                '• Why "Trad + Side Fund" Matters: Traditional saves you taxes today. If you invest those tax savings in a brokerage account, Traditional often pulls ahead. If you spend those tax savings instead, compare Roth directly against "Trad only".',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                  height: 1.45,
                                ),
                              ),
                              SizedBox(height: 8),
                              Text(
                                '• Employer Match & Tax Diversification: Employer 401(k) matches always go into the Traditional (pre-tax) bucket. Contributing to Roth gives you both buckets in retirement so you can control your taxable income.',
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
                        SizedBox(width: 400, child: controls),
                        const SizedBox(width: 18),
                        Expanded(child: output),
                      ],
                    );
                  }
                  return Column(
                      children: [controls, const SizedBox(height: 16), output]);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

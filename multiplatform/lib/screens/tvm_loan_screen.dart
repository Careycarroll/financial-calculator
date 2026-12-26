import 'package:material_ui/material_ui.dart';

import '../engine/tvm_loan_engine.dart';
import '../models/tool_io_envelope.dart';
import '../theme/app_theme.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/factor_charts.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/studio_templates.dart';
import '../widgets/tool_json_io_dialog.dart';

class TvmLoanScreen extends StatefulWidget {
  const TvmLoanScreen({super.key});

  @override
  State<TvmLoanScreen> createState() => _TvmLoanScreenState();
}

class _TvmLoanScreenState extends State<TvmLoanScreen> {
  int _tab = 0;

  // TVM
  double _fvTarget = 100000;
  double _annualPmt = 6000;
  double _tvmRatePct = 7.0;
  int _tvmYears = 15;

  // NPV/IRR
  final TextEditingController _cfController = TextEditingController(
    text: '-100000, 22000, 28000, 35000, 40000, 45000',
  );
  double _waccPct = 10.0;

  // Loan & Refi
  double _loanPrincipal = 400000;
  double _loanRatePct = 6.5;
  int _loanYears = 30;
  double _extraMonthly = 300;
  double _refiRatePct = 5.25;
  double _refiCosts = 4500;

  @override
  void dispose() {
    _cfController.dispose();
    super.dispose();
  }

  List<double> _parseCashFlows() {
    return _cfController.text
        .split(RegExp(r'[,\s]+'))
        .map((s) => double.tryParse(s.trim()))
        .whereType<double>()
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final tvm = computeTvm(
      futureTarget: _fvTarget,
      annualPayment: _annualPmt,
      discountRatePct: _tvmRatePct,
      years: _tvmYears,
    );
    final cfs = _parseCashFlows();
    final npvRes = computeNpvIrr(cashFlows: cfs, discountRatePct: _waccPct);
    final loan = computeLoanAmortization(
      principal: _loanPrincipal,
      annualRatePct: _loanRatePct,
      termYears: _loanYears,
      extraMonthly: _extraMonthly,
      refiRatePct: _refiRatePct,
      refiClosingCosts: _refiCosts,
    );

    return StudioScaffold(
      title: 'TVM, Cash Flow & Loan Studio',
      subtitle:
          'Present Value · NPV / IRR / Payback · Amortization & Refinance',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'tvm_loan',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'tvm_loan',
            inputs: {
              'fvTarget': _fvTarget,
              'annualPmt': _annualPmt,
              'tvmRatePct': _tvmRatePct,
              'tvmYears': _tvmYears,
              'waccPct': _waccPct,
              'loanPrincipal': _loanPrincipal,
              'loanRatePct': _loanRatePct,
              'loanYears': _loanYears,
              'extraMonthly': _extraMonthly,
              'refiRatePct': _refiRatePct,
            },
          ),
          onImportEnvelope: (env) {
            final inp = env.inputs;
            setState(() {
              _fvTarget = (inp['fvTarget'] as num?)?.toDouble() ?? _fvTarget;
              _annualPmt = (inp['annualPmt'] as num?)?.toDouble() ?? _annualPmt;
              _tvmRatePct = (inp['tvmRatePct'] as num?)?.toDouble() ?? _tvmRatePct;
              _tvmYears = (inp['tvmYears'] as num?)?.toInt() ?? _tvmYears;
              _waccPct = (inp['waccPct'] as num?)?.toDouble() ?? _waccPct;
              _loanPrincipal = (inp['loanPrincipal'] as num?)?.toDouble() ?? _loanPrincipal;
              _loanRatePct = (inp['loanRatePct'] as num?)?.toDouble() ?? _loanRatePct;
              _loanYears = (inp['loanYears'] as num?)?.toInt() ?? _loanYears;
              _extraMonthly = (inp['extraMonthly'] as num?)?.toDouble() ?? _extraMonthly;
              _refiRatePct = (inp['refiRatePct'] as num?)?.toDouble() ?? _refiRatePct;
            });
          },
        ),
      exportButton: ExportMenuButton(
        buildPayload: () => ExportPayload(
          baseFileName: 'tvm_loan_studio',
          csvHeaders: const ['Metric', 'Value'],
          csvRows: [
            ['Present Value', tvm.presentValue.toStringAsFixed(2)],
            ['PV of Lump Sum', tvm.pvOfLumpSum.toStringAsFixed(2)],
            ['PV of Annuity', tvm.pvOfAnnuity.toStringAsFixed(2)],
            ['Loan Principal', _loanPrincipal.toStringAsFixed(2)],
            ['Loan Rate Pct', _loanRatePct.toStringAsFixed(2)],
            ['Loan Years', '$_loanYears'],
          ],
          jsonPayload: {
            'fvTarget': _fvTarget,
            'annualPmt': _annualPmt,
            'tvmRatePct': _tvmRatePct,
            'tvmYears': _tvmYears,
            'presentValue': tvm.presentValue,
            'loanPrincipal': _loanPrincipal,
            'loanRatePct': _loanRatePct,
            'loanYears': _loanYears,
          },
        ),
      ),
      sidebar: _buildSidebar(),
      sections: [
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('TVM / PV')),
              ButtonSegment(value: 1, label: Text('NPV & IRR')),
              ButtonSegment(value: 2, label: Text('Loan & Refi')),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.first),
          ),
        ),
        if (_tab == 0) ...[
          ScorecardGrid(
            metrics: [
              ScorecardMetric(
                title: 'Total Present Value',
                value: '\$${tvm.presentValue.toStringAsFixed(0)}',
                subtitle:
                    'Required today at ${_tvmRatePct.toStringAsFixed(1)}%',
                valueColor: AppColors.positive,
              ),
              ScorecardMetric(
                title: 'PV of Lump Sum',
                value: '\$${tvm.pvOfLumpSum.toStringAsFixed(0)}',
                subtitle: 'Future target \$${_fvTarget.toStringAsFixed(0)}',
                valueColor: AppColors.accent,
              ),
              ScorecardMetric(
                title: 'PV of Annuity',
                value: '\$${tvm.pvOfAnnuity.toStringAsFixed(0)}',
                subtitle:
                    '\$${_annualPmt.toStringAsFixed(0)}/yr for $_tvmYears yrs',
              ),
            ],
          ),
          CustomizableDashboardGrid(
            storageKey: 'tvm_loan_tab0',
            items: [
              DashboardItem(
                id: 'tvm_pv_chart',
                title: 'PV Balance Drawdown Curve',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: ChartCard(
                  title: 'Present Value Balance Drawdown Curve',
                  infoText: 'Shows remaining discounted value of your lump sum and annuity stream declining toward zero as payments occur.',
                  child: MultiSeriesLineChart(
                    unitSuffix: '',
                    sortDates: false,
                    series: [
                      OverlayLineSeries(
                        label: 'Remaining PV',
                        color: AppColors.accent,
                        dates: tvm.periods,
                        values: tvm.balanceCurve,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ] else if (_tab == 1) ...[
          ScorecardGrid(
            metrics: [
              ScorecardMetric(
                title: 'Net Present Value (NPV)',
                value: '\$${npvRes.npv.toStringAsFixed(0)}',
                subtitle: 'At ${_waccPct.toStringAsFixed(1)}% hurdle rate',
                valueColor: npvRes.npv >= 0
                    ? AppColors.positive
                    : AppColors.negative,
              ),
              ScorecardMetric(
                title: 'Internal Rate of Return',
                value: npvRes.irrPct == null
                    ? 'N/A'
                    : '${npvRes.irrPct!.toStringAsFixed(2)}%',
                subtitle: 'MIRR: ${npvRes.mirrPct.toStringAsFixed(2)}%',
                valueColor: AppColors.accent,
              ),
              ScorecardMetric(
                title: 'Profitability Index',
                value: '${npvRes.profitabilityIndex.toStringAsFixed(2)}x',
                subtitle: npvRes.paybackYears == null
                    ? 'No payback in window'
                    : 'Payback: ${npvRes.paybackYears!.toStringAsFixed(1)} yrs',
              ),
            ],
          ),
          CustomizableDashboardGrid(
            storageKey: 'tvm_loan_tab1',
            items: [
              DashboardItem(
                id: 'npv_profile_chart',
                title: 'NPV Sensitivity Profile',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: ChartCard(
                  title: 'NPV Sensitivity Profile (Discount Rate 0% → 24%)',
                  infoText: 'NPV crosses zero at the Internal Rate of Return (IRR). Check NPV alongside MIRR when cashflows change sign multiple times.',
                  child: MultiSeriesLineChart(
                    unitSuffix: '',
                    sortDates: false,
                    series: [
                      OverlayLineSeries(
                        label: 'NPV (\$)',
                        color: AppColors.positive,
                        dates: npvRes.rates,
                        values: npvRes.npvProfile,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ] else ...[
          ScorecardGrid(
            metrics: [
              ScorecardMetric(
                title: 'Monthly P&I Payment',
                value: '\$${loan.monthlyPayment.toStringAsFixed(0)}',
                subtitle:
                    '+\$${_extraMonthly.toStringAsFixed(0)}/mo extra principal',
                valueColor: AppColors.accent,
              ),
              ScorecardMetric(
                title: 'Interest Saved',
                value: '\$${(loan.interestSaved / 1000).toStringAsFixed(1)}k',
                subtitle:
                    '${loan.standardMonths - loan.acceleratedMonths} months shaved',
                valueColor: AppColors.positive,
              ),
              ScorecardMetric(
                title: 'Total Interest (Std vs Acc)',
                value:
                    '\$${(loan.totalInterestAccelerated / 1000).toStringAsFixed(1)}k',
                subtitle:
                    'Standard: \$${(loan.totalInterestStandard / 1000).toStringAsFixed(1)}k',
              ),
              ScorecardMetric(
                title: 'Refi Break-Even',
                value: loan.refiBreakEvenMonths == null
                    ? 'No Savings'
                    : '${loan.refiBreakEvenMonths!.toStringAsFixed(0)} mos',
                subtitle:
                    'New P&I: \$${loan.refiMonthlyPayment.toStringAsFixed(0)}/mo',
                valueColor: loan.refiMonthlySavings > 0
                    ? AppColors.positive
                    : AppColors.warning,
              ),
            ],
          ),
          CustomizableDashboardGrid(
            storageKey: 'tvm_loan_tab2',
            items: [
              DashboardItem(
                id: 'loan_balance_chart',
                title: 'Principal Balance Paydown',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: ChartCard(
                  title: 'Principal Balance Paydown: Standard vs. Accelerated',
                  infoText: 'Extra principal payments cut balance early, compounding interest savings across every remaining payment period.',
                  child: MultiSeriesLineChart(
                    unitSuffix: '',
                    sortDates: false,
                    series: [
                      OverlayLineSeries(
                        label: 'Standard Balance',
                        color: AppColors.warning,
                        dates: loan.years,
                        values: loan.standardBalanceCurve,
                      ),
                      OverlayLineSeries(
                        label: 'Accelerated Balance',
                        color: AppColors.positive,
                        dates: loan.years,
                        values: loan.acceleratedBalanceCurve,
                      ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'loan_amort_table',
                title: 'Annual Amortization Schedule',
                defaultFullWidth: true,
                defaultRows: 8,
                canAutoFit: true,
                child: AnalyticsTableCard(
                  title: 'Annual Amortization Schedule (Accelerated)',
                  infoText: 'Yearly breakdown of principal, interest, extra payments, and ending balance under the accelerated payoff schedule.',
                  columns: const [
                    DataColumn(label: Text('Year'), numeric: true),
                    DataColumn(label: Text('Principal Paid'), numeric: true),
                    DataColumn(label: Text('Interest Paid'), numeric: true),
                    DataColumn(label: Text('Ending Balance'), numeric: true),
                  ],
                  rows: loan.schedule
                      .take(15)
                      .map(
                        (r) => DataRow(
                          cells: [
                            DataCell(Text('${r.year}')),
                            DataCell(
                              Text('\$${r.principalPaid.toStringAsFixed(0)}'),
                            ),
                            DataCell(
                              Text('\$${r.interestPaid.toStringAsFixed(0)}'),
                            ),
                            DataCell(
                              Text('\$${r.endingBalance.toStringAsFixed(0)}'),
                            ),
                          ],
                        ),
                      )
                      .toList(),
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
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_tab == 0)
              ParameterSliderGroup(
                title: 'TVM Parameters',
                items: [
                  ParameterSliderItem(
                    id: 'fv',
                    label: 'Future Lump Sum',
                    value: _fvTarget,
                    min: 0,
                    max: 500000,
                    divisions: 50,
                    formatValue: (v) => '\$${(v / 1000).toStringAsFixed(0)}k',
                  ),
                  ParameterSliderItem(
                    id: 'pmt',
                    label: 'Annual Annuity Payment',
                    value: _annualPmt,
                    min: 0,
                    max: 50000,
                    divisions: 50,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                  ),
                  ParameterSliderItem(
                    id: 'rate',
                    label: 'Discount Rate %',
                    value: _tvmRatePct,
                    min: 0.5,
                    max: 15,
                    divisions: 29,
                    formatValue: (v) => '${v.toStringAsFixed(1)}%',
                  ),
                  ParameterSliderItem(
                    id: 'yrs',
                    label: 'Periods (Years)',
                    value: _tvmYears.toDouble(),
                    min: 1,
                    max: 40,
                    divisions: 39,
                    formatValue: (v) => '${v.toInt()}y',
                  ),
                ],
                onChanged: (id, val) => setState(() {
                  if (id == 'fv') _fvTarget = val;
                  if (id == 'pmt') _annualPmt = val;
                  if (id == 'rate') _tvmRatePct = val;
                  if (id == 'yrs') _tvmYears = val.round();
                }),
              )
            else if (_tab == 1) ...[
              const Text(
                'Cash Flows (Yr 0, Yr 1, ...)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _cfController,
                maxLines: 2,
                decoration: const InputDecoration(isDense: true),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              ParameterSliderGroup(
                title: 'Hurdle Rate',
                items: [
                  ParameterSliderItem(
                    id: 'wacc',
                    label: 'Discount Rate (WACC)',
                    value: _waccPct,
                    min: 1,
                    max: 25,
                    divisions: 48,
                    formatValue: (v) => '${v.toStringAsFixed(1)}%',
                  ),
                ],
                onChanged: (_, val) => setState(() => _waccPct = val),
              ),
            ] else
              ParameterSliderGroup(
                title: 'Loan & Refinance Inputs',
                items: [
                  ParameterSliderItem(
                    id: 'prin',
                    label: 'Loan Principal',
                    value: _loanPrincipal,
                    min: 25000,
                    max: 2000000,
                    divisions: 79,
                    formatValue: (v) => '\$${(v / 1000).toStringAsFixed(0)}k',
                  ),
                  ParameterSliderItem(
                    id: 'rate',
                    label: 'Interest Rate %',
                    value: _loanRatePct,
                    min: 2.0,
                    max: 12.0,
                    divisions: 40,
                    formatValue: (v) => '${v.toStringAsFixed(2)}%',
                  ),
                  ParameterSliderItem(
                    id: 'yrs',
                    label: 'Term (Years)',
                    value: _loanYears.toDouble(),
                    min: 5,
                    max: 30,
                    divisions: 25,
                    formatValue: (v) => '${v.toInt()}y',
                  ),
                  ParameterSliderItem(
                    id: 'extra',
                    label: 'Extra Monthly Principal',
                    value: _extraMonthly,
                    min: 0,
                    max: 3000,
                    divisions: 60,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                  ),
                  ParameterSliderItem(
                    id: 'refi',
                    label: 'Refi Rate %',
                    value: _refiRatePct,
                    min: 2.0,
                    max: 10.0,
                    divisions: 32,
                    formatValue: (v) => '${v.toStringAsFixed(2)}%',
                  ),
                  ParameterSliderItem(
                    id: 'costs',
                    label: 'Refi Closing Costs',
                    value: _refiCosts,
                    min: 0,
                    max: 15000,
                    divisions: 30,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                  ),
                ],
                onChanged: (id, val) => setState(() {
                  if (id == 'prin') _loanPrincipal = val;
                  if (id == 'rate') _loanRatePct = val;
                  if (id == 'yrs') _loanYears = val.round();
                  if (id == 'extra') _extraMonthly = val;
                  if (id == 'refi') _refiRatePct = val;
                  if (id == 'costs') _refiCosts = val;
                }),
              ),
          ],
        ),
      ),
    );
  }
}

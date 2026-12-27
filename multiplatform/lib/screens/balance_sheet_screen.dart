import 'package:material_ui/material_ui.dart';

import '../engine/balance_sheet_engine.dart';
import '../engine/dynamic_withdrawal_engine.dart';
import '../engine/social_security_engine.dart';
import '../models/tool_io_envelope.dart';
import '../services/balance_sheet_store.dart';
import '../theme/app_theme.dart';
import '../widgets/backtest_charts.dart';
import '../widgets/composition_chart.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/studio_templates.dart';
import '../widgets/tool_json_io_dialog.dart';

/// Studio for holistic household balance sheet tracking: liquid accounts,
/// real estate/mortgages, RSUs, ISOs (simplified AMT), pensions, shared
/// Social Security claiming PV (`#300`), and discounted human capital (#239).
class BalanceSheetScreen extends StatefulWidget {
  const BalanceSheetScreen({super.key});

  @override
  State<BalanceSheetScreen> createState() => _BalanceSheetScreenState();
}

class _BalanceSheetScreenState extends State<BalanceSheetScreen> {
  int _tab = 0; // 0 = Overview, 1 = Assets & Comp, 2 = Debts & SS

  BalanceSheetStore get _store => BalanceSheetStore.instance;
  BalanceSheetInput get _data => _store.data;

  @override
  void initState() {
    super.initState();
    _store.ensureLoaded();
  }

  String _fmtDollar(double v) => v.abs() >= 1e6
      ? '\$${(v / 1e6).toStringAsFixed(2)}M'
      : '\$${v.toStringAsFixed(0)}';

  String _fmtK(double v) => v.abs() >= 1e6
      ? '\$${(v / 1e6).toStringAsFixed(2)}M'
      : '\$${(v / 1000).toStringAsFixed(0)}k';

  void _update(BalanceSheetInput next) {
    _store.update(next);
  }

  Future<void> _showAddAccountDialog() async {
    final nameCtrl = TextEditingController(text: 'Brokerage Account');
    final balCtrl = TextEditingController(text: '50000');
    String acctType = 'taxable';
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Add Liquid Account'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Account Name'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: acctType,
                decoration: const InputDecoration(labelText: 'Type'),
                items: const [
                  DropdownMenuItem(value: 'taxable', child: Text('Taxable')),
                  DropdownMenuItem(value: 'traditional', child: Text('Traditional / 401k')),
                  DropdownMenuItem(value: 'roth', child: Text('Roth')),
                  DropdownMenuItem(value: 'cash', child: Text('Cash')),
                ],
                onChanged: (v) {
                  if (v != null) setDlg(() => acctType = v);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: balCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Balance (\$)'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    if (saved == true) {
      final bal = double.tryParse(balCtrl.text.trim()) ?? 0;
      _update(
        BalanceSheetInput(
          liquidAccounts: [
            ..._data.liquidAccounts,
            LiquidAccountEntry(
              name: nameCtrl.text.trim().isEmpty ? 'Account' : nameCtrl.text.trim(),
              accountType: acctType,
              balance: bal.clamp(0.0, 1e9),
            ),
          ],
          realEstate: _data.realEstate,
          mortgages: _data.mortgages,
          otherDebts: _data.otherDebts,
          rsuGrants: _data.rsuGrants,
          isoGrants: _data.isoGrants,
          pensions: _data.pensions,
          humanCapital: _data.humanCapital,
          socialSecurity: _data.socialSecurity,
        ),
      );
    }
    nameCtrl.dispose();
    balCtrl.dispose();
  }

  Future<void> _showAddIsoDialog() async {
    final labelCtrl = TextEditingController(text: 'ISO Grant');
    final sharesCtrl = TextEditingController(text: '1000');
    final strikeCtrl = TextEditingController(text: '25');
    final fmvCtrl = TextEditingController(text: '125');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add ISO Grant'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: labelCtrl, decoration: const InputDecoration(labelText: 'Label')),
            TextField(controller: sharesCtrl, decoration: const InputDecoration(labelText: 'Shares')),
            TextField(controller: strikeCtrl, decoration: const InputDecoration(labelText: 'Strike Price (\$)')),
            TextField(controller: fmvCtrl, decoration: const InputDecoration(labelText: 'Current FMV (\$)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    if (saved == true) {
      _update(
        BalanceSheetInput(
          liquidAccounts: _data.liquidAccounts,
          realEstate: _data.realEstate,
          mortgages: _data.mortgages,
          otherDebts: _data.otherDebts,
          rsuGrants: _data.rsuGrants,
          isoGrants: [
            ..._data.isoGrants,
            IsoGrantEntry(
              label: labelCtrl.text.trim().isEmpty ? 'ISO Grant' : labelCtrl.text.trim(),
              shares: (double.tryParse(sharesCtrl.text.trim()) ?? 0).clamp(0.0, 1e8),
              strikePrice: (double.tryParse(strikeCtrl.text.trim()) ?? 0).clamp(0.0, 1e6),
              sharePrice: (double.tryParse(fmvCtrl.text.trim()) ?? 0).clamp(0.0, 1e6),
            ),
          ],
          pensions: _data.pensions,
          humanCapital: _data.humanCapital,
          socialSecurity: _data.socialSecurity,
        ),
      );
    }
    labelCtrl.dispose();
    sharesCtrl.dispose();
    strikeCtrl.dispose();
    fmvCtrl.dispose();
  }

  Future<void> _showAddDebtDialog() async {
    final nameCtrl = TextEditingController(text: 'Auto / Loan');
    final balCtrl = TextEditingController(text: '20000');
    final rateCtrl = TextEditingController(text: '6.0');
    final pmtCtrl = TextEditingController(text: '450');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Other Debt'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Name')),
            TextField(controller: balCtrl, decoration: const InputDecoration(labelText: 'Balance (\$)')),
            TextField(controller: rateCtrl, decoration: const InputDecoration(labelText: 'APR (%)')),
            TextField(controller: pmtCtrl, decoration: const InputDecoration(labelText: 'Monthly Payment (\$)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    if (saved == true) {
      _update(
        BalanceSheetInput(
          liquidAccounts: _data.liquidAccounts,
          realEstate: _data.realEstate,
          mortgages: _data.mortgages,
          otherDebts: [
            ..._data.otherDebts,
            OtherDebtEntry(
              name: nameCtrl.text.trim().isEmpty ? 'Debt' : nameCtrl.text.trim(),
              balance: (double.tryParse(balCtrl.text.trim()) ?? 0).clamp(0.0, 1e9),
              annualRatePct: (double.tryParse(rateCtrl.text.trim()) ?? 6.0).clamp(0.0, 40.0),
              monthlyPayment: (double.tryParse(pmtCtrl.text.trim()) ?? 0).clamp(0.0, 1e6),
            ),
          ],
          rsuGrants: _data.rsuGrants,
          isoGrants: _data.isoGrants,
          pensions: _data.pensions,
          humanCapital: _data.humanCapital,
          socialSecurity: _data.socialSecurity,
        ),
      );
    }
    nameCtrl.dispose();
    balCtrl.dispose();
    rateCtrl.dispose();
    pmtCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final input = _data;
        final res = evaluateBalanceSheet(input);

        return StudioScaffold(
          title: 'Personal Balance Sheet',
          subtitle:
              'Unify liquid portfolios, real estate/mortgages, RSUs/ISOs (AMT), pensions, shared Social Security PV, and human capital.',
          guideId: 'balance_sheet',
          jsonIoButton: ToolJsonIoButton(
            toolId: 'balance_sheet',
            buildExportEnvelope: () => ToolIoEnvelope.now(
              tool: 'balance_sheet',
              inputs: input.toJson(),
              outputs: res.toJson(),
            ),
            onImportEnvelope: (env) {
              if (env.tool == 'balance_sheet') {
                _update(BalanceSheetInput.fromJson(env.inputs));
              }
            },
          ),
          exportButton: ExportMenuButton(
            buildPayload: () => ExportPayload(
              baseFileName: 'personal_balance_sheet',
              csvHeaders: const ['Line Item', 'Amount'],
              csvRows: [
                ['Liquid Assets', res.liquidAssets.toStringAsFixed(0)],
                ['Real Estate Market Value', res.realEstateValue.toStringAsFixed(0)],
                ['Mortgage Debt', res.mortgageDebt.toStringAsFixed(0)],
                ['Other Debt', res.otherDebt.toStringAsFixed(0)],
                ['RSU Net After-Tax', res.rsuNetAfterTaxValue.toStringAsFixed(0)],
                ['ISO Estimated AMT', res.isoEstimatedAmt.toStringAsFixed(0)],
                ['ISO Net After-Tax', res.isoNetAfterTaxValue.toStringAsFixed(0)],
                ['Pension PV', res.pensionPv.toStringAsFixed(0)],
                ['Social Security Selected PV', res.socialSecuritySelectedPv.toStringAsFixed(0)],
                ['Social Security Optimal PV', res.socialSecurityOptimalPv.toStringAsFixed(0)],
                ['Human Capital Earnings PV', res.humanCapitalEarningsPv.toStringAsFixed(0)],
                ['Liquid Net Worth', res.liquidNetWorth.toStringAsFixed(0)],
                ['Tangible Net Worth', res.tangibleNetWorth.toStringAsFixed(0)],
                ['Comprehensive Net Worth', res.comprehensiveNetWorth.toStringAsFixed(0)],
              ],
              jsonPayload: {'inputs': input.toJson(), 'outputs': res.toJson()},
            ),
          ),
          sidebar: _buildSidebar(input, res),
          sections: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 0, label: Text('Overview')),
                    ButtonSegment(value: 1, label: Text('Assets & Comp')),
                    ButtonSegment(value: 2, label: Text('Debts & SS')),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (s) => setState(() => _tab = s.first),
                ),
                TextButton.icon(
                  onPressed: _store.resetToDefaults,
                  icon: const Icon(Icons.restart_alt, size: 16),
                  label: const Text('Reset Defaults'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_tab == 0) ..._buildOverview(res),
            if (_tab == 1) ..._buildAssetsAndComp(input, res),
            if (_tab == 2) ..._buildDebtsAndSs(input, res),
          ],
        );
      },
    );
  }

  Widget _buildSidebar(BalanceSheetInput input, BalanceSheetResult res) {
    final hc = input.humanCapital;
    final ss = input.socialSecurity;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ParameterSliderGroup(
          title: 'Human Capital',
          items: [
            ParameterSliderItem(
              id: 'hcInc',
              label: 'After-Tax Income / yr',
              value: hc.annualAfterTaxIncome,
              min: 0,
              max: 600000,
              divisions: 60,
              formatValue: _fmtK,
            ),
            ParameterSliderItem(
              id: 'hcRet',
              label: 'Target Retirement Age',
              value: hc.retirementAge.toDouble(),
              min: 45,
              max: 75,
              divisions: 30,
              formatValue: (v) => '${v.round()}',
            ),
            ParameterSliderItem(
              id: 'hcDisc',
              label: 'Real Discount Rate',
              value: hc.realDiscountRatePct,
              min: 1.0,
              max: 8.0,
              divisions: 28,
              formatValue: (v) => '${v.toStringAsFixed(2)}%',
            ),
            ParameterSliderItem(
              id: 'hcSave',
              label: 'Savings Rate',
              value: hc.savingsRatePct,
              min: 0.0,
              max: 60.0,
              divisions: 24,
              formatValue: (v) => '${v.toStringAsFixed(0)}%',
            ),
          ],
          onChanged: (id, val) {
            final nextHc = HumanCapitalInput(
              currentAge: hc.currentAge,
              retirementAge: id == 'hcRet' ? val.round() : hc.retirementAge,
              annualAfterTaxIncome: id == 'hcInc' ? val : hc.annualAfterTaxIncome,
              realEarningsGrowthPct: hc.realEarningsGrowthPct,
              realDiscountRatePct: id == 'hcDisc' ? val : hc.realDiscountRatePct,
              savingsRatePct: id == 'hcSave' ? val : hc.savingsRatePct,
            );
            _update(
              BalanceSheetInput(
                liquidAccounts: input.liquidAccounts,
                realEstate: input.realEstate,
                mortgages: input.mortgages,
                otherDebts: input.otherDebts,
                rsuGrants: input.rsuGrants,
                isoGrants: input.isoGrants,
                pensions: input.pensions,
                humanCapital: nextHc,
                socialSecurity: input.socialSecurity,
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        ParameterSliderGroup(
          title: 'Social Security Timing',
          items: [
            ParameterSliderItem(
              id: 'ssPia',
              label: 'Primary Monthly PIA',
              value: ss.primaryMonthlyPia,
              min: 0,
              max: 5500,
              divisions: 55,
              formatValue: (v) => '\$${v.toStringAsFixed(0)}',
            ),
            ParameterSliderItem(
              id: 'ssClaim',
              label: 'Primary Claim Age',
              value: ss.primaryClaimAge.toDouble(),
              min: 62,
              max: 70,
              divisions: 8,
              formatValue: (v) => 'Age ${v.round()}',
            ),
            if (ss.mode == SocialSecurityFilingMode.married)
              ParameterSliderItem(
                id: 'ssSpClaim',
                label: 'Spouse Claim Age',
                value: ss.spouseClaimAge.toDouble(),
                min: 62,
                max: 70,
                divisions: 8,
                formatValue: (v) => 'Age ${v.round()}',
              ),
          ],
          onChanged: (id, val) {
            final nextSs = BalanceSheetSsInput(
              mode: ss.mode,
              primaryAge: ss.primaryAge,
              primaryMonthlyPia: id == 'ssPia' ? val : ss.primaryMonthlyPia,
              primaryClaimAge: id == 'ssClaim' ? val.round() : ss.primaryClaimAge,
              primaryMortality: ss.primaryMortality,
              spouseAge: ss.spouseAge,
              spouseMonthlyPia: ss.spouseMonthlyPia,
              spouseClaimAge: id == 'ssSpClaim' ? val.round() : ss.spouseClaimAge,
              spouseMortality: ss.spouseMortality,
              realDiscountRatePct: ss.realDiscountRatePct,
            );
            _update(
              BalanceSheetInput(
                liquidAccounts: input.liquidAccounts,
                realEstate: input.realEstate,
                mortgages: input.mortgages,
                otherDebts: input.otherDebts,
                rsuGrants: input.rsuGrants,
                isoGrants: input.isoGrants,
                pensions: input.pensions,
                humanCapital: input.humanCapital,
                socialSecurity: nextSs,
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        Text(
          'Optimal SS PV: ${res.socialSecurityOptimalLabel} (${_fmtDollar(res.socialSecurityOptimalPv)})',
          style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  List<Widget> _buildOverview(BalanceSheetResult res) {
    final compTotal = (res.liquidAssets +
            res.netRealEstateEquity.clamp(0.0, double.infinity) +
            res.rsuNetAfterTaxValue +
            res.isoNetAfterTaxValue +
            res.pensionPv +
            res.socialSecuritySelectedPv +
            res.humanCapitalEarningsPv)
        .clamp(1.0, double.infinity);

    final slices = <DonutSlice>[
      DonutSlice(label: 'Liquid', valuePct: (res.liquidAssets / compTotal) * 100, color: AppColors.accent),
      DonutSlice(label: 'Home Equity', valuePct: (res.netRealEstateEquity.clamp(0.0, double.infinity) / compTotal) * 100, color: AppColors.positive),
      DonutSlice(label: 'RSU + ISO (net)', valuePct: ((res.rsuNetAfterTaxValue + res.isoNetAfterTaxValue) / compTotal) * 100, color: AppColors.warning),
      DonutSlice(label: 'SS + Pension PV', valuePct: ((res.socialSecuritySelectedPv + res.pensionPv) / compTotal) * 100, color: Colors.teal),
      DonutSlice(label: 'Human Capital', valuePct: (res.humanCapitalEarningsPv / compTotal) * 100, color: Colors.deepPurpleAccent),
    ].where((s) => s.valuePct > 0.1).toList();

    return [
      ScorecardGrid(
        metrics: [
          ScorecardMetric(
            title: 'Comprehensive Net Worth',
            value: _fmtDollar(res.comprehensiveNetWorth),
            subtitle: 'Includes SS, pension, eq comp & human capital',
            valueColor: AppColors.accent,
          ),
          ScorecardMetric(
            title: 'Tangible Net Worth',
            value: _fmtDollar(res.tangibleNetWorth),
            subtitle: 'Liquid + Real Estate − Total Debt',
            valueColor: AppColors.positive,
          ),
          ScorecardMetric(
            title: 'Liquid Net Worth',
            value: _fmtDollar(res.liquidNetWorth),
            subtitle: 'Liquid assets minus non-mortgage debt',
          ),
          ScorecardMetric(
            title: 'Debt Service / mo',
            value: _fmtDollar(res.monthlyDebtService),
            subtitle: 'Avg APR ${res.weightedAvgDebtRatePct.toStringAsFixed(2)}% · LTV ${(res.realEstateLtv * 100).toStringAsFixed(0)}%',
            valueColor: res.realEstateLtv > 0.80 ? AppColors.warning : AppColors.textPrimary,
          ),
        ],
      ),
      if (res.flags.isNotEmpty) ...[
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Balance Sheet & Tax Flags',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.warning),
                ),
                const SizedBox(height: 6),
                for (final f in res.flags)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('• $f', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                  ),
              ],
            ),
          ),
        ),
      ],
      const SizedBox(height: 16),
      ChartCard(
        title: 'Comprehensive Asset Composition',
        subtitle: 'Share of net household wealth across tangible, tax-deferred, and human capital sleeves',
        child: CompositionChart(
          storageId: 'balance_sheet_comp',
          slices: slices,
        ),
      ),
    ];
  }

  List<Widget> _buildAssetsAndComp(BalanceSheetInput input, BalanceSheetResult res) {
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(child: Text('Liquid Accounts', style: TextStyle(fontWeight: FontWeight.w700))),
                  TextButton.icon(onPressed: _showAddAccountDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add Account')),
                ],
              ),
              for (int i = 0; i < input.liquidAccounts.length; i++)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(input.liquidAccounts[i].name),
                  subtitle: Text(input.liquidAccounts[i].accountType.toUpperCase()),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_fmtDollar(input.liquidAccounts[i].balance), style: const TextStyle(fontWeight: FontWeight.w600)),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 17),
                        onPressed: () {
                          final next = List<LiquidAccountEntry>.from(input.liquidAccounts)..removeAt(i);
                          _update(BalanceSheetInput(
                            liquidAccounts: next,
                            realEstate: input.realEstate,
                            mortgages: input.mortgages,
                            otherDebts: input.otherDebts,
                            rsuGrants: input.rsuGrants,
                            isoGrants: input.isoGrants,
                            pensions: input.pensions,
                            humanCapital: input.humanCapital,
                            socialSecurity: input.socialSecurity,
                          ));
                        },
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(child: Text('Equity Compensation (RSUs & ISOs / AMT)', style: TextStyle(fontWeight: FontWeight.w700))),
                  TextButton.icon(onPressed: _showAddIsoDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add ISO')),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'RSU net after-tax: ${_fmtDollar(res.rsuNetAfterTaxValue)} (gross ${_fmtDollar(res.rsuGrossValue)}) · ISO bargain element: ${_fmtDollar(res.isoBargainElement)} · Simplified AMT: ${_fmtDollar(res.isoEstimatedAmt)}',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              for (int i = 0; i < input.isoGrants.length; i++)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(input.isoGrants[i].label),
                  subtitle: Text('${input.isoGrants[i].shares.toStringAsFixed(0)} sh @ \$${input.isoGrants[i].strikePrice.toStringAsFixed(2)} (FMV \$${input.isoGrants[i].sharePrice.toStringAsFixed(2)})'),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, size: 17),
                    onPressed: () {
                      final next = List<IsoGrantEntry>.from(input.isoGrants)..removeAt(i);
                      _update(BalanceSheetInput(
                        liquidAccounts: input.liquidAccounts,
                        realEstate: input.realEstate,
                        mortgages: input.mortgages,
                        otherDebts: input.otherDebts,
                        rsuGrants: input.rsuGrants,
                        isoGrants: next,
                        pensions: input.pensions,
                        humanCapital: input.humanCapital,
                        socialSecurity: input.socialSecurity,
                      ));
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildDebtsAndSs(BalanceSheetInput input, BalanceSheetResult res) {
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(child: Text('Mortgages & Other Liabilities', style: TextStyle(fontWeight: FontWeight.w700))),
                  TextButton.icon(onPressed: _showAddDebtDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add Debt')),
                ],
              ),
              for (final m in input.mortgages)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(m.name),
                  subtitle: Text('${m.annualRatePct.toStringAsFixed(2)}% · ${m.remainingMonths} mo remaining · P&I ${_fmtDollar(m.monthlyPayment)}/mo'),
                  trailing: Text(_fmtDollar(m.principalBalance), style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              for (int i = 0; i < input.otherDebts.length; i++)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(input.otherDebts[i].name),
                  subtitle: Text('${input.otherDebts[i].annualRatePct.toStringAsFixed(2)}% APR'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_fmtDollar(input.otherDebts[i].balance), style: const TextStyle(fontWeight: FontWeight.w600)),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 17),
                        onPressed: () {
                          final next = List<OtherDebtEntry>.from(input.otherDebts)..removeAt(i);
                          _update(BalanceSheetInput(
                            liquidAccounts: input.liquidAccounts,
                            realEstate: input.realEstate,
                            mortgages: input.mortgages,
                            otherDebts: next,
                            rsuGrants: input.rsuGrants,
                            isoGrants: input.isoGrants,
                            pensions: input.pensions,
                            humanCapital: input.humanCapital,
                            socialSecurity: input.socialSecurity,
                          ));
                        },
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Shared Social Security Timing (via social_security_engine.dart)', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(
                'Selected PV: ${_fmtDollar(res.socialSecuritySelectedPv)} · Optimal (${res.socialSecurityOptimalLabel}): ${_fmtDollar(res.socialSecurityOptimalPv)} · Upside: +${_fmtDollar(res.socialSecurityTimingUpsidePv)}',
                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Single'),
                    selected: input.socialSecurity.mode == SocialSecurityFilingMode.single,
                    onSelected: (_) {
                      final ss = input.socialSecurity;
                      _update(BalanceSheetInput(
                        liquidAccounts: input.liquidAccounts,
                        realEstate: input.realEstate,
                        mortgages: input.mortgages,
                        otherDebts: input.otherDebts,
                        rsuGrants: input.rsuGrants,
                        isoGrants: input.isoGrants,
                        pensions: input.pensions,
                        humanCapital: input.humanCapital,
                        socialSecurity: BalanceSheetSsInput(
                          mode: SocialSecurityFilingMode.single,
                          primaryAge: ss.primaryAge,
                          primaryMonthlyPia: ss.primaryMonthlyPia,
                          primaryClaimAge: ss.primaryClaimAge,
                          primaryMortality: ss.primaryMortality,
                          spouseAge: ss.spouseAge,
                          spouseMonthlyPia: ss.spouseMonthlyPia,
                          spouseClaimAge: ss.spouseClaimAge,
                          spouseMortality: MortalityTable.female,
                          realDiscountRatePct: ss.realDiscountRatePct,
                        ),
                      ));
                    },
                  ),
                  ChoiceChip(
                    label: const Text('Married'),
                    selected: input.socialSecurity.mode == SocialSecurityFilingMode.married,
                    onSelected: (_) {
                      final ss = input.socialSecurity;
                      _update(BalanceSheetInput(
                        liquidAccounts: input.liquidAccounts,
                        realEstate: input.realEstate,
                        mortgages: input.mortgages,
                        otherDebts: input.otherDebts,
                        rsuGrants: input.rsuGrants,
                        isoGrants: input.isoGrants,
                        pensions: input.pensions,
                        humanCapital: input.humanCapital,
                        socialSecurity: BalanceSheetSsInput(
                          mode: SocialSecurityFilingMode.married,
                          primaryAge: ss.primaryAge,
                          primaryMonthlyPia: ss.primaryMonthlyPia,
                          primaryClaimAge: ss.primaryClaimAge,
                          primaryMortality: ss.primaryMortality,
                          spouseAge: ss.spouseAge,
                          spouseMonthlyPia: ss.spouseMonthlyPia,
                          spouseClaimAge: ss.spouseClaimAge,
                          spouseMortality: ss.spouseMortality,
                          realDiscountRatePct: ss.realDiscountRatePct,
                        ),
                      ));
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ];
  }
}

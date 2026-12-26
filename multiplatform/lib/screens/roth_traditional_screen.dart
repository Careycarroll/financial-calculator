import 'package:material_ui/material_ui.dart';
import '../engine/roth_traditional_engine.dart';
import '../engine/tax_location_engine.dart';
import '../engine/tax_phase2_engine.dart';
import '../models/tool_io_envelope.dart';
import '../theme/app_theme.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/factor_charts.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/studio_templates.dart';
import '../widgets/tool_json_io_dialog.dart';

class RothTraditionalScreen extends StatefulWidget {
  const RothTraditionalScreen({super.key});

  @override
  State<RothTraditionalScreen> createState() => _RothTraditionalScreenState();
}

class _RothTraditionalScreenState extends State<RothTraditionalScreen> {
  int _tab = 0; // 0 = Roth vs. Traditional, 1 = Asset Location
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

  // Asset Location tab state (#235 Phase 1)
  double _locRothDollars = 100000;
  double _locTradDollars = 150000;
  double _locTaxableDollars = 150000;
  double _locFedOrdPct = 24.0;
  double _locFedLtcgPct = 15.0;
  double _locStatePct = 5.0;
  double _locRetOrdPct = 15.0;
  bool _locIncludeNiit = false;
  int _locHorizonYears = 25;

  // Roth Conversion Ladder state (#235 Phase 2)
  double _ladTradBalance = 400000;
  double _ladRothBalance = 50000;
  double _ladAnnualConvert = 50000;
  int _ladGapYears = 6;
  double _ladConvFedPct = 12.0;
  double _ladRmdFedPct = 24.0;

  // TLH Simulator state (#235 Phase 2)
  double _tlhBalance = 200000;
  double _tlhHarvestPct = 2.0;
  double _tlhRealizedGains = 3000;
  int _tlhHorizonYears = 15;

  Widget _buildAssetLocationTab() {
    final buckets = AccountBuckets(
      rothDollars: _locRothDollars,
      traditionalDollars: _locTradDollars,
      taxableDollars: _locTaxableDollars,
    );
    final tax = TaxProfile(
      fedOrdinaryPct: _locFedOrdPct,
      fedLtcgPct: _locFedLtcgPct,
      stateTaxPct: _locStatePct,
      retirementOrdinaryPct: _locRetOrdPct,
      includeNiit: _locIncludeNiit,
    );
    final report = AssetLocationOptimizer.optimize(
      buckets: buckets,
      candidates: AssetLocationReport.defaultCandidates(buckets.total),
      tax: tax,
      horizonYears: _locHorizonYears,
    );

    Widget sliderRow(
      String label,
      String display,
      double value,
      double min,
      double max,
      ValueChanged<double> onChanged,
    ) =>
        Row(
          children: [
            SizedBox(
              width: 132,
              child: Text(
                label,
                style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            ),
            Expanded(
              child: Slider(
                value: value.clamp(min, max),
                min: min,
                max: max,
                onChanged: onChanged,
              ),
            ),
            SizedBox(
              width: 60,
              child: Text(
                display,
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              ),
            ),
          ],
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScorecardGrid(
          metrics: [
            ScorecardMetric(
              title: 'Optimal After-Tax',
              value: _fmtK(report.optimalAfterTaxTotal),
              subtitle: '$_locHorizonYears-yr horizon',
              valueColor: AppColors.positive,
            ),
            ScorecardMetric(
              title: 'Naive Pro-Rata',
              value: _fmtK(report.naiveAfterTaxTotal),
              subtitle: 'Equal split across buckets',
            ),
            ScorecardMetric(
              title: 'Tax-Location Advantage',
              value: '+${_fmtK(report.dollarAdvantage)}',
              subtitle: 'After-tax wealth gain',
              valueColor: AppColors.accent,
            ),
            ScorecardMetric(
              title: 'Annual Alpha',
              value: '+${report.bpsPerYearAdvantage.toStringAsFixed(1)} bps/yr',
              subtitle:
                  'Ord ${(tax.effectiveOrdinaryRate * 100).toStringAsFixed(1)}% · LTCG ${(tax.effectiveLtcgRate * 100).toStringAsFixed(1)}%',
              valueColor: AppColors.positive,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Account Buckets & Flat Tax Rates',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                sliderRow('Roth Balance', _fmtK(_locRothDollars), _locRothDollars, 0, 500000, (v) => setState(() => _locRothDollars = v)),
                sliderRow('Traditional / IRA', _fmtK(_locTradDollars), _locTradDollars, 0, 500000, (v) => setState(() => _locTradDollars = v)),
                sliderRow('Taxable Balance', _fmtK(_locTaxableDollars), _locTaxableDollars, 0, 500000, (v) => setState(() => _locTaxableDollars = v)),
                sliderRow('Fed Ordinary %', '${_locFedOrdPct.toStringAsFixed(1)}%', _locFedOrdPct, 0, 37, (v) => setState(() => _locFedOrdPct = v)),
                sliderRow('Fed LTCG / Div %', '${_locFedLtcgPct.toStringAsFixed(1)}%', _locFedLtcgPct, 0, 20, (v) => setState(() => _locFedLtcgPct = v)),
                sliderRow('State Tax %', '${_locStatePct.toStringAsFixed(1)}%', _locStatePct, 0, 15, (v) => setState(() => _locStatePct = v)),
                sliderRow('Ret. Ordinary %', '${_locRetOrdPct.toStringAsFixed(1)}%', _locRetOrdPct, 0, 37, (v) => setState(() => _locRetOrdPct = v)),
                sliderRow('Horizon (yrs)', '$_locHorizonYears yrs', _locHorizonYears.toDouble(), 5, 45, (v) => setState(() => _locHorizonYears = v.round())),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Include 3.8% NIIT surtax (high-income taxable)'),
                  value: _locIncludeNiit,
                  onChanged: (v) => setState(() => _locIncludeNiit = v),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        AnalyticsTableCard(
          title: 'Recommended Asset Location Across Account Types',
          columns: const [
            DataColumn(label: Text('Asset Class')),
            DataColumn(label: Text('Primary Bucket')),
            DataColumn(label: Text('Roth'), numeric: true),
            DataColumn(label: Text('Traditional'), numeric: true),
            DataColumn(label: Text('Taxable'), numeric: true),
            DataColumn(label: Text('Drag (bps/yr)'), numeric: true),
          ],
          rows: [
            for (final p in report.placements)
              DataRow(
                cells: [
                  DataCell(Text(p.asset.label, style: const TextStyle(fontWeight: FontWeight.w600))),
                  DataCell(Text(p.primaryBucket, style: const TextStyle(color: AppColors.accent, fontWeight: FontWeight.w700))),
                  DataCell(Text(_fmtK(p.rothDollars))),
                  DataCell(Text(_fmtK(p.traditionalDollars))),
                  DataCell(Text(_fmtK(p.taxableDollars))),
                  DataCell(Text(p.annualDragBps.toStringAsFixed(0))),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildRothLadderTab() {
    final report = RothConversionPlanner.simulate(
      startingTraditional: _ladTradBalance,
      startingRoth: _ladRothBalance,
      annualConversionDollars: _ladAnnualConvert,
      gapYears: _ladGapYears,
      expectedReturnPct: _nominalReturnPct,
      conversionFedRatePct: _ladConvFedPct,
      futureRmdFedRatePct: _ladRmdFedPct,
      stateTaxPct: _locStatePct,
    );

    Widget sliderRow(
      String label,
      String display,
      double value,
      double min,
      double max,
      ValueChanged<double> onChanged,
    ) =>
        Row(
          children: [
            SizedBox(
              width: 140,
              child: Text(
                label,
                style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            ),
            Expanded(
              child: Slider(
                value: value.clamp(min, max),
                min: min,
                max: max,
                onChanged: onChanged,
              ),
            ),
            SizedBox(
              width: 64,
              child: Text(
                display,
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              ),
            ),
          ],
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScorecardGrid(
          metrics: [
            ScorecardMetric(
              title: 'Total Converted',
              value: _fmtK(report.totalConverted),
              subtitle: 'Over $_ladGapYears gap year(s)',
              valueColor: AppColors.accent,
            ),
            ScorecardMetric(
              title: 'Spendable w/ Ladder',
              value: _fmtK(report.endingSpendableWithLadder),
              subtitle: 'After-tax end of window',
              valueColor: AppColors.positive,
            ),
            ScorecardMetric(
              title: 'No-Conversion Baseline',
              value: _fmtK(report.endingSpendableWithoutLadder),
              subtitle: 'All taxed at future RMD rate',
            ),
            ScorecardMetric(
              title: 'Net Tax Saved',
              value:
                  '${report.lifetimeTaxSaved >= 0 ? '+' : '-'}${_fmtK(report.lifetimeTaxSaved.abs())}',
              subtitle: 'vs. doing no conversions',
              valueColor: report.lifetimeTaxSaved >= 0
                  ? AppColors.positive
                  : AppColors.negative,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Conversion Ladder Parameters',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                sliderRow('Starting Trad IRA', _fmtK(_ladTradBalance), _ladTradBalance, 0, 1500000, (v) => setState(() => _ladTradBalance = v)),
                sliderRow('Starting Roth', _fmtK(_ladRothBalance), _ladRothBalance, 0, 1000000, (v) => setState(() => _ladRothBalance = v)),
                sliderRow('Annual Conversion', _fmtK(_ladAnnualConvert), _ladAnnualConvert, 0, 200000, (v) => setState(() => _ladAnnualConvert = v)),
                sliderRow('Gap Years', '$_ladGapYears yrs', _ladGapYears.toDouble(), 1, 20, (v) => setState(() => _ladGapYears = v.round())),
                sliderRow('Conv. Fed Rate', '${_ladConvFedPct.toStringAsFixed(0)}%', _ladConvFedPct, 0, 37, (v) => setState(() => _ladConvFedPct = v)),
                sliderRow('Future RMD Rate', '${_ladRmdFedPct.toStringAsFixed(0)}%', _ladRmdFedPct, 0, 37, (v) => setState(() => _ladRmdFedPct = v)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        AnalyticsTableCard(
          title: 'Year-by-Year Conversion Schedule',
          columns: const [
            DataColumn(label: Text('Year')),
            DataColumn(label: Text('Start Trad'), numeric: true),
            DataColumn(label: Text('Converted'), numeric: true),
            DataColumn(label: Text('Tax Paid'), numeric: true),
            DataColumn(label: Text('End Trad'), numeric: true),
            DataColumn(label: Text('End Roth'), numeric: true),
          ],
          rows: [
            for (final r in report.schedule)
              DataRow(
                cells: [
                  DataCell(Text('Year ${r.year}')),
                  DataCell(Text(_fmtK(r.startTraditional))),
                  DataCell(Text(_fmtK(r.converted))),
                  DataCell(Text(_fmtK(r.taxPaid))),
                  DataCell(Text(_fmtK(r.endTraditional))),
                  DataCell(Text(_fmtK(r.endRoth))),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildTlhTab() {
    final report = TaxLossHarvestingSimulator.simulate(
      taxableBalance: _tlhBalance,
      expectedReturnPct: _nominalReturnPct,
      annualHarvestPct: _tlhHarvestPct,
      annualRealizedGains: _tlhRealizedGains,
      fedOrdinaryPct: _locFedOrdPct,
      fedLtcgPct: _locFedLtcgPct,
      stateTaxPct: _locStatePct,
      horizonYears: _tlhHorizonYears,
    );

    Widget sliderRow(
      String label,
      String display,
      double value,
      double min,
      double max,
      ValueChanged<double> onChanged,
    ) =>
        Row(
          children: [
            SizedBox(
              width: 140,
              child: Text(
                label,
                style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            ),
            Expanded(
              child: Slider(
                value: value.clamp(min, max),
                min: min,
                max: max,
                onChanged: onChanged,
              ),
            ),
            SizedBox(
              width: 64,
              child: Text(
                display,
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              ),
            ),
          ],
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScorecardGrid(
          metrics: [
            ScorecardMetric(
              title: 'Total Tax Saved',
              value: _fmtK(report.totalTaxSaved),
              subtitle: '$_tlhHorizonYears-yr cumulative',
              valueColor: AppColors.positive,
            ),
            ScorecardMetric(
              title: 'Annualized Alpha',
              value: '+${report.annualizedAlphaBps.toStringAsFixed(0)} bps/yr',
              subtitle: 'Approx. tax-harvesting yield',
              valueColor: AppColors.accent,
            ),
            ScorecardMetric(
              title: 'Losses Harvested',
              value: _fmtK(report.totalLossesHarvested),
              subtitle: '\$3k/yr ordinary offset cap',
            ),
            ScorecardMetric(
              title: 'Ending Carryforward',
              value: _fmtK(report.endingCarryforward),
              subtitle: 'Available for future gains',
            ),
          ],
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Tax-Loss Harvesting Parameters',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                sliderRow('Taxable Balance', _fmtK(_tlhBalance), _tlhBalance, 10000, 1500000, (v) => setState(() => _tlhBalance = v)),
                sliderRow('Annual Harvest %', '${_tlhHarvestPct.toStringAsFixed(1)}%', _tlhHarvestPct, 0, 8, (v) => setState(() => _tlhHarvestPct = v)),
                sliderRow('Realized Gains/yr', _fmtK(_tlhRealizedGains), _tlhRealizedGains, 0, 50000, (v) => setState(() => _tlhRealizedGains = v)),
                sliderRow('Horizon (yrs)', '$_tlhHorizonYears yrs', _tlhHorizonYears.toDouble(), 1, 35, (v) => setState(() => _tlhHorizonYears = v.round())),
                const SizedBox(height: 8),
                Text(
                  report.washSaleNote,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontStyle: FontStyle.italic,
                    color: AppColors.warning,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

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

    final ioButton = ToolJsonIoButton(
      toolId: 'roth_traditional',
      buildExportEnvelope: () => ToolIoEnvelope.now(
        tool: 'roth_traditional',
        inputs: {
          'activeTab': _tab,
          'grossSalary': _grossSalary,
          'stateTaxPct': _stateTaxPct,
          'yearsToRetirement': _yearsToRetirement,
          'annualContribution': _annualContribution,
          'retirementTaxPct': _retirementTaxPct,
          'nominalReturnPct': _nominalReturnPct,
          'inflationPct': _inflationPct,
          'locRothDollars': _locRothDollars,
          'locTradDollars': _locTradDollars,
          'locTaxableDollars': _locTaxableDollars,
          'locFedOrdPct': _locFedOrdPct,
          'locFedLtcgPct': _locFedLtcgPct,
          'locStatePct': _locStatePct,
          'locRetOrdPct': _locRetOrdPct,
          'locIncludeNiit': _locIncludeNiit,
          'locHorizonYears': _locHorizonYears,
          'ladTradBalance': _ladTradBalance,
          'ladRothBalance': _ladRothBalance,
          'ladAnnualConvert': _ladAnnualConvert,
          'ladGapYears': _ladGapYears,
          'ladConvFedPct': _ladConvFedPct,
          'ladRmdFedPct': _ladRmdFedPct,
          'tlhBalance': _tlhBalance,
          'tlhHarvestPct': _tlhHarvestPct,
          'tlhRealizedGains': _tlhRealizedGains,
          'tlhHorizonYears': _tlhHorizonYears,
        },
      ),
      onImportEnvelope: (env) {
        final inp = env.inputs;
        setState(() {
          _tab = (inp['activeTab'] as num?)?.toInt() ?? _tab;
          _grossSalary = (inp['grossSalary'] as num?)?.toDouble() ?? _grossSalary;
          _stateTaxPct = (inp['stateTaxPct'] as num?)?.toDouble() ?? _stateTaxPct;
          _yearsToRetirement = (inp['yearsToRetirement'] as num?)?.toInt() ?? _yearsToRetirement;
          _annualContribution = (inp['annualContribution'] as num?)?.toDouble() ?? _annualContribution;
          _retirementTaxPct = (inp['retirementTaxPct'] as num?)?.toDouble() ?? _retirementTaxPct;
          _nominalReturnPct = (inp['nominalReturnPct'] as num?)?.toDouble() ?? _nominalReturnPct;
          _inflationPct = (inp['inflationPct'] as num?)?.toDouble() ?? _inflationPct;
          _locRothDollars = (inp['locRothDollars'] as num?)?.toDouble() ?? _locRothDollars;
          _locTradDollars = (inp['locTradDollars'] as num?)?.toDouble() ?? _locTradDollars;
          _locTaxableDollars = (inp['locTaxableDollars'] as num?)?.toDouble() ?? _locTaxableDollars;
          _locFedOrdPct = (inp['locFedOrdPct'] as num?)?.toDouble() ?? _locFedOrdPct;
          _locFedLtcgPct = (inp['locFedLtcgPct'] as num?)?.toDouble() ?? _locFedLtcgPct;
          _locStatePct = (inp['locStatePct'] as num?)?.toDouble() ?? _locStatePct;
          _locRetOrdPct = (inp['locRetOrdPct'] as num?)?.toDouble() ?? _locRetOrdPct;
          _locIncludeNiit = (inp['locIncludeNiit'] as bool?) ?? _locIncludeNiit;
          _locHorizonYears = (inp['locHorizonYears'] as num?)?.toInt() ?? _locHorizonYears;
          _ladTradBalance = (inp['ladTradBalance'] as num?)?.toDouble() ?? _ladTradBalance;
          _ladRothBalance = (inp['ladRothBalance'] as num?)?.toDouble() ?? _ladRothBalance;
          _ladAnnualConvert = (inp['ladAnnualConvert'] as num?)?.toDouble() ?? _ladAnnualConvert;
          _ladGapYears = (inp['ladGapYears'] as num?)?.toInt() ?? _ladGapYears;
          _ladConvFedPct = (inp['ladConvFedPct'] as num?)?.toDouble() ?? _ladConvFedPct;
          _ladRmdFedPct = (inp['ladRmdFedPct'] as num?)?.toDouble() ?? _ladRmdFedPct;
          _tlhBalance = (inp['tlhBalance'] as num?)?.toDouble() ?? _tlhBalance;
          _tlhHarvestPct = (inp['tlhHarvestPct'] as num?)?.toDouble() ?? _tlhHarvestPct;
          _tlhRealizedGains = (inp['tlhRealizedGains'] as num?)?.toDouble() ?? _tlhRealizedGains;
          _tlhHorizonYears = (inp['tlhHorizonYears'] as num?)?.toInt() ?? _tlhHorizonYears;
        });
      },
    );
    return StudioScaffold(
      title: 'Roth vs. Traditional Tax Analyzer',
      subtitle:
          'Compare Roth vs. Traditional, optimize Asset Location, plan Roth Conversion Ladders & simulate TLH.',
      jsonIoButton: ioButton,
      exportButton: ExportMenuButton(
        buildPayload: () => ExportPayload(
          baseFileName: 'roth_vs_traditional_tax',
          csvHeaders: const ['Metric', 'Value'],
          csvRows: [
            ['Active Tab', '$_tab'],
            ['Trad Ladder Start', _ladTradBalance.toStringAsFixed(0)],
            ['Roth Ladder Start', _ladRothBalance.toStringAsFixed(0)],
            ['Annual Convert', _ladAnnualConvert.toStringAsFixed(0)],
            ['TLH Balance', _tlhBalance.toStringAsFixed(0)],
          ],
          jsonPayload: {
            'activeTab': _tab,
            'ladTradBalance': _ladTradBalance,
            'ladRothBalance': _ladRothBalance,
            'ladAnnualConvert': _ladAnnualConvert,
            'ladGapYears': _ladGapYears,
            'tlhBalance': _tlhBalance,
            'tlhHarvestPct': _tlhHarvestPct,
          },
        ),
      ),
      sections: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<int>(
                segments: const [
                  ButtonSegment(
                    value: 0,
                    label: Text('Roth vs. Trad'),
                    icon: Icon(Icons.compare_arrows, size: 15),
                  ),
                  ButtonSegment(
                    value: 1,
                    label: Text('Asset Location'),
                    icon: Icon(Icons.account_balance_wallet_outlined, size: 15),
                  ),
                  ButtonSegment(
                    value: 2,
                    label: Text('Roth Ladder'),
                    icon: Icon(Icons.stairs_outlined, size: 15),
                  ),
                  ButtonSegment(
                    value: 3,
                    label: Text('TLH Sim'),
                    icon: Icon(Icons.savings_outlined, size: 15),
                  ),
                ],
                selected: {_tab},
                onSelectionChanged: (s) => setState(() => _tab = s.first),
              ),
              const SizedBox(height: 16),
              if (_tab == 1)
                _buildAssetLocationTab()
              else if (_tab == 2)
                _buildRothLadderTab()
              else if (_tab == 3)
                _buildTlhTab()
              else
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
                      CustomizableDashboardGrid(
                        storageKey: 'roth_traditional_main',
                        items: [
                          DashboardItem(
                            id: 'rt_wealth_chart',
                            title: 'After-Tax Spendable Wealth',
                            defaultFullWidth: true,
                            defaultRows: 10,
                            preferredAspectRatio: 2.3,
                            child: ChartCard(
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
                          ),
                          DashboardItem(
                            id: 'rt_sensitivity_table',
                            title: 'Retirement Tax Rate Sensitivity',
                            defaultSpan: 6,
                            defaultRows: 8,
                            canAutoFit: true,
                            child: AnalyticsTableCard(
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
                          ),
                          const DashboardItem(
                            id: 'rt_concepts',
                            title: 'How to Decide: Key Concepts',
                            defaultSpan: 6,
                            defaultRows: 9,
                            canAutoFit: true,
                            child: Card(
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
                          ),
                        ],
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
      ],
    );
  }
}

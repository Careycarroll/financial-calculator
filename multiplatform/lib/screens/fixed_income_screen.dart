import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/fixed_income_engine.dart';
import '../models/formula_trace.dart';
import '../models/tool_io_envelope.dart';
import '../theme/app_theme.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/factor_charts.dart';
import '../widgets/studio_templates.dart';
import '../widgets/tool_json_io_dialog.dart';

class FixedIncomeScreen extends StatefulWidget {
  const FixedIncomeScreen({super.key});

  @override
  State<FixedIncomeScreen> createState() => _FixedIncomeScreenState();
}

class _FixedIncomeScreenState extends State<FixedIncomeScreen> {
  double _faceValue = 1000.0;
  double _couponPct = 4.50;
  double _ytmPct = 4.80;
  double _maturityYears = 10.0;
  double _inflationPct = 2.50;
  BondTaxTreatment _taxTreatment = BondTaxTreatment.treasury;
  double _fedTaxPct = 24.0;
  double _stateTaxPct = 5.0;
  double _holdingYears = 5.0;
  double _reinvestPct = 4.25;
  double _exitYieldPct = 4.50;
  LadderPreset _ladderPreset = LadderPreset.single;
  double _immunizationYears = 7.0;
  CouponFrequency _frequency = CouponFrequency.semiAnnual;
  YieldCurvePreset _curvePreset = YieldCurvePreset.normal;

  final GlobalKey _pageCaptureKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final res = analyzeFixedIncomeBond(
      faceValue: _faceValue,
      couponRate: _couponPct / 100.0,
      ytm: _ytmPct / 100.0,
      maturityYears: _maturityYears,
      inflationRate: _inflationPct / 100.0,
      taxTreatment: _taxTreatment,
      fedTaxRate: _fedTaxPct / 100.0,
      stateTaxRate: _stateTaxPct / 100.0,
      holdingYears: _holdingYears,
      reinvestmentRate: _reinvestPct / 100.0,
      exitYield: _exitYieldPct / 100.0,
      ladderPreset: _ladderPreset,
      immunizationHorizonYears: _immunizationYears,
      frequency: _frequency,
      curvePreset: _curvePreset,
    );

    final pctOfPar = _faceValue > 0 ? (res.price / _faceValue) * 100.0 : 100.0;

    return StudioScaffold(
      captureKey: _pageCaptureKey,
      title: 'Fixed Income & Bond Analytics',
      subtitle:
          '${_maturityYears.toInt()}Y Bond · ${_couponPct.toStringAsFixed(2)}% Coupon · ${_ytmPct.toStringAsFixed(2)}% YTM · ${_frequency.label}',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'fixed_income',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'fixed_income',
            inputs: {
              'faceValue': _faceValue,
              'couponPct': _couponPct,
              'ytmPct': _ytmPct,
              'maturityYears': _maturityYears,
              'inflationPct': _inflationPct,
              'fedTaxPct': _fedTaxPct,
              'stateTaxPct': _stateTaxPct,
              'holdingYears': _holdingYears,
              'reinvestPct': _reinvestPct,
              'exitYieldPct': _exitYieldPct,
              'immunizationYears': _immunizationYears,
            },
          ),
          onImportEnvelope: (env) {
            final inp = env.inputs;
            setState(() {
              _faceValue = (inp['faceValue'] as num?)?.toDouble() ?? _faceValue;
              _couponPct = (inp['couponPct'] as num?)?.toDouble() ?? _couponPct;
              _ytmPct = (inp['ytmPct'] as num?)?.toDouble() ?? _ytmPct;
              _maturityYears = (inp['maturityYears'] as num?)?.toDouble() ?? _maturityYears;
              _inflationPct = (inp['inflationPct'] as num?)?.toDouble() ?? _inflationPct;
              _fedTaxPct = (inp['fedTaxPct'] as num?)?.toDouble() ?? _fedTaxPct;
              _stateTaxPct = (inp['stateTaxPct'] as num?)?.toDouble() ?? _stateTaxPct;
              _holdingYears = (inp['holdingYears'] as num?)?.toDouble() ?? _holdingYears;
              _reinvestPct = (inp['reinvestPct'] as num?)?.toDouble() ?? _reinvestPct;
              _exitYieldPct = (inp['exitYieldPct'] as num?)?.toDouble() ?? _exitYieldPct;
              _immunizationYears = (inp['immunizationYears'] as num?)?.toDouble() ?? _immunizationYears;
            });
          },
        ),
        exportButton: ExportMenuButton(
          buildPayload: () => ExportPayload(
            baseFileName: 'fixed_income_${_maturityYears.toInt()}y',
            pngBoundaryKey: _pageCaptureKey,
            csvHeaders: const [
              'Period',
              'Years',
              'Coupon',
              'Principal',
              'Total_CF',
              'Present_Value',
            ],
            csvRows: [
              for (final cf in res.cashFlows)
                [
                  '${cf.period}',
                  cf.timeYears.toStringAsFixed(2),
                  cf.coupon.toStringAsFixed(2),
                  cf.principal.toStringAsFixed(2),
                  cf.totalCashFlow.toStringAsFixed(2),
                  cf.presentValue.toStringAsFixed(2),
                ],
            ],
            jsonPayload: {
              'price': res.price,
              'ytm': res.ytm,
              'macaulayDuration': res.macaulayDuration,
              'modifiedDuration': res.modifiedDuration,
              'dv01': res.dv01,
              'convexity': res.convexity,
            },
          ),
        ),
      sidebar: _buildSidebar(),
      sections: [
        _buildScorecards(res, pctOfPar),
        CustomizableDashboardGrid(
          storageKey: 'fixed_income_main',
          items: [
            DashboardItem(
              id: 'fi_pre_post',
              title: 'Pre- vs. Post-Inflation Yield',
              defaultSpan: 6,
              defaultRows: 6,
              canAutoFit: true,
              child: _buildPrePostInflationCard(res),
            ),
            if (res.taxSummary != null)
              DashboardItem(
                id: 'fi_tax_equiv',
                title: 'Tax-Equivalent Yield',
                defaultSpan: 6,
                defaultRows: 6,
                canAutoFit: true,
                child: _buildTaxEquivalentCard(res.taxSummary!),
              ),
            if (res.horizonResult != null)
              DashboardItem(
                id: 'fi_horizon',
                title: 'Horizon Total Return',
                defaultSpan: 6,
                defaultRows: 7,
                canAutoFit: true,
                child: _buildHorizonCard(res.horizonResult!),
              ),
            if (res.ladderSummary != null)
              DashboardItem(
                id: 'fi_ladder',
                title: 'Bond Ladder Summary',
                defaultSpan: 6,
                defaultRows: 7,
                canAutoFit: true,
                child: _buildLadderCard(res.ladderSummary!),
              ),
            DashboardItem(
              id: 'fi_term_structure',
              title: 'Yield Curve / Term Structure',
              defaultSpan: 6,
              defaultRows: 10,
              preferredAspectRatio: 1.9,
              child: _buildTermStructureChart(res),
            ),
            DashboardItem(
              id: 'fi_yield_shock_chart',
              title: 'Price vs. Yield Shock Curve',
              defaultSpan: 6,
              defaultRows: 10,
              preferredAspectRatio: 1.9,
              child: _buildYieldShockChart(res),
            ),
            DashboardItem(
              id: 'fi_yield_shock_table',
              title: 'Yield Shock Table',
              defaultSpan: 6,
              defaultRows: 7,
              canAutoFit: true,
              child: _buildYieldShockTable(res),
            ),
            DashboardItem(
              id: 'fi_krd',
              title: 'Key Rate Durations',
              defaultSpan: 6,
              defaultRows: 7,
              canAutoFit: true,
              child: _buildKrdSection(res),
            ),
            DashboardItem(
              id: 'fi_curve_scenarios',
              title: 'Curve Scenario Table',
              defaultSpan: 6,
              defaultRows: 7,
              canAutoFit: true,
              child: _buildCurveScenariosTable(res),
            ),
            DashboardItem(
              id: 'fi_cash_flows',
              title: 'Cash Flow Schedule',
              defaultSpan: 6,
              defaultRows: 8,
              canAutoFit: true,
              child: _buildCashFlowTable(res),
            ),
          ],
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
            const Text(
              'Bond & Curve Configuration',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            ParameterSliderGroup(
              title: 'Bond Terms',
              infoText: 'Adjust Face Value, Coupon Rate, Yield to Maturity, and Maturity to price the bond and recompute Duration, Convexity, and Key Rate Durations.',
              items: [
                ParameterSliderItem(
                  id: 'face',
                  label: 'Face Value (\$)',
                  value: _faceValue,
                  min: 100,
                  max: 10000,
                  divisions: 99,
                  formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                ),
                ParameterSliderItem(
                  id: 'coupon',
                  label: 'Coupon Rate (%)',
                  value: _couponPct,
                  min: 0.0,
                  max: 12.0,
                  divisions: 48,
                  formatValue: (v) => '${v.toStringAsFixed(2)}%',
                ),
                ParameterSliderItem(
                  id: 'ytm',
                  label: 'Yield to Maturity (%)',
                  value: _ytmPct,
                  min: 0.5,
                  max: 12.0,
                  divisions: 46,
                  formatValue: (v) => '${v.toStringAsFixed(2)}%',
                ),
                ParameterSliderItem(
                  id: 'mat',
                  label: 'Maturity (Years)',
                  value: _maturityYears,
                  min: 1.0,
                  max: 30.0,
                  divisions: 29,
                  formatValue: (v) => '${v.toInt()} yrs',
                ),
                ParameterSliderItem(
                  id: 'infl',
                  label: 'Expected Inflation (%)',
                  value: _inflationPct,
                  min: 0.0,
                  max: 10.0,
                  divisions: 40,
                  formatValue: (v) => '${v.toStringAsFixed(2)}%',
                ),
              ],
              onChanged: (id, val) => setState(() {
                if (id == 'face') _faceValue = val;
                if (id == 'coupon') _couponPct = val;
                if (id == 'ytm') _ytmPct = val;
                if (id == 'mat') _maturityYears = val;
                if (id == 'infl') _inflationPct = val;
              }),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Flexible(
                  child: Text(
                    'Coupon Frequency',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                const InfoBubbleIcon(
                  title: 'Coupon Frequency',
                  message: 'US Treasuries & Corporates typically pay Semi-Annual coupons; European bonds often pay Annual.',
                  size: 13,
                ),
              ],
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<CouponFrequency>(
              isExpanded: true,
              initialValue: _frequency,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: CouponFrequency.values
                  .map((f) => DropdownMenuItem(value: f, child: Text(f.label)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _frequency = v);
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Flexible(
                  child: Text(
                    'Yield Curve Regime',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                const InfoBubbleIcon(
                  title: 'Yield Curve Regime',
                  message: 'Bootstraps zero-coupon Spot and 1Y Forward curves from the selected Treasury Par curve shape.',
                  size: 13,
                ),
              ],
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<YieldCurvePreset>(
              isExpanded: true,
              initialValue: _curvePreset,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: YieldCurvePreset.values
                  .map((p) => DropdownMenuItem(value: p, child: Text(p.label)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _curvePreset = v);
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Flexible(
                  child: Text(
                    'Bond Tax Regime',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                const InfoBubbleIcon(
                  title: 'Bond Tax Treatment',
                  message: 'US Treasuries are exempt from State/Local income taxes. In-State Municipal bonds are exempt from both Federal & State income taxes. Corporate bonds are taxed at both.',
                  size: 13,
                ),
              ],
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<BondTaxTreatment>(
              isExpanded: true,
              initialValue: _taxTreatment,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: BondTaxTreatment.values
                  .map((t) => DropdownMenuItem(value: t, child: Text(t.label)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _taxTreatment = v);
              },
            ),
            const SizedBox(height: 12),
            ParameterSliderGroup(
              title: 'Tax Brackets & Horizon',
              items: [
                ParameterSliderItem(
                  id: 'fed',
                  label: 'Federal Tax (%)',
                  value: _fedTaxPct,
                  min: 0,
                  max: 37,
                  divisions: 37,
                  formatValue: (v) => '${v.toInt()}%',
                ),
                ParameterSliderItem(
                  id: 'state',
                  label: 'State/Local Tax (%)',
                  value: _stateTaxPct,
                  min: 0,
                  max: 14,
                  divisions: 28,
                  formatValue: (v) => '${v.toStringAsFixed(1)}%',
                ),
                ParameterSliderItem(
                  id: 'hold',
                  label: 'Holding Period (Yrs)',
                  value: _holdingYears.clamp(1.0, _maturityYears),
                  min: 1.0,
                  max: _maturityYears,
                  divisions: math.max(1, (_maturityYears - 1).round()),
                  formatValue: (v) => '${v.toStringAsFixed(0)} yrs',
                ),
                ParameterSliderItem(
                  id: 'reinv',
                  label: 'Reinvestment Rate (%)',
                  value: _reinvestPct,
                  min: 0.0,
                  max: 12.0,
                  divisions: 48,
                  formatValue: (v) => '${v.toStringAsFixed(2)}%',
                ),
                ParameterSliderItem(
                  id: 'exit',
                  label: 'Exit Yield (%)',
                  value: _exitYieldPct,
                  min: 0.5,
                  max: 12.0,
                  divisions: 46,
                  formatValue: (v) => '${v.toStringAsFixed(2)}%',
                ),
              ],
              onChanged: (id, val) => setState(() {
                if (id == 'fed') _fedTaxPct = val;
                if (id == 'state') _stateTaxPct = val;
                if (id == 'hold') _holdingYears = val;
                if (id == 'reinv') _reinvestPct = val;
                if (id == 'exit') _exitYieldPct = val;
              }),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Flexible(
                  child: Text(
                    'Ladder / Barbell Strategy',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                const InfoBubbleIcon(
                  title: 'Ladder / Barbell & Immunization',
                  message: 'Compare a 1-5-10Y Ladder or 2Y-30Y Barbell against a target liability horizon for duration immunization.',
                  size: 13,
                ),
              ],
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<LadderPreset>(
              isExpanded: true,
              initialValue: _ladderPreset,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: LadderPreset.values
                  .map((l) => DropdownMenuItem(value: l, child: Text(l.label)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _ladderPreset = v);
              },
            ),
            if (_ladderPreset != LadderPreset.single) ...[
              const SizedBox(height: 10),
              ParameterSliderGroup(
                title: 'Immunization Target',
                items: [
                  ParameterSliderItem(
                    id: 'imm',
                    label: 'Liability Horizon',
                    value: _immunizationYears,
                    min: 1.0,
                    max: 20.0,
                    divisions: 19,
                    formatValue: (v) => '${v.toInt()} yrs',
                  ),
                ],
                onChanged: (_, val) => setState(() => _immunizationYears = val),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildScorecards(FixedIncomeResult res, double pctOfPar) {
    final parStatus = pctOfPar > 100.05
        ? 'Premium'
        : (pctOfPar < 99.95 ? 'Discount' : 'Par');
    return ScorecardGrid(
      metrics: [
        ScorecardMetric(
          title: 'Bond Price',
          value: '\$${res.price.toStringAsFixed(2)}',
          subtitle: '${pctOfPar.toStringAsFixed(2)}% of Par ($parStatus)',
          valueColor: pctOfPar >= 100 ? AppColors.positive : AppColors.accent,
          infoText: 'Present value of all future coupons and principal discounted at YTM.',
        ),
        ScorecardMetric(
          title: 'Modified Duration',
          value: '${res.modifiedDuration.toStringAsFixed(2)} yrs',
          subtitle: 'Macaulay: ${res.macaulayDuration.toStringAsFixed(2)} yrs',
          valueColor: AppColors.accent,
          infoText: 'Approximate % price change for a 100 bps (1%) parallel shift in yields.',
          traceBuilder: () => FormulaCatalog.fromCatalog(
            metric: 'modifiedDuration',
            value: '${res.modifiedDuration.toStringAsFixed(2)} yrs',
            terms: {
              'D_mac': '${res.macaulayDuration.toStringAsFixed(3)} yrs',
              'y': '${_ytmPct.toStringAsFixed(2)}%',
              'k': '${_frequency.periodsPerYear}',
            },
          )!,
        ),
        ScorecardMetric(
          title: 'DV01 (Dollar Duration)',
          value: '\$${res.dv01.toStringAsFixed(3)}',
          subtitle: 'Price change per +1 bp yield',
          valueColor: AppColors.warning,
        ),
        ScorecardMetric(
          title: 'Convexity',
          value: res.convexity.toStringAsFixed(2),
          subtitle: 'Positive curvature cushions rate hikes',
          infoText: 'Second-order price sensitivity: higher positive convexity means bond price rises faster when yields fall than it drops when yields rise.',
          traceBuilder: () => FormulaCatalog.fromCatalog(
            metric: 'convexity',
            value: res.convexity.toStringAsFixed(2),
            terms: {
              'P': '\$${res.price.toStringAsFixed(2)}',
              'y': '${_ytmPct.toStringAsFixed(2)}%',
              'k': '${_frequency.periodsPerYear}',
            },
          )!,
        ),
      ],
    );
  }

  Widget _buildPrePostInflationCard(FixedIncomeResult res) {
    final nomNetGain = res.totalNominalProceeds - res.price;
    final realNetGain = res.totalRealProceeds - res.price;
    final inflErosion = res.totalNominalProceeds - res.totalRealProceeds;
    return AnalyticsTableCard(
      title:
          'Total Bond Output — Pre- vs. Post-Inflation (${_inflationPct.toStringAsFixed(2)}% CPI)',
      infoText: 'Compares total nominal dollars received (coupons + principal) against real inflation-adjusted purchasing power in today\'s dollars.',
      columns: const [
        DataColumn(label: Text('Metric')),
        DataColumn(label: Text('Pre-Inflation (Nominal)'), numeric: true),
        DataColumn(label: Text('Post-Inflation (Real)'), numeric: true),
        DataColumn(label: Text('Inflation Impact'), numeric: true),
      ],
      rows: [
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Total Payout (Coupons + Principal)',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text(
                '\$${res.totalNominalProceeds.toStringAsFixed(2)}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text(
                '\$${res.totalRealProceeds.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ),
            DataCell(
              Text(
                '-\$${inflErosion.toStringAsFixed(2)}',
                style: const TextStyle(color: AppColors.negative),
              ),
            ),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Net Gain Over Purchase Price',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text(
                '${nomNetGain >= 0 ? '+' : ''}\$${nomNetGain.toStringAsFixed(2)}',
                style: TextStyle(
                  color: nomNetGain >= 0
                      ? AppColors.positive
                      : AppColors.negative,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            DataCell(
              Text(
                '${realNetGain >= 0 ? '+' : ''}\$${realNetGain.toStringAsFixed(2)}',
                style: TextStyle(
                  color: realNetGain >= 0
                      ? AppColors.positive
                      : AppColors.negative,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            DataCell(
              Text(
                '-\$${inflErosion.toStringAsFixed(2)}',
                style: const TextStyle(color: AppColors.negative),
              ),
            ),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Annualized Yield (YTM vs. Real Fisher)',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(Text('${(res.ytm * 100).toStringAsFixed(2)}%')),
            DataCell(
              Text(
                '${(res.realYtm * 100).toStringAsFixed(2)}%',
                style: TextStyle(
                  color: res.realYtm >= 0
                      ? AppColors.positive
                      : AppColors.negative,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            DataCell(
              Text(
                '-${_inflationPct.toStringAsFixed(2)}%/yr',
                style: const TextStyle(color: AppColors.negative),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTaxEquivalentCard(TaxEquivalentSummary tax) {
    return AnalyticsTableCard(
      title: 'Credit Spread & Tax-Equivalent Yield (${_taxTreatment.label})',
      infoText: 'Separates yield into Treasury benchmark + Credit Spread (bps), computes After-Tax Yield using your exact Fed/State rules, and shows the Corporate-Equivalent Yield needed to match it.',
      columns: const [
        DataColumn(label: Text('Metric')),
        DataColumn(label: Text('Value'), numeric: true),
      ],
      rows: [
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Matched Treasury Benchmark Yield',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            DataCell(
              Text('${(tax.benchmarkTreasuryYield * 100).toStringAsFixed(2)}%'),
            ),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Credit / Yield Spread vs. Treasury',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            DataCell(
              Text(
                '${tax.creditSpreadBps >= 0 ? '+' : ''}${tax.creditSpreadBps.toStringAsFixed(0)} bps',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: tax.creditSpreadBps >= 0
                      ? AppColors.positive
                      : AppColors.warning,
                ),
              ),
            ),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Effective Tax Rate Applied',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            DataCell(
              Text('${(tax.effectiveTaxRate * 100).toStringAsFixed(1)}%'),
            ),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'After-Tax Yield',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text(
                '${(tax.afterTaxYield * 100).toStringAsFixed(2)}%',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.positive,
                ),
              ),
            ),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Taxable Corporate-Equivalent Yield',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text(
                '${(tax.corpEquivalentYield * 100).toStringAsFixed(2)}%',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildHorizonCard(HorizonAttributionResult h) {
    return AnalyticsTableCard(
      title:
          'Horizon Total Return Attribution (${h.holdingYears.toStringAsFixed(0)}Y Hold)',
      infoText: 'Breaks your holding-period total return into Coupon Income, Interest-on-Coupons (Reinvestment), and Exit Price Capital Gain/Loss.',
      columns: const [
        DataColumn(label: Text('Return Component')),
        DataColumn(label: Text('Amount (\$)'), numeric: true),
      ],
      rows: [
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Coupon Income Collected',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            DataCell(
              Text(
                '+\$${h.couponIncome.toStringAsFixed(2)}',
                style: const TextStyle(color: AppColors.positive),
              ),
            ),
          ],
        ),
        DataRow(
          cells: [
            DataCell(
              Text(
                'Reinvestment Income (at ${_reinvestPct.toStringAsFixed(2)}%)',
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            DataCell(
              Text(
                '+\$${h.reinvestmentIncome.toStringAsFixed(2)}',
                style: const TextStyle(color: AppColors.positive),
              ),
            ),
          ],
        ),
        DataRow(
          cells: [
            DataCell(
              Text(
                'Exit Price Capital Gain / Loss (at ${_exitYieldPct.toStringAsFixed(2)}% YTM)',
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            DataCell(
              Text(
                '${h.capitalGain >= 0 ? '+' : ''}\$${h.capitalGain.toStringAsFixed(2)}',
                style: TextStyle(
                  color: h.capitalGain >= 0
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
                'Total Horizon Return (\$ & Ann. %)',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataCell(
              Text(
                '${h.totalDollarReturn >= 0 ? '+' : ''}\$${h.totalDollarReturn.toStringAsFixed(2)} (${(h.annualizedReturn * 100).toStringAsFixed(2)}%/yr)',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: h.totalDollarReturn >= 0
                      ? AppColors.accent
                      : AppColors.negative,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildLadderCard(LadderPortfolioSummary l) {
    final gap = l.durationGap;
    final immunized = gap.abs() <= 0.75;
    return AnalyticsTableCard(
      title: '${l.label} — Portfolio & Immunization',
      infoText: 'Portfolio-weighted Yield, Duration, Convexity, and DV01 for the selected multi-bond strategy, compared against your Liability Horizon.',
      columns: const [
        DataColumn(label: Text('Portfolio Metric')),
        DataColumn(label: Text('Value'), numeric: true),
      ],
      rows: [
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Weighted YTM',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            DataCell(
              Text(
                '${(l.weightedYtm * 100).toStringAsFixed(2)}%',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Weighted Modified Duration',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            DataCell(
              Text(
                '${l.weightedModDuration.toStringAsFixed(2)} yrs',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppColors.accent,
                ),
              ),
            ),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Weighted Convexity',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            DataCell(Text(l.weightedConvexity.toStringAsFixed(2))),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Total Portfolio DV01',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            DataCell(Text('\$${l.totalDv01.toStringAsFixed(3)}')),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Duration Gap vs. Liability Horizon',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text(
                '${gap >= 0 ? '+' : ''}${gap.toStringAsFixed(2)} yrs (${immunized ? 'Immunized' : 'Unmatched'})',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: immunized ? AppColors.positive : AppColors.warning,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTermStructureChart(FixedIncomeResult res) {
    final labels = [for (final p in res.curvePoints) '${p.tenor}Y'];
    return ChartCard(
      title: 'Treasury Term Structure — Par, Spot & 1Y Forward Curves (%)',
      infoText: 'Bootstrapped zero-coupon Spot Curve and implied 1-Year Forward Curve from the selected Par Yield Curve.',
      child: MultiSeriesLineChart(
        unitSuffix: '%',
        sortDates: false,
        series: [
          OverlayLineSeries(
            label: '1Y Forward Rate',
            color: AppColors.warning,
            dates: labels,
            values: [for (final p in res.curvePoints) p.forwardRate1Y * 100.0],
          ),
          OverlayLineSeries(
            label: 'Zero Spot Rate',
            color: AppColors.positive,
            dates: labels,
            values: [for (final p in res.curvePoints) p.spotRate * 100.0],
          ),
          OverlayLineSeries(
            label: 'Par Yield',
            color: AppColors.accent,
            dates: labels,
            values: [for (final p in res.curvePoints) p.parYield * 100.0],
          ),
        ],
      ),
    );
  }

  Widget _buildYieldShockChart(FixedIncomeResult res) {
    final labels = [
      for (final s in res.yieldShocks)
        '${s.shiftBps >= 0 ? '+' : ''}${s.shiftBps}bp',
    ];
    return ChartCard(
      title: 'Price-Yield Curve — Exact vs. Duration+Convexity Approx (\$)',
      infoText: 'Compares exact bond repricing against the Duration + Convexity Taylor approximation across -200 to +200 bps shocks.',
      child: MultiSeriesLineChart(
        unitSuffix: '',
        sortDates: false,
        series: [
          OverlayLineSeries(
            label: 'Exact Repricing (\$)',
            color: AppColors.accent,
            dates: labels,
            values: [for (final s in res.yieldShocks) s.exactPrice],
          ),
          OverlayLineSeries(
            label: 'Dur + Convexity Approx (\$)',
            color: AppColors.warning,
            dates: labels,
            values: [for (final s in res.yieldShocks) s.approxPrice],
          ),
        ],
      ),
    );
  }

  Widget _buildYieldShockTable(FixedIncomeResult res) {
    return AnalyticsTableCard(
      title: 'Yield Shock Sensitivity (-200 to +200 bps)',
      columns: const [
        DataColumn(label: Text('Shift (bps)')),
        DataColumn(label: Text('Exact Price'), numeric: true),
        DataColumn(label: Text('Approx Price'), numeric: true),
        DataColumn(label: Text('Exact % Chg'), numeric: true),
        DataColumn(label: Text('Approx % Chg'), numeric: true),
      ],
      rows: res.yieldShocks.map((s) {
        final col = s.exactChangePct >= 0
            ? AppColors.positive
            : AppColors.negative;
        return DataRow(
          cells: [
            DataCell(
              Text(
                '${s.shiftBps >= 0 ? '+' : ''}${s.shiftBps} bps',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(Text('\$${s.exactPrice.toStringAsFixed(2)}')),
            DataCell(Text('\$${s.approxPrice.toStringAsFixed(2)}')),
            DataCell(
              Text(
                '${s.exactChangePct >= 0 ? '+' : ''}${(s.exactChangePct * 100).toStringAsFixed(2)}%',
                style: TextStyle(fontWeight: FontWeight.w600, color: col),
              ),
            ),
            DataCell(
              Text(
                '${s.approxChangePct >= 0 ? '+' : ''}${(s.approxChangePct * 100).toStringAsFixed(2)}%',
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildKrdSection(FixedIncomeResult res) {
    return AnalyticsTableCard(
      title: 'Key Rate Duration (KRD) Profile Across Curve Tenors',
      infoText: 'Measures sensitivity to 1 bp shifts at each individual Treasury key tenor (0.5Y to 30Y). Sum of KRDs equals Modified Duration.',
      columns: const [
        DataColumn(label: Text('Key Tenor')),
        DataColumn(label: Text('KRD (yrs)'), numeric: true),
        DataColumn(label: Text('DV01 (\$)'), numeric: true),
      ],
      rows: res.krdProfile.map((k) {
        final label = k.tenor < 1
            ? '${(k.tenor * 12).toInt()}M'
            : '${k.tenor.toInt()}Y';
        return DataRow(
          cells: [
            DataCell(
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            DataCell(
              Text(
                k.krd.toStringAsFixed(3),
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: k.krd.abs() > 0.25
                      ? AppColors.accent
                      : AppColors.textSecondary,
                ),
              ),
            ),
            DataCell(Text('\$${k.dv01.toStringAsFixed(4)}')),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildCurveScenariosTable(FixedIncomeResult res) {
    return AnalyticsTableCard(
      title: 'Non-Parallel Yield Curve Scenarios',
      infoText: 'Estimates bond price impact under Steepener, Flattener, and Parallel shocks using Key Rate Durations.',
      columns: const [
        DataColumn(label: Text('Curve Scenario')),
        DataColumn(label: Text('Price Chg %'), numeric: true),
        DataColumn(label: Text('Dollar P&L'), numeric: true),
      ],
      rows: res.curveScenarios.map((sc) {
        final col = sc.priceChangePct >= 0
            ? AppColors.positive
            : AppColors.negative;
        return DataRow(
          cells: [
            DataCell(
              Text(
                sc.name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text(
                '${sc.priceChangePct >= 0 ? '+' : ''}${(sc.priceChangePct * 100).toStringAsFixed(2)}%',
                style: TextStyle(fontWeight: FontWeight.w700, color: col),
              ),
            ),
            DataCell(
              Text(
                '${sc.dollarPnl >= 0 ? '+' : ''}\$${sc.dollarPnl.toStringAsFixed(2)}',
                style: TextStyle(fontWeight: FontWeight.w600, color: col),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildCashFlowTable(FixedIncomeResult res) {
    return AnalyticsTableCard(
      title:
          'Cashflow & Present Value Schedule (${res.cashFlows.length} periods)',
      columns: const [
        DataColumn(label: Text('Period'), numeric: true),
        DataColumn(label: Text('Time (Yrs)'), numeric: true),
        DataColumn(label: Text('Coupon'), numeric: true),
        DataColumn(label: Text('Principal'), numeric: true),
        DataColumn(label: Text('Total CF'), numeric: true),
        DataColumn(label: Text('Present Value'), numeric: true),
      ],
      rows: res.cashFlows.map((cf) {
        return DataRow(
          cells: [
            DataCell(Text('${cf.period}')),
            DataCell(Text(cf.timeYears.toStringAsFixed(2))),
            DataCell(Text('\$${cf.coupon.toStringAsFixed(2)}')),
            DataCell(Text('\$${cf.principal.toStringAsFixed(2)}')),
            DataCell(
              Text(
                '\$${cf.totalCashFlow.toStringAsFixed(2)}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text(
                '\$${cf.presentValue.toStringAsFixed(2)}',
                style: const TextStyle(color: AppColors.accent),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }
}

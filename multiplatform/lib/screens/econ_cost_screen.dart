import 'package:material_ui/material_ui.dart';

import '../engine/econ_cost_engine.dart';
import '../models/tool_io_envelope.dart';
import '../theme/app_theme.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/factor_charts.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/studio_templates.dart';
import '../widgets/tool_json_io_dialog.dart';

class EconCostScreen extends StatefulWidget {
  const EconCostScreen({super.key});

  @override
  State<EconCostScreen> createState() => _EconCostScreenState();
}

class _EconCostScreenState extends State<EconCostScreen> {
  int _tab = 0;

  // Cost & Break-Even
  double _unitPrice = 120;
  double _varCost = 55;
  double _fixedCosts = 195000;
  double _unitsSold = 4500;

  // Supply & Demand
  double _demInt = 100;
  double _demSlope = 1.5;
  double _supInt = 10;
  double _supSlope = 1.0;
  double _unitTax = 10;

  // Consumer Theory
  double _income = 1200;
  double _priceX = 20;
  double _priceY = 30;
  double _alpha = 0.50;

  @override
  Widget build(BuildContext context) {
    final be = computeBreakEven(
      unitPrice: _unitPrice,
      variableCost: _varCost,
      fixedCosts: _fixedCosts,
      currentUnits: _unitsSold,
    );
    final sd = computeSupplyDemand(
      demandIntercept: _demInt,
      demandSlope: _demSlope,
      supplyIntercept: _supInt,
      supplySlope: _supSlope,
      unitTax: _unitTax,
    );
    final ct = computeConsumerChoice(
      income: _income,
      priceX: _priceX,
      priceY: _priceY,
      alpha: _alpha,
    );

    return StudioScaffold(
      title: 'Econ & Managerial Cost Studio',
      subtitle:
          'Contribution Margin & Break-Even · Supply/Demand · Consumer Utility',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'econ_cost',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'econ_cost',
            inputs: {
              'unitPrice': _unitPrice,
              'varCost': _varCost,
              'fixedCosts': _fixedCosts,
              'unitsSold': _unitsSold,
              'demInt': _demInt,
              'demSlope': _demSlope,
              'supInt': _supInt,
              'supSlope': _supSlope,
              'unitTax': _unitTax,
              'income': _income,
              'priceX': _priceX,
              'priceY': _priceY,
              'alpha': _alpha,
            },
          ),
          onImportEnvelope: (env) {
            final inp = env.inputs;
            setState(() {
              _unitPrice = (inp['unitPrice'] as num?)?.toDouble() ?? _unitPrice;
              _varCost = (inp['varCost'] as num?)?.toDouble() ?? _varCost;
              _fixedCosts = (inp['fixedCosts'] as num?)?.toDouble() ?? _fixedCosts;
              _unitsSold = (inp['unitsSold'] as num?)?.toDouble() ?? _unitsSold;
              _demInt = (inp['demInt'] as num?)?.toDouble() ?? _demInt;
              _demSlope = (inp['demSlope'] as num?)?.toDouble() ?? _demSlope;
              _supInt = (inp['supInt'] as num?)?.toDouble() ?? _supInt;
              _supSlope = (inp['supSlope'] as num?)?.toDouble() ?? _supSlope;
              _unitTax = (inp['unitTax'] as num?)?.toDouble() ?? _unitTax;
              _income = (inp['income'] as num?)?.toDouble() ?? _income;
              _priceX = (inp['priceX'] as num?)?.toDouble() ?? _priceX;
              _priceY = (inp['priceY'] as num?)?.toDouble() ?? _priceY;
              _alpha = (inp['alpha'] as num?)?.toDouble() ?? _alpha;
            });
          },
        ),
      exportButton: ExportMenuButton(
        buildPayload: () => ExportPayload(
          baseFileName: 'econ_cost_studio',
          csvHeaders: const ['Metric', 'Value'],
          csvRows: [
            ['Break-Even Units', be.breakEvenUnits.toStringAsFixed(2)],
            ['Break-Even Revenue', be.breakEvenRevenue.toStringAsFixed(2)],
            ['CM Per Unit', be.cmPerUnit.toStringAsFixed(2)],
            ['CM Ratio Pct', be.cmRatioPct.toStringAsFixed(2)],
            ['Operating Income', be.operatingIncome.toStringAsFixed(2)],
            ['Operating Leverage', be.operatingLeverage.toStringAsFixed(2)],
          ],
          jsonPayload: {
            'unitPrice': _unitPrice,
            'varCost': _varCost,
            'fixedCosts': _fixedCosts,
            'unitsSold': _unitsSold,
            'breakEvenUnits': be.breakEvenUnits,
            'breakEvenRevenue': be.breakEvenRevenue,
            'operatingIncome': be.operatingIncome,
            'operatingLeverage': be.operatingLeverage,
          },
        ),
      ),
      sidebar: _buildSidebar(),
      sections: [
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Break-Even')),
              ButtonSegment(value: 1, label: Text('Supply/Demand')),
              ButtonSegment(value: 2, label: Text('Utility')),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.first),
          ),
        ),
        if (_tab == 0) ...[
          ScorecardGrid(
            metrics: [
              ScorecardMetric(
                title: 'Break-Even Volume',
                value: '${be.breakEvenUnits.toStringAsFixed(0)} units',
                subtitle:
                    'Revenue: \$${(be.breakEvenRevenue / 1000).toStringAsFixed(1)}k',
                valueColor: AppColors.accent,
              ),
              ScorecardMetric(
                title: 'Contribution Margin',
                value: '\$${be.cmPerUnit.toStringAsFixed(2)} / u',
                subtitle: 'CM Ratio: ${be.cmRatioPct.toStringAsFixed(1)}%',
              ),
              ScorecardMetric(
                title: 'Operating Income (EBIT)',
                value: '\$${(be.operatingIncome / 1000).toStringAsFixed(1)}k',
                subtitle: 'DOL: ${be.operatingLeverage.toStringAsFixed(2)}x',
                valueColor: be.operatingIncome >= 0
                    ? AppColors.positive
                    : AppColors.negative,
              ),
              ScorecardMetric(
                title: 'Margin of Safety',
                value: '${be.marginOfSafetyPct.toStringAsFixed(1)}%',
                subtitle: 'Buffer above break-even',
                valueColor: be.marginOfSafetyPct >= 20
                    ? AppColors.positive
                    : AppColors.warning,
              ),
            ],
          ),
          CustomizableDashboardGrid(
            storageKey: 'econ_cost_tab0',
            items: [
              DashboardItem(
                id: 'ec_cvp_chart',
                title: 'CVP Chart: Total Revenue vs. Cost',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: ChartCard(
                  title: 'CVP Chart: Total Revenue vs. Total Cost (\$)',
                  infoText: 'Break-even occurs where Total Revenue crosses Total Cost. Contribution Margin (Price − Variable Cost) pays down fixed costs before generating EBIT.',
                  child: MultiSeriesLineChart(
                    unitSuffix: '',
                    sortDates: false,
                    series: [
                      OverlayLineSeries(
                        label: 'Total Revenue',
                        color: AppColors.positive,
                        dates: be.unitLabels,
                        values: be.revenueCurve,
                      ),
                      OverlayLineSeries(
                        label: 'Total Cost (Fixed + Var)',
                        color: AppColors.negative,
                        dates: be.unitLabels,
                        values: be.totalCostCurve,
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
                title: 'Equilibrium (P* / Q*)',
                value:
                    '\$${sd.eqPrice.toStringAsFixed(2)} / ${sd.eqQuantity.toStringAsFixed(1)}',
                subtitle: 'With Tax Q: ${sd.taxQuantity.toStringAsFixed(1)}',
                valueColor: AppColors.accent,
              ),
              ScorecardMetric(
                title: 'Consumer Surplus',
                value: '\$${sd.consumerSurplus.toStringAsFixed(0)}',
                subtitle:
                    'Buyer P: \$${sd.buyerPriceWithTax.toStringAsFixed(2)}',
                valueColor: AppColors.positive,
              ),
              ScorecardMetric(
                title: 'Producer Surplus',
                value: '\$${sd.producerSurplus.toStringAsFixed(0)}',
                subtitle:
                    'Seller P: \$${sd.sellerPriceWithTax.toStringAsFixed(2)}',
              ),
              ScorecardMetric(
                title: 'Deadweight Loss',
                value: '\$${sd.deadweightLoss.toStringAsFixed(1)}',
                subtitle: 'From \$${_unitTax.toStringAsFixed(0)}/unit tax',
                valueColor: sd.deadweightLoss > 0
                    ? AppColors.negative
                    : AppColors.positive,
              ),
            ],
          ),
          CustomizableDashboardGrid(
            storageKey: 'econ_cost_tab1',
            items: [
              DashboardItem(
                id: 'ec_sd_chart',
                title: 'Market Equilibrium Curves',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: ChartCard(
                  title: 'Market Equilibrium: Demand vs. Supply Curves',
                  infoText: 'Without tax, P* and Q* maximize total surplus. A per-unit tax wedges buyer and seller prices, creating Deadweight Loss proportional to the tax squared.',
                  child: MultiSeriesLineChart(
                    unitSuffix: '',
                    sortDates: false,
                    series: [
                      OverlayLineSeries(
                        label: 'Demand',
                        color: AppColors.accent,
                        dates: sd.qLabels,
                        values: sd.demandCurve,
                      ),
                      OverlayLineSeries(
                        label: 'Supply',
                        color: AppColors.positive,
                        dates: sd.qLabels,
                        values: sd.supplyCurve,
                      ),
                      if (_unitTax > 0)
                        OverlayLineSeries(
                          label: 'Supply + Tax',
                          color: AppColors.warning,
                          dates: sd.qLabels,
                          values: sd.taxedSupplyCurve,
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
                title: 'Optimal Bundle (X*, Y*)',
                value:
                    '(${ct.optimalX.toStringAsFixed(1)}, ${ct.optimalY.toStringAsFixed(1)})',
                subtitle: 'Income \$${_income.toStringAsFixed(0)}',
                valueColor: AppColors.positive,
              ),
              ScorecardMetric(
                title: 'Max Utility U(X*, Y*)',
                value: ct.maxUtility.toStringAsFixed(2),
                subtitle: 'Cobb-Douglas α=${_alpha.toStringAsFixed(2)}',
                valueColor: AppColors.accent,
              ),
              ScorecardMetric(
                title: 'MRS (= Px / Py)',
                value: ct.priceRatio.toStringAsFixed(2),
                subtitle: 'Tangency slope at optimum',
              ),
            ],
          ),
          CustomizableDashboardGrid(
            storageKey: 'econ_cost_tab2',
            items: [
              DashboardItem(
                id: 'ec_util_chart',
                title: 'Budget vs. Indifference Curve',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: ChartCard(
                  title: 'Budget Constraint vs. Indifference Curve (U*)',
                  infoText: 'Optimal bundle (X*, Y*) sits where the highest reachable indifference curve is tangent to the budget line (MRS = Px / Py).',
                  child: MultiSeriesLineChart(
                    unitSuffix: '',
                    sortDates: false,
                    series: [
                      OverlayLineSeries(
                        label: 'Budget Line',
                        color: AppColors.accent,
                        dates: ct.xLabels,
                        values: ct.budgetLineY,
                      ),
                      OverlayLineSeries(
                        label: 'Indifference Curve',
                        color: AppColors.positive,
                        dates: ct.xLabels,
                        values: ct.indifferenceCurveY,
                      ),
                    ],
                  ),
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
        child: _tab == 0
            ? ParameterSliderGroup(
                title: 'Cost & CVP Inputs',
                items: [
                  ParameterSliderItem(
                    id: 'px',
                    label: 'Unit Selling Price',
                    value: _unitPrice,
                    min: 10,
                    max: 500,
                    divisions: 98,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                  ),
                  ParameterSliderItem(
                    id: 'vc',
                    label: 'Variable Cost / Unit',
                    value: _varCost,
                    min: 5,
                    max: 400,
                    divisions: 79,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                  ),
                  ParameterSliderItem(
                    id: 'fc',
                    label: 'Fixed Costs',
                    value: _fixedCosts,
                    min: 10000,
                    max: 1000000,
                    divisions: 99,
                    formatValue: (v) => '\$${(v / 1000).toStringAsFixed(0)}k',
                  ),
                  ParameterSliderItem(
                    id: 'vol',
                    label: 'Current Volume (Units)',
                    value: _unitsSold,
                    min: 100,
                    max: 20000,
                    divisions: 199,
                    formatValue: (v) => v.toStringAsFixed(0),
                  ),
                ],
                onChanged: (id, val) => setState(() {
                  if (id == 'px') _unitPrice = val;
                  if (id == 'vc') _varCost = val;
                  if (id == 'fc') _fixedCosts = val;
                  if (id == 'vol') _unitsSold = val;
                }),
              )
            : _tab == 1
            ? ParameterSliderGroup(
                title: 'Supply & Demand Inputs',
                items: [
                  ParameterSliderItem(
                    id: 'di',
                    label: 'Demand Intercept (a)',
                    value: _demInt,
                    min: 30,
                    max: 200,
                    divisions: 34,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                  ),
                  ParameterSliderItem(
                    id: 'ds',
                    label: 'Demand Slope (b)',
                    value: _demSlope,
                    min: 0.2,
                    max: 4.0,
                    divisions: 38,
                    formatValue: (v) => v.toStringAsFixed(1),
                  ),
                  ParameterSliderItem(
                    id: 'si',
                    label: 'Supply Intercept (c)',
                    value: _supInt,
                    min: 0,
                    max: 80,
                    divisions: 16,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                  ),
                  ParameterSliderItem(
                    id: 'ss',
                    label: 'Supply Slope (d)',
                    value: _supSlope,
                    min: 0.2,
                    max: 4.0,
                    divisions: 38,
                    formatValue: (v) => v.toStringAsFixed(1),
                  ),
                  ParameterSliderItem(
                    id: 'tax',
                    label: 'Per-Unit Tax',
                    value: _unitTax,
                    min: 0,
                    max: 40,
                    divisions: 40,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                  ),
                ],
                onChanged: (id, val) => setState(() {
                  if (id == 'di') _demInt = val;
                  if (id == 'ds') _demSlope = val;
                  if (id == 'si') _supInt = val;
                  if (id == 'ss') _supSlope = val;
                  if (id == 'tax') _unitTax = val;
                }),
              )
            : ParameterSliderGroup(
                title: 'Consumer Choice Inputs',
                items: [
                  ParameterSliderItem(
                    id: 'inc',
                    label: 'Budget Income (M)',
                    value: _income,
                    min: 100,
                    max: 5000,
                    divisions: 49,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                  ),
                  ParameterSliderItem(
                    id: 'px',
                    label: 'Price of Good X',
                    value: _priceX,
                    min: 5,
                    max: 100,
                    divisions: 19,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                  ),
                  ParameterSliderItem(
                    id: 'py',
                    label: 'Price of Good Y',
                    value: _priceY,
                    min: 5,
                    max: 100,
                    divisions: 19,
                    formatValue: (v) => '\$${v.toStringAsFixed(0)}',
                  ),
                  ParameterSliderItem(
                    id: 'alp',
                    label: 'Preference Weight (α)',
                    value: _alpha,
                    min: 0.1,
                    max: 0.9,
                    divisions: 16,
                    formatValue: (v) => v.toStringAsFixed(2),
                  ),
                ],
                onChanged: (id, val) => setState(() {
                  if (id == 'inc') _income = val;
                  if (id == 'px') _priceX = val;
                  if (id == 'py') _priceY = val;
                  if (id == 'alp') _alpha = val;
                }),
              ),
      ),
    );
  }
}

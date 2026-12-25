import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/factor_engine.dart';
import '../models/assumption_auditor.dart';
import '../models/formula_trace.dart';
import '../models/saved_portfolio.dart';
import '../models/sensitivity_grid.dart';
import '../models/tool_io_envelope.dart';
import '../theme/app_theme.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/factor_charts.dart';
import '../widgets/formula_inspector_dialog.dart';
import '../widgets/portfolio_saver_dialog.dart';
import '../widgets/sensitivity_heatmap_card.dart';
import '../widgets/studio_templates.dart';
import '../widgets/template_charts.dart';
import '../widgets/ticker_picker_dialog.dart';
import '../widgets/tool_json_io_dialog.dart';
import '../widgets/workspace_assumptions_bar.dart';

enum PageTemplateKind { analytics, portfolio, simulation, screener, widgets }

/// Interactive preview gallery for the 4 full-page studio templates.
class TemplateGalleryScreen extends StatefulWidget {
  const TemplateGalleryScreen({super.key});

  @override
  State<TemplateGalleryScreen> createState() => _TemplateGalleryScreenState();
}

class _TemplateGalleryScreenState extends State<TemplateGalleryScreen> {
  PageTemplateKind _selectedTemplate = PageTemplateKind.analytics;

  // Analytics template state
  final TextEditingController _bulkController = TextEditingController();
  String _bulkStatus = '';
  List<String> _active = ['VOO', 'QQQ', 'IJS'];
  String _focused = 'VOO';
  String _chartMode = 'Bars';

  // Portfolio template state
  List<WeightAllocationItem> _weights = const [
    WeightAllocationItem(ticker: 'VOO', name: 'S&P 500', weightPct: 50),
    WeightAllocationItem(ticker: 'IJS', name: 'Small Value', weightPct: 25),
    WeightAllocationItem(ticker: 'BND', name: 'Total Bond', weightPct: 25),
  ];

  // Simulation template state
  double _initialBalance = 100000;
  double _monthlyContrib = 1500;
  double _expectedReturnPct = 8.0;
  double _horizonYears = 20;

  // Screener template state
  final TextEditingController _screenerSearchCtrl = TextEditingController();
  String _screenerQuery = '';
  String _assetClassFilter = 'All';

  static const _catalog = [
    ('VOO', 'Vanguard S&P 500 ETF', 'US Large Cap', 12.8, 15.1, 0.78),
    ('QQQ', 'Invesco QQQ Trust', 'US Large Growth', 17.4, 20.6, 0.81),
    (
      'IJS',
      'iShares S&P Small-Cap 600 Value',
      'US Small Value',
      11.2,
      19.4,
      0.56,
    ),
    ('SCHD', 'Schwab U.S. Dividend Equity', 'US Value', 11.9, 14.3, 0.74),
    ('BND', 'Vanguard Total Bond Market', 'Fixed Income', 3.4, 5.1, 0.28),
  ];

  static const _sampleLoadings = [
    FactorLoadingResult(
      key: 'mkt_rf',
      symbol: 'MKT-RF',
      name: 'Market Excess Return',
      colorHex: '#38bdf8',
      beta: 1.04,
      stdError: 0.03,
      tStat: 34.6,
      pVal: 0.0001,
      stars: '***',
    ),
    FactorLoadingResult(
      key: 'smb',
      symbol: 'SMB',
      name: 'Size (Small Minus Big)',
      colorHex: '#34d399',
      beta: 0.72,
      stdError: 0.05,
      tStat: 14.4,
      pVal: 0.0001,
      stars: '***',
    ),
    FactorLoadingResult(
      key: 'hml',
      symbol: 'HML',
      name: 'Value (High Minus Low)',
      colorHex: '#fbbf24',
      beta: 0.28,
      stdError: 0.06,
      tStat: 4.67,
      pVal: 0.0002,
      stars: '***',
    ),
    FactorLoadingResult(
      key: 'mom',
      symbol: 'MOM',
      name: 'Momentum',
      colorHex: '#06b6d4',
      beta: -0.14,
      stdError: 0.04,
      tStat: -3.50,
      pVal: 0.0012,
      stars: '**',
    ),
  ];

  @override
  void dispose() {
    _bulkController.dispose();
    _screenerSearchCtrl.dispose();
    super.dispose();
  }

  void _handleBulkLoad(String raw) {
    final tokens = raw
        .replaceAll('+', ' ')
        .split(RegExp(r'[,\s]+'))
        .map((s) => s.trim().toUpperCase())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    if (tokens.isEmpty) return;

    final known = _catalog.map((e) => e.$1).toSet();
    final valid = tokens.where(known.contains).toList();
    final unknown = tokens.where((t) => !known.contains(t)).toList();

    setState(() {
      if (valid.isNotEmpty) {
        _active = valid;
        _focused = valid.first;
        _bulkStatus =
            'Preview loaded ${valid.length} ticker(s)'
            '${unknown.isNotEmpty ? ' · Unknown: ${unknown.join(', ')}' : ''}';
      } else {
        _bulkStatus = 'No matching sample tickers: ${unknown.join(', ')}';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              const Text(
                'Page Template Preview:',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              SegmentedButton<PageTemplateKind>(
                segments: const [
                  ButtonSegment(
                    value: PageTemplateKind.analytics,
                    label: Text('1. Analytics'),
                    icon: Icon(Icons.analytics_outlined, size: 16),
                  ),
                  ButtonSegment(
                    value: PageTemplateKind.portfolio,
                    label: Text('2. Portfolio'),
                    icon: Icon(Icons.pie_chart_outline, size: 16),
                  ),
                  ButtonSegment(
                    value: PageTemplateKind.simulation,
                    label: Text('3. Simulation'),
                    icon: Icon(Icons.show_chart, size: 16),
                  ),
                  ButtonSegment(
                    value: PageTemplateKind.screener,
                    label: Text('4. Screener'),
                    icon: Icon(Icons.table_chart_outlined, size: 16),
                  ),
                  ButtonSegment(
                    value: PageTemplateKind.widgets,
                    label: Text('5. Widgets'),
                    icon: Icon(Icons.widgets_outlined, size: 16),
                  ),
                ],
                selected: {_selectedTemplate},
                onSelectionChanged: (s) =>
                    setState(() => _selectedTemplate = s.first),
              ),
            ],
          ),
        ),
        Expanded(
          child: switch (_selectedTemplate) {
            PageTemplateKind.analytics => _buildAnalyticsTemplate(),
            PageTemplateKind.portfolio => _buildPortfolioTemplate(),
            PageTemplateKind.simulation => _buildSimulationTemplate(),
            PageTemplateKind.screener => _buildScreenerTemplate(),
            PageTemplateKind.widgets => _buildWidgetsShowcase(),
          },
        ),
      ],
    );
  }

  Widget _buildWidgetsShowcase() {
    final demoEnvelope = ToolIoEnvelope.now(
      tool: 'monte_carlo',
      seed: 42,
      dataSnapshotId: 'snap_gallery_demo',
      inputs: const {
        'initialBalance': 100000,
        'horizonYears': 30,
        'expectedAnnualReturn': 0.07,
        'annualVolatility': 0.15,
        'fixedInflationRate': 0.025,
      },
      outputs: const {
        'medianFinalReal': 374532.0,
        'successRatePct': 94.0,
      },
    );
    final demoAudit = AssumptionAuditor.audit(demoEnvelope);
    final dcfGrid = SensitivityGrid.compute(
      xLabel: 'WACC',
      yLabel: 'Terminal Growth',
      metricLabel: 'Implied Fair Value / Share (DCF Demo)',
      xValues: const [0.07, 0.08, 0.09, 0.10, 0.11],
      yValues: const [0.015, 0.02, 0.025, 0.03, 0.035],
      baselineX: 0.09,
      baselineY: 0.025,
      threshold: 100.0,
      evaluate: (wacc, g) {
        const fcf = 6.5;
        return (fcf * (1 + g)) / (wacc - g);
      },
    );

    return StudioScaffold(
      title: 'Template 5: Reusable Widget Showcase',
      subtitle:
          'Interactive gallery of SensitivityHeatmapCard, FormulaInspectorDialog, ToolJsonIoButton & AssumptionAuditor',
      headerActions: [
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            minimumSize: const Size(0, 28),
          ),
          onPressed: () => showTickerPickerDialog(
            context,
            activeTickers: _active,
            availableTickers: [
              for (final row in _catalog) (ticker: row.$1, name: row.$2),
            ],
            onLoadTickers: _handleBulkLoad,
          ),
          icon: const Icon(Icons.manage_search, size: 14),
          label: const Text('Ticker Picker', style: TextStyle(fontSize: 11)),
        ),
        ExportMenuButton(
          buildPayload: () => const ExportPayload(
            baseFileName: 'widget_showcase',
            csvHeaders: ['Ticker', 'ReturnPct', 'VolPct'],
            csvRows: [
              ['VOO', '12.8', '15.1'],
              ['QQQ', '17.4', '20.6'],
              ['BND', '3.4', '5.1'],
            ],
            jsonPayload: {'source': 'TemplateGalleryWidgetShowcase'},
          ),
        ),
        ToolJsonIoButton(
          toolId: 'monte_carlo',
          buildExportEnvelope: () => demoEnvelope,
          onImportEnvelope: (_) {},
        ),
        FormulaInspectorButton(
          trace: FormulaCatalog.fromCatalog(
            metric: 'sharpe',
            value: '0.57',
            dataWindow: 'Widget Showcase',
            terms: const {'R_p': '10.0%', 'R_f': '2.0%', 'sigma_p': '14.14%'},
            steps: const [
              CalculationStep(
                label: 'Excess Return',
                expression: '10.0% - 2.0%',
                result: '8.0%',
              ),
              CalculationStep(
                label: 'Sharpe Ratio',
                expression: '8.0% / 14.14%',
                result: '0.5657 (≈ 0.57)',
                isMajor: true,
              ),
            ],
          )!,
        ),
      ],
      sections: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      demoAudit.safeForAutomation
                          ? Icons.verified_user_outlined
                          : Icons.error_outline,
                      color: demoAudit.safeForAutomation
                          ? AppColors.positive
                          : AppColors.negative,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'AssumptionAuditor status: '
                        '${demoAudit.safeForAutomation ? 'PASS (safe for automation)' : 'BLOCKED'} · '
                        '${demoAudit.flags.length} flag(s). Use the ⋮ menu above to test Ticker Picker, Export Menu, JSON I/O, and Show Your Work (ƒ).',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: WorkspaceAssumptionsBar(onOpenToolId: (_) {}),
                ),
              ],
            ),
          ),
        ),
        CustomizableDashboardGrid(
          storageKey: 'template_gallery_widgets_showcase_v1',
          items: [
            DashboardItem(
              id: 'sensitivity_heatmap',
              title: 'SensitivityHeatmapCard (DCF Demo)',
              defaultSpan: 7,
              defaultRows: 12,
              child: SensitivityHeatmapCard(
                grid: dcfGrid,
                formatX: (x) => '${(x * 100).toStringAsFixed(1)}%',
                formatY: (y) => '${(y * 100).toStringAsFixed(1)}%',
                formatValue: (v) => '\$${v.toStringAsFixed(0)}',
              ),
            ),
            const DashboardItem(
              id: 'correlation_heatmap',
              title: 'CorrelationHeatmapGrid',
              defaultSpan: 5,
              defaultRows: 12,
              child: CorrelationHeatmapGrid(
                labels: ['VOO', 'QQQ', 'BND'],
                matrix: [
                  [1.00, 0.88, -0.15],
                  [0.88, 1.00, -0.22],
                  [-0.15, -0.22, 1.00],
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAnalyticsTemplate() {
    return StudioScaffold(
      title: 'Template 1: Analytics & Regression Page',
      subtitle: 'Sidebar ticker controls + KPI scorecards + ChartCard + AnalyticsTableCard',
      sidebar: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: TickerUniverseBar(
            label: 'TickerUniverseBar',
            items: _catalog
                .map(
                  (e) => UniverseTickerItem(
                    ticker: e.$1,
                    name: e.$2,
                    isActive: _active.contains(e.$1),
                    isFocused: e.$1 == _focused,
                  ),
                )
                .toList(),
            onSelectTicker: (ticker) {
              setState(() {
                if (!_active.contains(ticker)) _active = [..._active, ticker];
                _focused = ticker;
              });
            },
            bulkController: _bulkController,
            onLoadBulk: _handleBulkLoad,
            bulkStatus: _bulkStatus,
          ),
        ),
      ),
      sections: [
        ScorecardGrid(
          metrics: [
            ScorecardMetric(
              title: 'Focus Asset',
              value: _focused,
              subtitle: 'Selected benchmark/fund',
              valueColor: AppColors.accent,
            ),
            const ScorecardMetric(
              title: 'Annualized Alpha',
              value: '+2.45%*',
              subtitle: 't = 2.18 (p = 0.031)',
              valueColor: AppColors.positive,
            ),
            const ScorecardMetric(
              title: 'Model R²',
              value: '93.8%',
              subtitle: 'Adj R²: 93.4%',
            ),
            const ScorecardMetric(
              title: 'Max Drawdown',
              value: '-24.4%',
              subtitle: 'Peak-to-trough',
              valueColor: AppColors.negative,
            ),
          ],
        ),
        ChartCard(
          title: 'ChartCard ($_focused Exposure)',
          subtitle: 'Mode toggle + CustomPainter chart',
          trailing: Wrap(
            spacing: 6,
            children: ['Bars', 'Empty'].map((mode) {
              return ChoiceChip(
                label: Text(mode),
                selected: _chartMode == mode,
                onSelected: (_) => setState(() => _chartMode = mode),
              );
            }).toList(),
          ),
          child: FactorLoadingsChart(
            loadings: _chartMode == 'Bars' ? _sampleLoadings : const [],
          ),
        ),
        AnalyticsTableCard(
          title: 'AnalyticsTableCard (Factor Loadings)',
          columns: const [
            DataColumn(label: Text('Factor')),
            DataColumn(label: Text('Beta (β)'), numeric: true),
            DataColumn(label: Text('Std Err'), numeric: true),
            DataColumn(label: Text('t-Stat'), numeric: true),
            DataColumn(label: Text('Sig')),
          ],
          rows: _sampleLoadings.map((l) {
            return DataRow(
              cells: [
                DataCell(
                  Text(
                    l.symbol,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                DataCell(Text(l.beta.toStringAsFixed(2))),
                DataCell(Text(l.stdError.toStringAsFixed(2))),
                DataCell(Text(l.tStat.toStringAsFixed(2))),
                DataCell(
                  Text(
                    l.stars,
                    style: const TextStyle(color: AppColors.warning),
                  ),
                ),
              ],
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildPortfolioTemplate() {
    final totalW = _weights.fold<double>(0.0, (s, e) => s + e.weightPct);
    final normFactor = totalW > 0 ? 100.0 / totalW : 1.0;

    final weightedRet = _weights.fold<double>(0.0, (s, w) {
      final found = _catalog.firstWhere((c) => c.$1 == w.ticker);
      return s + (w.weightPct * normFactor / 100.0) * found.$4;
    });
    final weightedRisk =
        _weights.fold<double>(0.0, (s, w) {
          final found = _catalog.firstWhere((c) => c.$1 == w.ticker);
          return s + (w.weightPct * normFactor / 100.0) * found.$5;
        }) *
        0.88;

    return StudioScaffold(
      title: 'Template 2: Portfolio Builder & Backtest Page',
      subtitle:
          'WeightAllocationEditor + EfficientFrontierChart + Holdings Summary',
      headerActions: [
        PortfolioPickerButton(
          label: 'Save / Load Portfolio',
          currentHoldings: () => _weights
              .map(
                (w) => PortfolioHolding(
                  ticker: w.ticker,
                  name: w.name,
                  weightPct: w.weightPct,
                ),
              )
              .toList(),
          onLoadPortfolio: (pf) {
            final known = _catalog.map((c) => c.$1).toSet();
            final loaded = pf.holdings
                .where((h) => known.contains(h.ticker))
                .map(
                  (h) => WeightAllocationItem(
                    ticker: h.ticker,
                    name: h.name,
                    weightPct: h.weightPct,
                  ),
                )
                .toList();
            if (loaded.isNotEmpty) {
              setState(() => _weights = loaded);
            }
          },
        ),
      ],
      sidebar: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: WeightAllocationEditor(
            items: _weights,
            onWeightChanged: (ticker, val) {
              setState(() {
                _weights = _weights
                    .map(
                      (w) => w.ticker == ticker
                          ? WeightAllocationItem(
                              ticker: w.ticker,
                              name: w.name,
                              weightPct: val,
                            )
                          : w,
                    )
                    .toList();
              });
            },
            onNormalize: () {
              if (totalW <= 0) return;
              setState(() {
                _weights = _weights
                    .map(
                      (w) => WeightAllocationItem(
                        ticker: w.ticker,
                        name: w.name,
                        weightPct: (w.weightPct / totalW) * 100.0,
                      ),
                    )
                    .toList();
              });
            },
          ),
        ),
      ),
      sections: [
        ScorecardGrid(
          metrics: [
            ScorecardMetric(
              title: 'Expected Return',
              value: '${weightedRet.toStringAsFixed(2)}%',
              subtitle: 'Weighted CAGR estimate',
              valueColor: AppColors.positive,
            ),
            ScorecardMetric(
              title: 'Portfolio Volatility',
              value: '${weightedRisk.toStringAsFixed(2)}%',
              subtitle: 'Diversified annualized σ',
              valueColor: AppColors.accent,
            ),
            ScorecardMetric(
              title: 'Sharpe Ratio',
              value: ((weightedRet - 3.0) / math.max(0.1, weightedRisk))
                  .toStringAsFixed(2),
              subtitle: 'Rf = 3.0%',
            ),
            const ScorecardMetric(
              title: 'Rebalance',
              value: 'Annual',
              subtitle: 'Drift threshold 5%',
            ),
          ],
        ),
        ChartCard(
          title: 'Efficient Frontier & Portfolio Position',
          child: EfficientFrontierChart(
            frontierCurve: const [
              FrontierPoint(label: '', risk: 5.0, ret: 4.0),
              FrontierPoint(label: '', risk: 7.5, ret: 6.8),
              FrontierPoint(label: '', risk: 10.5, ret: 9.4),
              FrontierPoint(label: '', risk: 13.8, ret: 11.6),
              FrontierPoint(label: '', risk: 18.0, ret: 13.5),
            ],
            assets: [
              const FrontierPoint(label: 'BND', risk: 5.1, ret: 3.4),
              const FrontierPoint(label: 'VOO', risk: 15.1, ret: 12.8),
              const FrontierPoint(label: 'IJS', risk: 19.4, ret: 11.2),
              FrontierPoint(
                label: 'Your Portfolio',
                risk: weightedRisk,
                ret: weightedRet,
                isPortfolio: true,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSimulationTemplate() {
    final years = _horizonYears.round();
    final r = _expectedReturnPct / 100.0;
    final fanPoints = List.generate(years + 1, (yr) {
      double project(double rate) {
        double bal = _initialBalance;
        for (int y = 0; y < yr; y++) {
          bal = bal * (1 + rate) + _monthlyContrib * 12;
        }
        return bal;
      }

      return FanBandPoint(
        year: yr,
        p10: project(r - 0.045),
        p25: project(r - 0.02),
        p50: project(r),
        p75: project(r + 0.02),
        p90: project(r + 0.045),
      );
    });

    final end = fanPoints.last;
    return StudioScaffold(
      title: 'Template 3: Simulation & Calculator Page',
      subtitle:
          'ParameterSliderGroup + Outcome Scorecards + PercentileFanChart',
      sidebar: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ParameterSliderGroup(
            title: 'Simulation Parameters',
            items: [
              ParameterSliderItem(
                id: 'initial',
                label: 'Initial Balance',
                value: _initialBalance,
                min: 10000,
                max: 500000,
                divisions: 49,
                formatValue: (v) => '\$${(v / 1000).toStringAsFixed(0)}k',
              ),
              ParameterSliderItem(
                id: 'contrib',
                label: 'Monthly Contribution',
                value: _monthlyContrib,
                min: 0,
                max: 5000,
                divisions: 50,
                formatValue: (v) => '\$${v.toStringAsFixed(0)}/mo',
              ),
              ParameterSliderItem(
                id: 'ret',
                label: 'Expected Return',
                value: _expectedReturnPct,
                min: 3,
                max: 14,
                divisions: 22,
                formatValue: (v) => '${v.toStringAsFixed(1)}%',
              ),
              ParameterSliderItem(
                id: 'years',
                label: 'Horizon',
                value: _horizonYears,
                min: 5,
                max: 40,
                divisions: 35,
                formatValue: (v) => '${v.round()} yrs',
              ),
            ],
            onChanged: (id, val) {
              setState(() {
                if (id == 'initial') _initialBalance = val;
                if (id == 'contrib') _monthlyContrib = val;
                if (id == 'ret') _expectedReturnPct = val;
                if (id == 'years') _horizonYears = val;
              });
            },
          ),
        ),
      ),
      sections: [
        ScorecardGrid(
          metrics: [
            ScorecardMetric(
              title: 'Median Ending (P50)',
              value: '\$${(end.p50 / 1000).toStringAsFixed(0)}k',
              subtitle: 'Year $years projection',
              valueColor: AppColors.accent,
            ),
            ScorecardMetric(
              title: 'Conservative (P10)',
              value: '\$${(end.p10 / 1000).toStringAsFixed(0)}k',
              subtitle: '10th percentile',
              valueColor: AppColors.warning,
            ),
            ScorecardMetric(
              title: 'Optimistic (P90)',
              value: '\$${(end.p90 / 1000).toStringAsFixed(0)}k',
              subtitle: '90th percentile',
              valueColor: AppColors.positive,
            ),
            ScorecardMetric(
              title: 'Total Contributed',
              value:
                  '\$${((_initialBalance + _monthlyContrib * 12 * years) / 1000).toStringAsFixed(0)}k',
              subtitle: 'Principal invested',
            ),
          ],
        ),
        ChartCard(
          title:
              'Wealth Trajectory Percentile Fan (P10 / P25 / P50 / P75 / P90)',
          child: PercentileFanChart(points: fanPoints),
        ),
      ],
    );
  }

  Widget _buildScreenerTemplate() {
    final q = _screenerQuery.trim().toLowerCase();
    final filtered = _catalog.where((c) {
      if (_assetClassFilter != 'All' && c.$3 != _assetClassFilter) return false;
      if (q.isEmpty) return true;
      return c.$1.toLowerCase().contains(q) ||
          c.$2.toLowerCase().contains(q) ||
          c.$3.toLowerCase().contains(q);
    }).toList();

    return StudioScaffold(
      title: 'Template 4: Screener & Matrix Page',
      subtitle: 'FilterToolbar + Multi-Column Comparison Table + CorrelationHeatmapGrid',
      sections: [
        FilterToolbar(
          searchController: _screenerSearchCtrl,
          onSearchChanged: (v) => setState(() => _screenerQuery = v),
          filters: ['All', 'US Large Cap', 'US Small Value', 'Fixed Income']
              .map((cat) {
                return ChoiceChip(
                  label: Text(cat),
                  selected: _assetClassFilter == cat,
                  onSelected: (_) => setState(() => _assetClassFilter = cat),
                );
              })
              .toList(),
        ),
        AnalyticsTableCard(
          title: 'Screener Results (${filtered.length} funds)',
          columns: const [
            DataColumn(label: Text('Ticker')),
            DataColumn(label: Text('Name')),
            DataColumn(label: Text('Category')),
            DataColumn(label: Text('CAGR'), numeric: true),
            DataColumn(label: Text('Vol (σ)'), numeric: true),
            DataColumn(label: Text('Sharpe'), numeric: true),
          ],
          rows: filtered.map((c) {
            return DataRow(
              cells: [
                DataCell(
                  Text(
                    c.$1,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.accent,
                    ),
                  ),
                ),
                DataCell(Text(c.$2)),
                DataCell(Text(c.$3)),
                DataCell(Text('${c.$4.toStringAsFixed(1)}%')),
                DataCell(Text('${c.$5.toStringAsFixed(1)}%')),
                DataCell(Text(c.$6.toStringAsFixed(2))),
              ],
            );
          }).toList(),
        ),
        const ChartCard(
          title: 'Pairwise Correlation Matrix',
          child: CorrelationHeatmapGrid(
            labels: ['VOO', 'QQQ', 'IJS', 'BND'],
            matrix: [
              [1.00, 0.91, 0.84, 0.08],
              [0.91, 1.00, 0.72, 0.05],
              [0.84, 0.72, 1.00, 0.04],
              [0.08, 0.05, 0.04, 1.00],
            ],
          ),
        ),
      ],
    );
  }
}

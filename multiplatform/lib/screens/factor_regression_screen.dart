import 'package:material_ui/material_ui.dart';

import '../engine/factor_engine.dart';
import '../services/factor_dataset_loader.dart';
import '../models/formula_trace.dart';
import '../models/saved_portfolio.dart';
import '../services/ticker_universe_store.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/factor_charts.dart';
import '../widgets/portfolio_saver_dialog.dart';
import '../widgets/studio_templates.dart';
import '../widgets/template_charts.dart';
import '../models/tool_io_envelope.dart';
import '../services/market_snapshot_service.dart';
import '../widgets/ticker_import_dialog.dart';
import '../widgets/tool_json_io_dialog.dart';

enum _DeepDiveMode { single, all, overlay }

class FactorRegressionScreen extends StatefulWidget {
  const FactorRegressionScreen({super.key});

  @override
  State<FactorRegressionScreen> createState() => _FactorRegressionScreenState();
}

class _FactorRegressionScreenState extends State<FactorRegressionScreen> {
  FactorDataset? _dataset;
  String? _loadError;

  String _selectedModelId = 'ff6';
  int _rollingMonths = 36;
  _DeepDiveMode _deepDiveMode = _DeepDiveMode.single;
  String _overlayFactorKey = 'smb';

  final TextEditingController _bulkController = TextEditingController();
  final GlobalKey _chartCaptureKey = GlobalKey();
  String _bulkStatus = '';
  List<String> _suggestions = const [];

  WorkspaceContext get _ws => WorkspaceContext.instance;
  List<String> get _activeTickers => _ws.activeTickers;
  String get _focusTicker => _ws.focusTicker;

  @override
  void initState() {
    super.initState();
    _ws.addListener(_onWorkspaceChanged);
    _loadData();
  }

  void _onWorkspaceChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ws.removeListener(_onWorkspaceChanged);
    _bulkController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      final ds = await loadFactorDatasetFromAssets();
      if (!mounted) return;
      setState(() {
        _dataset = ds;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.toString();
      });
    }
  }

  Future<void> _applyBulkTickers(String raw) async {
    final ds = _dataset;
    if (ds == null) return;

    final tokens = raw
        .replaceAll('+', ' ')
        .split(RegExp(r'[,\s]+'))
        .map((s) => s.trim().toUpperCase())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();

    if (tokens.isEmpty) return;

    final res = await TickerUniverseStore.instance.resolveTickers(
      tokens,
      ds.preloadedFunds,
    );
    if (!mounted) return;

    setState(() {
      if (res.found.isNotEmpty) {
        final foundTickers = res.found.map((f) => f.ticker).toList();
        _ws.setActiveTickers(foundTickers, focus: foundTickers.first);
        _bulkStatus =
            'Loaded ${res.found.length} fund${res.found.length == 1 ? '' : 's'}'
            '${res.missing.isNotEmpty ? ' · Not found: ${res.missing.join(', ')}' : ''}';
      } else {
        _bulkStatus = 'No matching funds for: ${res.missing.join(', ')}';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Failed to load factor dataset:\n$_loadError',
            style: const TextStyle(color: AppColors.negative),
          ),
        ),
      );
    }

    final ds = _dataset;
    if (ds == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final asOfYm = _ws.asOfYm;
    final effFactorSeries = trimFactorSeriesAsOf(ds.factorSeries, asOfYm);
    final allFunds = trimFactorFundsAsOf(<FactorFund>[
      ...ds.preloadedFunds,
      ...TickerUniverseStore.instance.importedFunds.where(
        (imp) => !ds.preloadedFunds.any((p) => p.ticker == imp.ticker),
      ),
    ], asOfYm);

    final model = ds.models.firstWhere(
      (m) => m.id == _selectedModelId,
      orElse: () => ds.models.first,
    );

    final focusFund = allFunds.firstWhere(
      (f) => f.ticker == _focusTicker,
      orElse: () => allFunds.first,
    );

    var aligned = alignFundWithFactors(focusFund.returns, effFactorSeries);
    final windowMonths = _ws.dateWindow.months;
    if (windowMonths != null && aligned.length > windowMonths) {
      aligned = aligned.sublist(aligned.length - windowMonths);
    }
    RegressionResult? regression;
    List<RollingRegressionPoint> rolling = const [];
    FactorAttributionResult? attribution;
    String? regError;

    try {
      regression = runMultivariateRegression(
        aligned,
        model.factors,
        definitions: ds.definitions,
      );
      rolling = runRollingFactorRegression(
        aligned,
        model.factors,
        windowMonths: _rollingMonths,
        definitions: ds.definitions,
      );
      attribution = computeFactorAttribution(
        aligned,
        regression,
        model.factors,
      );
    } catch (e) {
      regError = e.toString();
    }

    final factorStats = computeFactorStatistics(
      effFactorSeries,
      model.factors,
      definitions: ds.definitions,
      maxMonths: windowMonths,
    );

    final allAnalyses =
        <
          ({
            FactorFund fund,
            RegressionResult reg,
            FactorAttributionResult attr,
            List<RollingRegressionPoint> rolling,
          })
        >[];
    for (final ticker in _activeTickers) {
      final f = allFunds.where((x) => x.ticker == ticker).firstOrNull;
      if (f == null) continue;
      var fAligned = alignFundWithFactors(f.returns, effFactorSeries);
      if (windowMonths != null && fAligned.length > windowMonths) {
        fAligned = fAligned.sublist(fAligned.length - windowMonths);
      }
      try {
        final r = runMultivariateRegression(
          fAligned,
          model.factors,
          definitions: ds.definitions,
        );
        final a = computeFactorAttribution(fAligned, r, model.factors);
        final rol = runRollingFactorRegression(
          fAligned,
          model.factors,
          windowMonths: _rollingMonths,
          definitions: ds.definitions,
        );
        allAnalyses.add((fund: f, reg: r, attr: a, rolling: rol));
      } catch (_) {}
    }

    return StudioScaffold(
      captureKey: _chartCaptureKey,
      title: 'Factor Regression & Style Analysis',
      subtitle: effFactorSeries.isEmpty
          ? 'No factor observations on or before $asOfYm · ${model.name}'
          : 'Multivariate OLS across Kenneth French factors (${effFactorSeries.first.date} to ${effFactorSeries.last.date}) · ${model.name}',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'factor_regression',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'factor_regression',
            dataSnapshotId: MarketSnapshotService.idForFactorFunds(
              [focusFund],
              factorSeries: effFactorSeries,
              asOfDate: asOfYm,
            ),
            asOfDate: asOfYm,
            provenance: buildFundsProvenanceSummary(
              [focusFund],
              factorSeries: effFactorSeries,
              asOfDate: asOfYm,
            ),
            inputs: {
              'focusTicker': focusFund.ticker,
              'model': model.id,
              'rollingMonths': _rollingMonths,
            },
            outputs: regression == null
                ? null
                : {
                    'sampleSize': regression.sampleSize,
                    'rSquared': regression.rSquared,
                    'adjRSquared': regression.adjRSquared,
                    'fStat': regression.fStat,
                    'alphaAnnualized': regression.alpha.annualized,
                    'alphaTStat': regression.alpha.tStat,
                    'loadings': [
                      for (final l in regression.loadings)
                        {
                          'key': l.key,
                          'beta': l.beta,
                          'stdError': l.stdError,
                          'tStat': l.tStat,
                          'pVal': l.pVal,
                        },
                    ],
                  },
          ),
          onImportEnvelope: (env) {
            final inp = env.inputs;
            setState(() {
              if (inp['rollingMonths'] is num) {
                _rollingMonths = (inp['rollingMonths'] as num).toInt();
              }
            });
          },
        ),
        marketDbButton: TickerImportButton(onImported: () => setState(() {})),
        exportButton: ExportMenuButton(
          buildPayload: regression == null
              ? null
              : () => ExportPayload(
                  baseFileName: '${focusFund.ticker}_${model.id}_factors',
                  pngBoundaryKey: _chartCaptureKey,
                  csvHeaders: const [
                    'Ticker',
                    'Model',
                    'Factor',
                    'Beta',
                    'StdError',
                    'tStat',
                    'pValue',
                    'Significance',
                  ],
                  csvRows: [
                    for (final l in regression!.loadings)
                      [
                        focusFund.ticker,
                        model.shortName,
                        l.symbol,
                        l.beta.toStringAsFixed(4),
                        l.stdError.toStringAsFixed(4),
                        l.tStat.toStringAsFixed(3),
                        l.pVal.toStringAsFixed(5),
                        l.stars,
                      ],
                  ],
                  jsonPayload: {
                    'ticker': focusFund.ticker,
                    'name': focusFund.name,
                    'model': model.id,
                    'sampleSize': regression.sampleSize,
                    'rSquared': regression.rSquared,
                    'adjRSquared': regression.adjRSquared,
                    'fStat': regression.fStat,
                    'alphaAnnualized': regression.alpha.annualized,
                    'loadings': [
                      for (final l in regression.loadings)
                        {
                          'factor': l.symbol,
                          'beta': l.beta,
                          'stdError': l.stdError,
                          'tStat': l.tStat,
                          'pVal': l.pVal,
                          'stars': l.stars,
                        },
                    ],
                  },
                ),
        ),
        portfoliosButton: PortfolioPickerButton(
          currentHoldings: () {
            final eqWeight = _activeTickers.isEmpty
                ? 100.0
                : 100.0 / _activeTickers.length;
            return _activeTickers
                .map((t) => PortfolioHolding(ticker: t, weightPct: eqWeight))
                .toList();
          },
          currentBenchmark: () => _focusTicker,
          onLoadPortfolio: (pf) async {
            final res = await TickerUniverseStore.instance.resolveTickers(
              pf.holdings.map((h) => h.ticker).toList(),
              ds.preloadedFunds,
            );
            if (!mounted) return;
            setState(() {
              if (res.found.isNotEmpty) {
                final foundTickers = res.found.map((f) => f.ticker).toList();
                _ws.setActiveTickers(foundTickers, focus: foundTickers.first);
                _bulkStatus =
                    'Loaded "${pf.name}" (${res.found.length} matched)';
              } else {
                _bulkStatus =
                    'None of "${pf.name}" tickers found in preloaded or local data.';
              }
            });
          },
        ),
      sidebar: _buildSidebar(ds, allFunds),
      sections: [
        if (regError != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                regError,
                style: const TextStyle(color: AppColors.negative),
              ),
            ),
          )
        else if (regression != null) ...[
          if (allAnalyses.length > 1) ...[
            _buildMultiFundComparisonTable(allAnalyses, model),
            _buildMultiFundAttributionTable(allAnalyses),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'Per-Fund Deep Dive:',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    for (final item in allAnalyses)
                      ChoiceChip(
                        label: Text(item.fund.ticker),
                        selected:
                            _deepDiveMode == _DeepDiveMode.single &&
                            item.fund.ticker == focusFund.ticker,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) {
                          setState(() => _deepDiveMode = _DeepDiveMode.single);
                          _ws.setFocusTicker(item.fund.ticker);
                        },
                      ),
                  ],
                ),
                SegmentedButton<_DeepDiveMode>(
                  segments: const [
                    ButtonSegment(
                      value: _DeepDiveMode.single,
                      label: Text('Single Fund'),
                    ),
                    ButtonSegment(
                      value: _DeepDiveMode.all,
                      label: Text('All Funds'),
                    ),
                    ButtonSegment(
                      value: _DeepDiveMode.overlay,
                      label: Text('Overlay'),
                    ),
                  ],
                  selected: {_deepDiveMode},
                  onSelectionChanged: (s) =>
                      setState(() => _deepDiveMode = s.first),
                ),
              ],
            ),
          ],
          if (_deepDiveMode == _DeepDiveMode.overlay && allAnalyses.length > 1)
            CustomizableDashboardGrid(
              storageKey: 'factor_regression_overlay',
              items: [
                ..._buildOverlayDashboardItems(allAnalyses, model),
                if (factorStats != null)
                  ..._buildFactorStatsDashboardItems(factorStats),
              ],
            )
          else if (_deepDiveMode == _DeepDiveMode.all && allAnalyses.length > 1) ...[
            for (final item in allAnalyses) ...[
              _buildScorecards(item.fund, item.reg),
              _buildLoadingsTable(item.fund, model, item.reg),
              ChartCard(
                title: '${item.fund.ticker} Exposure Profile',
                child: FactorLoadingsChart(loadings: item.reg.loadings),
              ),
              ChartCard(
                title:
                    '${item.fund.ticker} Cumulative Excess Return vs. Factor Model',
                child: CumulativeAttributionChart(
                  dates: item.reg.dates,
                  actualExcess: item.reg.actualExcess,
                  fitted: item.reg.fitted,
                ),
              ),
              ChartCard(
                title: '${item.fund.ticker} Monthly Regression Residuals (ε)',
                subtitle:
                    'Durbin-Watson: ${item.reg.durbinWatson.toStringAsFixed(2)}',
                child: ResidualsTimeSeriesChart(
                  dates: item.reg.dates,
                  residuals: item.reg.residuals,
                ),
              ),
              ChartCard(
                title:
                    '${item.fund.ticker} Rolling Factor Drift (${_rollingMonths}M Window)',
                child: RollingLoadingsChart(
                  points: item.rolling,
                  factorMeta: item.reg.loadings,
                ),
              ),
              ChartCard(
                title:
                    '${item.fund.ticker} Rolling Alpha & R² (${_rollingMonths}M Window)',
                child: RollingAlphaR2Chart(points: item.rolling),
              ),
              ChartCard(
                title:
                    '${item.fund.ticker} Actual vs. Predicted Monthly Excess Return',
                child: ActualVsPredictedChart(
                  actualExcess: item.reg.actualExcess,
                  fitted: item.reg.fitted,
                ),
              ),
            ],
            if (factorStats != null) _buildFactorStatsSection(factorStats),
          ] else ...[
            _buildScorecards(focusFund, regression),
            CustomizableDashboardGrid(
              storageKey: 'factor_regression_single',
              items: [
                DashboardItem(
                  id: 'fac_loadings_table',
                  title: 'Factor Loadings Table',
                  defaultSpan: 6,
                  defaultRows: 8,
                  canAutoFit: true,
                  child: _buildLoadingsTable(focusFund, model, regression),
                ),
                DashboardItem(
                  id: 'fac_loadings_chart',
                  title: 'Exposure Profile',
                  defaultSpan: 6,
                  defaultRows: 9,
                  preferredAspectRatio: 1.5,
                  child: ChartCard(
                    title: '${focusFund.ticker} Exposure Profile',
                    infoText: 'Visualizes factor betas (MKT, SMB, HML, etc.) and statistical significance stars (* p<0.1, ** p<0.05, *** p<0.01). Large positive SMB/HML bars indicate Small-Cap Value tilt.',
                    child: FactorLoadingsChart(
                      storageId: 'fac_loadings',
                      loadings: regression.loadings,
                    ),
                  ),
                ),
                DashboardItem(
                  id: 'fac_rolling_chart',
                  title: 'Rolling Factor Drift',
                  defaultFullWidth: true,
                  defaultRows: 10,
                  preferredAspectRatio: 2.5,
                  child: ChartCard(
                    title:
                        '${focusFund.ticker} Rolling Factor Drift (${_rollingMonths}M Window)',
                    infoText: 'Tracks whether the fund\'s style exposures stay constant over time or drift across market cycles.',
                    trailing: Wrap(
                      spacing: 6,
                      children: [24, 36, 48, 60].map((w) {
                        return ChoiceChip(
                          label: Text('${w}M'),
                          selected: _rollingMonths == w,
                          onSelected: (_) => setState(() => _rollingMonths = w),
                        );
                      }).toList(),
                    ),
                    child: RollingLoadingsChart(
                      storageId: 'fac_rolling',
                      points: rolling,
                      factorMeta: regression.loadings,
                    ),
                  ),
                ),
                DashboardItem(
                  id: 'fac_alpha_r2_chart',
                  title: 'Rolling Alpha & R²',
                  defaultSpan: 6,
                  defaultRows: 10,
                  preferredAspectRatio: 1.9,
                  child: ChartCard(
                    title:
                        '${focusFund.ticker} Rolling Alpha & R² (${_rollingMonths}M Window)',
                    infoText: 'Rolling annualized alpha (unexplained outperformance) and R² (how tightly the factor model explains returns).',
                    child: RollingAlphaR2Chart(
                      storageId: 'fac_alpha_r2',
                      points: rolling,
                    ),
                  ),
                ),
                DashboardItem(
                  id: 'fac_cum_chart',
                  title: 'Cumulative Excess vs. Model',
                  defaultSpan: 6,
                  defaultRows: 10,
                  preferredAspectRatio: 1.9,
                  child: ChartCard(
                    title:
                        '${focusFund.ticker} Cumulative Excess Return vs. Factor Model',
                    infoText: 'Compares actual cumulative excess return against the return predicted by factor exposures. The gap between lines is cumulative alpha.',
                    child: CumulativeAttributionChart(
                      storageId: 'fac_cum',
                      dates: regression.dates,
                      actualExcess: regression.actualExcess,
                      fitted: regression.fitted,
                    ),
                  ),
                ),
                DashboardItem(
                  id: 'fac_residuals_chart',
                  title: 'Monthly Regression Residuals',
                  defaultSpan: 6,
                  defaultRows: 9,
                  preferredAspectRatio: 1.9,
                  child: ChartCard(
                    title: '${focusFund.ticker} Monthly Regression Residuals (ε)',
                    subtitle:
                        'Unexplained monthly return around 0% · Durbin-Watson: ${regression.durbinWatson.toStringAsFixed(2)}',
                    child: ResidualsTimeSeriesChart(
                      storageId: 'fac_residuals',
                      dates: regression.dates,
                      residuals: regression.residuals,
                    ),
                  ),
                ),
                DashboardItem(
                  id: 'fac_actual_vs_pred',
                  title: 'Actual vs. Predicted Excess',
                  defaultSpan: 6,
                  defaultRows: 9,
                  preferredAspectRatio: 1.6,
                  child: ChartCard(
                    title:
                        '${focusFund.ticker} Actual vs. Predicted Monthly Excess Return',
                    subtitle: 'Monthly actual excess return (Y) vs. factor-model fitted return (X) with 45° reference',
                    child: ActualVsPredictedChart(
                      actualExcess: regression.actualExcess,
                      fitted: regression.fitted,
                    ),
                  ),
                ),
                if (attribution != null)
                  DashboardItem(
                    id: 'fac_attribution_card',
                    title: 'Return Attribution',
                    defaultFullWidth: true,
                    defaultRows: 8,
                    canAutoFit: true,
                    child: _buildAttributionCard(focusFund, attribution),
                  ),
                if (factorStats != null)
                  ..._buildFactorStatsDashboardItems(factorStats),
              ],
            ),
          ],
        ],
      ],
    );
  }

  void _onBulkInputChanged(String raw) {
    final tokens = raw.trim().split(RegExp(r'[,\s]+'));
    final lastToken = tokens.isNotEmpty ? tokens.last : '';
    setState(() {
      _suggestions = TickerUniverseStore.instance.searchIndexedTickers(
        lastToken,
      );
    });
  }

  Widget _buildSidebar(FactorDataset ds, List<FactorFund> allFunds) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'Factor Model',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: 6),
                const InfoBubbleIcon(
                  title: 'Factor Models Comparison',
                  message:
                      '• CAPM (1-Factor): Market risk only (MKT-RF). Baseline check for market beta.\n\n'
                      '• FF 3-Factor: Adds Size (SMB: Small minus Big) and Value (HML: High minus Low B/M). Classic style box decomposition.\n\n'
                      '• Carhart 4-Factor: Adds Momentum (MOM: trailing 12-1M winners minus losers). Essential for trend/growth funds.\n\n'
                      '• FF 5-Factor: Adds Profitability (RMW: Robust minus Weak) and Investment (CMA: Conservative minus Aggressive). Explains "Quality" tilts.\n\n'
                      '• FF 6-Factor: Combines all 5 FF factors + Momentum (MOM) for the most complete attribution.',
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ds.models.map((m) {
                return ChoiceChip(
                  label: Text(m.shortName),
                  selected: m.id == _selectedModelId,
                  onSelected: (_) => setState(() => _selectedModelId = m.id),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            TickerUniverseBar(
              items: allFunds
                  .map(
                    (f) => UniverseTickerItem(
                      ticker: f.ticker,
                      name: f.name,
                      isActive: _activeTickers.contains(f.ticker),
                      isFocused: f.ticker == _focusTicker,
                    ),
                  )
                  .toList(),
              onSelectTicker: (ticker) {
                _ws.setFocusTicker(ticker);
              },
              onRemoveTicker: _activeTickers.length > 1
                  ? _ws.removeActiveTicker
                  : null,
              onSelectAll: () {
                _ws.setActiveTickers(
                  allFunds.map((f) => f.ticker).toList(),
                  focus: _focusTicker,
                );
              },
              bulkController: _bulkController,
              onLoadBulk: _applyBulkTickers,
              onBulkInputChanged: _onBulkInputChanged,
              suggestions: _suggestions,
              indexBadge: indexed > 0
                  ? '$indexed local tickers indexed — type any ticker to search & load'
                  : null,
              bulkStatus: _bulkStatus,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScorecards(FactorFund fund, RegressionResult reg) {
    final alphaPct = (reg.alpha.annualized * 100).toStringAsFixed(2);
    final alphaSign = reg.alpha.annualized >= 0 ? '+' : '';
    final alphaColor = reg.alpha.annualized >= 0
        ? AppColors.positive
        : AppColors.negative;

    return ScorecardGrid(
      metrics: [
        ScorecardMetric(
          title: 'Model R²',
          value: '${(reg.rSquared * 100).toStringAsFixed(1)}%',
          subtitle: 'Adj R²: ${(reg.adjRSquared * 100).toStringAsFixed(1)}%',
          valueColor: AppColors.accent,
          traceBuilder: () => FormulaCatalog.fromCatalog(
            metric: 'rSquared',
            value: '${(reg.rSquared * 100).toStringAsFixed(1)}%',
            terms: {
              'Adj R^2': '${(reg.adjRSquared * 100).toStringAsFixed(1)}%',
              'F-stat': reg.fStat.toStringAsFixed(2),
              'n': '${reg.sampleSize}M',
            },
          )!,
        ),
        ScorecardMetric(
          title: 'Annualized Alpha',
          value: '$alphaSign$alphaPct%${reg.alpha.stars}',
          subtitle:
              't = ${reg.alpha.tStat.toStringAsFixed(2)} (p = ${reg.alpha.pVal.toStringAsFixed(3)})',
          valueColor: alphaColor,
          traceBuilder: () => FormulaCatalog.fromCatalog(
            metric: 'alpha',
            value: '$alphaSign$alphaPct%',
            terms: {
              'alpha_mo': '${(reg.alpha.monthly * 100).toStringAsFixed(3)}%',
              't-stat': reg.alpha.tStat.toStringAsFixed(2),
              'p-value': reg.alpha.pVal.toStringAsFixed(4),
            },
          )!,
        ),
        ScorecardMetric(
          title: 'Tracking Residual',
          value: '${(reg.annualizedResidualStdErr * 100).toStringAsFixed(2)}%',
          subtitle:
              'Monthly SE: ${(reg.residualStdErr * 100).toStringAsFixed(2)}%',
        ),
        ScorecardMetric(
          title: 'F-Statistic',
          value: reg.fStat.toStringAsFixed(1),
          subtitle:
              '${reg.sampleSize}M · DW: ${reg.durbinWatson.toStringAsFixed(2)}',
        ),
      ],
    );
  }

  Widget _buildLoadingsTable(
    FactorFund fund,
    FactorModel model,
    RegressionResult reg,
  ) {
    return AnalyticsTableCard(
      title: '${fund.ticker} — ${model.name} Loadings',
      infoText: 'Multivariate OLS regression coefficients. Beta shows sensitivity to each factor; t-Stat > 2.0 (p < 0.05) indicates statistically significant exposure.',
      columns: const [
        DataColumn(label: Text('Factor')),
        DataColumn(label: Text('Beta (β)'), numeric: true),
        DataColumn(label: Text('Std Err'), numeric: true),
        DataColumn(label: Text('t-Stat'), numeric: true),
        DataColumn(label: Text('p-Value'), numeric: true),
        DataColumn(label: Text('95% CI')),
        DataColumn(label: Text('Sig')),
      ],
      rows: reg.loadings.map((l) {
        final ciLo = (l.beta - 1.96 * l.stdError).toStringAsFixed(3);
        final ciHi = (l.beta + 1.96 * l.stdError).toStringAsFixed(3);
        return DataRow(
          cells: [
            DataCell(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: colorFromHex(l.colorHex),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    l.symbol,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            DataCell(Text(l.beta.toStringAsFixed(3))),
            DataCell(Text(l.stdError.toStringAsFixed(3))),
            DataCell(Text(l.tStat.toStringAsFixed(2))),
            DataCell(Text(l.pVal.toStringAsFixed(4))),
            DataCell(
              Text(
                '[$ciLo, $ciHi]',
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
            DataCell(
              Text(
                l.stars,
                style: const TextStyle(
                  color: AppColors.warning,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildMultiFundComparisonTable(
    List<
      ({
        FactorFund fund,
        RegressionResult reg,
        FactorAttributionResult attr,
        List<RollingRegressionPoint> rolling,
      })
    >
    items,
    FactorModel model,
  ) {
    final firstLoadings = items.first.reg.loadings;
    return AnalyticsTableCard(
      title: 'Factor Summary (${items.length} assets · ${model.shortName})',
      infoText: 'Cross-fund comparison of annualized alpha, factor betas, and R². Helps identify which fund delivers the highest factor tilt or alpha per unit of cost.',
      columns: [
        const DataColumn(label: Text('Ticker')),
        const DataColumn(label: Text('Months'), numeric: true),
        const DataColumn(label: Text('Alpha/yr'), numeric: true),
        for (final l in firstLoadings)
          DataColumn(label: Text(l.symbol), numeric: true),
        const DataColumn(label: Text('R²'), numeric: true),
        const DataColumn(label: Text('Adj R²'), numeric: true),
      ],
      rows: items.map((entry) {
        final f = entry.fund;
        final r = entry.reg;
        final isFocus =
            _deepDiveMode == _DeepDiveMode.single && f.ticker == _focusTicker;
        final alphaPct = (r.alpha.annualized * 100).toStringAsFixed(2);
        return DataRow(
          cells: [
            DataCell(
              InkWell(
                onTap: () {
                  setState(() => _deepDiveMode = _DeepDiveMode.single);
                  _ws.setFocusTicker(f.ticker);
                },
                child: Text(
                  f.ticker,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: isFocus ? AppColors.accent : AppColors.textPrimary,
                  ),
                ),
              ),
            ),
            DataCell(Text('${r.sampleSize}')),
            DataCell(
              Text(
                '${r.alpha.annualized >= 0 ? '+' : ''}$alphaPct%',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: r.alpha.annualized >= 0
                      ? AppColors.positive
                      : AppColors.negative,
                ),
              ),
            ),
            for (final l in r.loadings)
              DataCell(Text('${l.beta.toStringAsFixed(2)}${l.stars}')),
            DataCell(Text('${(r.rSquared * 100).toStringAsFixed(1)}%')),
            DataCell(Text('${(r.adjRSquared * 100).toStringAsFixed(1)}%')),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildMultiFundAttributionTable(
    List<
      ({
        FactorFund fund,
        RegressionResult reg,
        FactorAttributionResult attr,
        List<RollingRegressionPoint> rolling,
      })
    >
    items,
  ) {
    final firstFactors = items.first.attr.factors;
    String fmtPct(double v) =>
        '${v >= 0 ? '+' : ''}${(v * 100).toStringAsFixed(2)}%';
    return AnalyticsTableCard(
      title: 'Factor Return Attribution (${items.length} assets · Annualized)',
      columns: [
        const DataColumn(label: Text('Ticker')),
        const DataColumn(label: Text('Excess/yr'), numeric: true),
        const DataColumn(label: Text('Alpha'), numeric: true),
        for (final f in firstFactors)
          DataColumn(label: Text(f.symbol), numeric: true),
      ],
      rows: items.map((entry) {
        final a = entry.attr;
        return DataRow(
          cells: [
            DataCell(
              Text(
                entry.fund.ticker,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataCell(
              Text(
                fmtPct(a.totalExplainedAnnualizedReturn),
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: a.totalExplainedAnnualizedReturn >= 0
                      ? AppColors.positive
                      : AppColors.negative,
                ),
              ),
            ),
            DataCell(Text(fmtPct(a.alphaContribution))),
            for (final f in a.factors) DataCell(Text(fmtPct(f.contribution))),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildAttributionCard(
    FactorFund fund,
    FactorAttributionResult attribution,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${fund.ticker} Annualized Excess Return Attribution',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            ...attribution.factors.map((f) {
              final pct = (f.contribution * 100).toStringAsFixed(2);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${f.symbol} (β = ${f.beta.toStringAsFixed(2)})',
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                    Text(
                      '${f.contribution >= 0 ? '+' : ''}$pct%',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: f.contribution >= 0
                            ? AppColors.positive
                            : AppColors.negative,
                      ),
                    ),
                  ],
                ),
              );
            }),
            const Divider(color: AppColors.border, height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Unexplained Alpha (α)',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
                Text(
                  '${attribution.alphaContribution >= 0 ? '+' : ''}${(attribution.alphaContribution * 100).toStringAsFixed(2)}%',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: attribution.alphaContribution >= 0
                        ? AppColors.positive
                        : AppColors.negative,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Total Explained Excess Return',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                Text(
                  '${attribution.totalExplainedAnnualizedReturn >= 0 ? '+' : ''}${(attribution.totalExplainedAnnualizedReturn * 100).toStringAsFixed(2)}%/yr',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.accent,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildOverlaySections(
    List<
      ({
        FactorFund fund,
        RegressionResult reg,
        FactorAttributionResult attr,
        List<RollingRegressionPoint> rolling,
      })
    >
    items,
    FactorModel model,
  ) {
    final activeFactorKey = model.factors.contains(_overlayFactorKey)
        ? _overlayFactorKey
        : model.factors.first;

    final groupedFunds = <GroupedExposureFund>[];
    final cumSeries = <OverlayLineSeries>[];
    final alphaSeries = <OverlayLineSeries>[];
    final r2Series = <OverlayLineSeries>[];
    final factorDriftSeries = <OverlayLineSeries>[];

    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      final color = overlayPalette[i % overlayPalette.length];

      groupedFunds.add(
        GroupedExposureFund(
          ticker: item.fund.ticker,
          color: color,
          betasByFactorKey: {for (final l in item.reg.loadings) l.key: l.beta},
        ),
      );

      // Cumulative excess return %
      double cumVal = 1.0;
      final cumPct = <double>[];
      for (final r in item.reg.actualExcess) {
        cumVal *= (1.0 + r);
        cumPct.add((cumVal - 1.0) * 100.0);
      }
      cumSeries.add(
        OverlayLineSeries(
          label: item.fund.ticker,
          color: color,
          dates: item.reg.dates,
          values: cumPct,
        ),
      );

      final rDates = [for (final p in item.rolling) p.date];
      alphaSeries.add(
        OverlayLineSeries(
          label: item.fund.ticker,
          color: color,
          dates: rDates,
          values: [for (final p in item.rolling) p.alphaAnnualized * 100.0],
        ),
      );
      r2Series.add(
        OverlayLineSeries(
          label: item.fund.ticker,
          color: color,
          dates: rDates,
          values: [for (final p in item.rolling) p.rSquared * 100.0],
        ),
      );
      factorDriftSeries.add(
        OverlayLineSeries(
          label: item.fund.ticker,
          color: color,
          dates: rDates,
          values: [
            for (final p in item.rolling) p.loadings[activeFactorKey] ?? 0.0,
          ],
        ),
      );
    }

    return [
      ChartCard(
        title: 'Grouped Factor Exposure Profile (${items.length} funds)',
        child: GroupedExposureChart(
          storageId: 'fac_grouped',
          factors: [
            for (final l in items.first.reg.loadings)
              (key: l.key, symbol: l.symbol),
          ],
          funds: groupedFunds,
        ),
      ),
      ChartCard(
        title: 'Cumulative Excess Return Overlay',
        child: MultiSeriesLineChart(
          storageId: 'fac_overlay_cum',
          series: cumSeries,
          unitSuffix: '%',
        ),
      ),
      ChartCard(
        title: 'Rolling ${_rollingMonths}M Alpha (%/yr) Overlay',
        trailing: Wrap(
          spacing: 6,
          children: [24, 36, 48, 60].map((w) {
            return ChoiceChip(
              label: Text('${w}M'),
              selected: _rollingMonths == w,
              onSelected: (_) => setState(() => _rollingMonths = w),
            );
          }).toList(),
        ),
        child: MultiSeriesLineChart(
          storageId: 'fac_overlay_alpha',
          series: alphaSeries,
          unitSuffix: '%',
        ),
      ),
      ChartCard(
        title: 'Rolling ${_rollingMonths}M R² (%) Overlay',
        child: MultiSeriesLineChart(
          storageId: 'fac_overlay_r2',
          series: r2Series,
          unitSuffix: '%',
        ),
      ),
      ChartCard(
        title: 'Rolling ${_rollingMonths}M Factor Drift Overlay',
        trailing: Wrap(
          spacing: 6,
          children: items.first.reg.loadings.map((l) {
            return ChoiceChip(
              label: Text(l.symbol),
              selected: l.key == activeFactorKey,
              onSelected: (_) => setState(() => _overlayFactorKey = l.key),
            );
          }).toList(),
        ),
        child: MultiSeriesLineChart(
          storageId: 'fac_overlay_drift',
          series: factorDriftSeries,
          unitSuffix: '',
        ),
      ),
    ];
  }

  List<DashboardItem> _buildOverlayDashboardItems(
    List<
      ({
        FactorFund fund,
        RegressionResult reg,
        FactorAttributionResult attr,
        List<RollingRegressionPoint> rolling,
      })
    >
    items,
    FactorModel model,
  ) {
    final cards = _buildOverlaySections(items, model);
    return [
      DashboardItem(
        id: 'fac_ov_grouped',
        title: 'Grouped Factor Exposure Profile',
        defaultSpan: 6,
        defaultRows: 10,
        preferredAspectRatio: 1.5,
        child: cards[0],
      ),
      DashboardItem(
        id: 'fac_ov_cum',
        title: 'Cumulative Excess Return Overlay',
        defaultSpan: 6,
        defaultRows: 10,
        preferredAspectRatio: 1.9,
        child: cards[1],
      ),
      DashboardItem(
        id: 'fac_ov_alpha',
        title: 'Rolling Alpha Overlay',
        defaultSpan: 6,
        defaultRows: 10,
        preferredAspectRatio: 1.9,
        child: cards[2],
      ),
      DashboardItem(
        id: 'fac_ov_r2',
        title: 'Rolling R² Overlay',
        defaultSpan: 6,
        defaultRows: 10,
        preferredAspectRatio: 1.9,
        child: cards[3],
      ),
      DashboardItem(
        id: 'fac_ov_drift',
        title: 'Rolling Factor Drift Overlay',
        defaultFullWidth: true,
        defaultRows: 10,
        preferredAspectRatio: 2.5,
        child: cards[4],
      ),
    ];
  }

  List<DashboardItem> _buildFactorStatsDashboardItems(FactorStatsResult stats) {
    return [
      DashboardItem(
        id: 'fac_stats_table',
        title: 'Factor Returns',
        defaultSpan: stats.rows.length >= 2 ? 6 : 12,
        defaultRows: 7,
        canAutoFit: true,
        child: AnalyticsTableCard(
          title:
              'Factor Returns (${stats.startDate} to ${stats.endDate} · ${stats.sampleMonths}M)',
          columns: const [
            DataColumn(label: Text('Factor')),
            DataColumn(label: Text('Annual Return'), numeric: true),
            DataColumn(label: Text('Annual Vol'), numeric: true),
            DataColumn(label: Text('Sharpe'), numeric: true),
          ],
          rows: stats.rows.map((r) {
            final retPct = (r.annualizedReturn * 100).toStringAsFixed(2);
            return DataRow(
              cells: [
                DataCell(
                  Text(
                    r.symbol,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                DataCell(
                  Text(
                    '${r.annualizedReturn >= 0 ? '+' : ''}$retPct%',
                    style: TextStyle(
                      color: r.annualizedReturn >= 0
                          ? AppColors.positive
                          : AppColors.negative,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                DataCell(
                  Text('${(r.annualizedVol * 100).toStringAsFixed(2)}%'),
                ),
                DataCell(Text(r.sharpeRatio.toStringAsFixed(2))),
              ],
            );
          }).toList(),
        ),
      ),
      if (stats.rows.length >= 2)
        DashboardItem(
          id: 'fac_stats_corr',
          title: 'Factor Correlation Matrix',
          defaultSpan: 6,
          defaultRows: 8,
          canAutoFit: true,
          child: ChartCard(
            title: 'Factor Correlation Matrix',
            infoText: 'Correlations between the factors themselves (e.g., MKT-RF, SMB, HML). Low correlations confirm the factors capture distinct return premia.',
            child: CorrelationHeatmapGrid(
              labels: [for (final r in stats.rows) r.symbol],
              matrix: stats.correlationMatrix,
            ),
          ),
        ),
    ];
  }

  Widget _buildFactorStatsSection(FactorStatsResult stats) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnalyticsTableCard(
          title:
              'Factor Returns (${stats.startDate} to ${stats.endDate} · ${stats.sampleMonths}M)',
          columns: const [
            DataColumn(label: Text('Factor')),
            DataColumn(label: Text('Annual Return'), numeric: true),
            DataColumn(label: Text('Annual Vol'), numeric: true),
            DataColumn(label: Text('Sharpe'), numeric: true),
          ],
          rows: stats.rows.map((r) {
            final retPct = (r.annualizedReturn * 100).toStringAsFixed(2);
            return DataRow(
              cells: [
                DataCell(
                  Text(
                    r.symbol,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                DataCell(
                  Text(
                    '${r.annualizedReturn >= 0 ? '+' : ''}$retPct%',
                    style: TextStyle(
                      color: r.annualizedReturn >= 0
                          ? AppColors.positive
                          : AppColors.negative,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                DataCell(
                  Text('${(r.annualizedVol * 100).toStringAsFixed(2)}%'),
                ),
                DataCell(Text(r.sharpeRatio.toStringAsFixed(2))),
              ],
            );
          }).toList(),
        ),
        if (stats.rows.length >= 2) ...[
          const SizedBox(height: 16),
          ChartCard(
            title: 'Factor Correlation Matrix',
            infoText: 'Correlations between the factors themselves (e.g., MKT-RF, SMB, HML). Low correlations confirm the factors capture distinct return premia.',
            child: CorrelationHeatmapGrid(
              labels: [for (final r in stats.rows) r.symbol],
              matrix: stats.correlationMatrix,
            ),
          ),
        ],
      ],
    );
  }
}

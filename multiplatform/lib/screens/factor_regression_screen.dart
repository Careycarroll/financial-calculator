import 'package:flutter/material.dart';
import '../engine/factor_engine.dart';
import '../models/saved_portfolio.dart';
import '../services/ticker_universe_store.dart';
import '../theme/app_theme.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/factor_charts.dart';
import '../widgets/portfolio_saver_dialog.dart';
import '../widgets/studio_templates.dart';
import '../widgets/ticker_import_dialog.dart';

class FactorRegressionScreen extends StatefulWidget {
  const FactorRegressionScreen({super.key});

  @override
  State<FactorRegressionScreen> createState() => _FactorRegressionScreenState();
}

class _FactorRegressionScreenState extends State<FactorRegressionScreen> {
  FactorDataset? _dataset;
  String? _loadError;

  String _selectedModelId = 'ff3';
  int _rollingMonths = 36;
  List<String> _activeTickers = ['IJS', 'IWN', 'RZV', 'VBR'];
  String _focusTicker = 'IJS';

  final TextEditingController _bulkController = TextEditingController();
  final GlobalKey _chartCaptureKey = GlobalKey();
  String _bulkStatus = '';
  List<String> _suggestions = const [];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _bulkController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      final ds = await FactorDataset.loadFromAssets();
      if (!mounted) return;
      setState(() {
        _dataset = ds;
        final available = ds.preloadedFunds.map((f) => f.ticker).toSet();
        final validDefaults = _activeTickers.where(available.contains).toList();
        if (validDefaults.isNotEmpty) {
          _activeTickers = validDefaults;
          _focusTicker = validDefaults.first;
        } else if (ds.preloadedFunds.isNotEmpty) {
          _activeTickers = [ds.preloadedFunds.first.ticker];
          _focusTicker = _activeTickers.first;
        }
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
        _activeTickers = res.found.map((f) => f.ticker).toList();
        _focusTicker = _activeTickers.first;
        _bulkStatus = 'Loaded ${res.found.length} fund${res.found.length == 1 ? '' : 's'}'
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

    final allFunds = <FactorFund>[
      ...ds.preloadedFunds,
      ...TickerUniverseStore.instance.importedFunds.where(
        (imp) => !ds.preloadedFunds.any((p) => p.ticker == imp.ticker),
      ),
    ];

    final model = ds.models.firstWhere(
      (m) => m.id == _selectedModelId,
      orElse: () => ds.models.first,
    );

    final focusFund = allFunds.firstWhere(
      (f) => f.ticker == _focusTicker,
      orElse: () => allFunds.first,
    );

    final aligned = alignFundWithFactors(focusFund.returns, ds.factorSeries);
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
      attribution = computeFactorAttribution(aligned, regression, model.factors);
    } catch (e) {
      regError = e.toString();
    }

    return StudioScaffold(
      captureKey: _chartCaptureKey,
      title: 'Factor Regression & Style Analysis',
      subtitle:
          'Multivariate OLS across Kenneth French factors (${ds.factorSeries.first.date} to ${ds.factorSeries.last.date}) · ${model.name}',
      headerActions: [
        TickerImportButton(onImported: () => setState(() {})),
        ExportMenuButton(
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
        PortfolioPickerButton(
          currentHoldings: () {
            final eqWeight = _activeTickers.isEmpty ? 100.0 : 100.0 / _activeTickers.length;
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
                _activeTickers = res.found.map((f) => f.ticker).toList();
                _focusTicker = _activeTickers.first;
                _bulkStatus = 'Loaded "${pf.name}" (${res.found.length} matched)';
              } else {
                _bulkStatus = 'None of "${pf.name}" tickers found in preloaded or local data.';
              }
            });
          },
        ),
      ],
      sidebar: _buildSidebar(ds, allFunds),
      sections: [
        if (regError != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(regError, style: const TextStyle(color: AppColors.negative)),
            ),
          )
        else if (regression != null) ...[
          _buildScorecards(focusFund, regression),
          _buildLoadingsTable(focusFund, model, regression),
          ChartCard(
            title: '${focusFund.ticker} Exposure Profile',
            child: FactorLoadingsChart(loadings: regression.loadings),
          ),
          ChartCard(
            title: '${focusFund.ticker} Rolling Factor Drift (${_rollingMonths}M Window)',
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
            child: RollingLoadingsChart(points: rolling, factorMeta: regression.loadings),
          ),
          if (attribution != null) _buildAttributionCard(focusFund, attribution),
        ],
      ],
    );
  }

  void _onBulkInputChanged(String raw) {
    final tokens = raw.trim().split(RegExp(r'[,\s]+'));
    final lastToken = tokens.isNotEmpty ? tokens.last : '';
    setState(() {
      _suggestions = TickerUniverseStore.instance.searchIndexedTickers(lastToken);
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
            const Text(
              'Factor Model',
              style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.textPrimary),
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
                setState(() {
                  if (!_activeTickers.contains(ticker)) {
                    _activeTickers = [..._activeTickers, ticker];
                  }
                  _focusTicker = ticker;
                });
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
    final alphaColor = reg.alpha.annualized >= 0 ? AppColors.positive : AppColors.negative;

    return ScorecardGrid(
      metrics: [
        ScorecardMetric(
          title: 'Model R²',
          value: '${(reg.rSquared * 100).toStringAsFixed(1)}%',
          subtitle: 'Adj R²: ${(reg.adjRSquared * 100).toStringAsFixed(1)}%',
          valueColor: AppColors.accent,
        ),
        ScorecardMetric(
          title: 'Annualized Alpha',
          value: '$alphaSign$alphaPct%${reg.alpha.stars}',
          subtitle: 't = ${reg.alpha.tStat.toStringAsFixed(2)} (p = ${reg.alpha.pVal.toStringAsFixed(3)})',
          valueColor: alphaColor,
        ),
        ScorecardMetric(
          title: 'Tracking Residual',
          value: '${(reg.annualizedResidualStdErr * 100).toStringAsFixed(2)}%',
          subtitle: 'Monthly SE: ${(reg.residualStdErr * 100).toStringAsFixed(2)}%',
        ),
        ScorecardMetric(
          title: 'F-Statistic',
          value: reg.fStat.toStringAsFixed(1),
          subtitle: '${reg.sampleSize} months (${fund.ticker})',
        ),
      ],
    );
  }

  Widget _buildLoadingsTable(FactorFund fund, FactorModel model, RegressionResult reg) {
    return AnalyticsTableCard(
      title: '${fund.ticker} — ${model.name} Loadings',
      columns: const [
        DataColumn(label: Text('Factor')),
        DataColumn(label: Text('Beta (β)'), numeric: true),
        DataColumn(label: Text('Std Err'), numeric: true),
        DataColumn(label: Text('t-Stat'), numeric: true),
        DataColumn(label: Text('p-Value'), numeric: true),
        DataColumn(label: Text('Sig')),
      ],
      rows: reg.loadings.map((l) {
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
                  Text(l.symbol, style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            DataCell(Text(l.beta.toStringAsFixed(3))),
            DataCell(Text(l.stdError.toStringAsFixed(3))),
            DataCell(Text(l.tStat.toStringAsFixed(2))),
            DataCell(Text(l.pVal.toStringAsFixed(4))),
            DataCell(
              Text(
                l.stars,
                style: const TextStyle(color: AppColors.warning, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildAttributionCard(FactorFund fund, FactorAttributionResult attribution) {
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
                        color: f.contribution >= 0 ? AppColors.positive : AppColors.negative,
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
                const Text('Unexplained Alpha (α)', style: TextStyle(color: AppColors.textSecondary)),
                Text(
                  '${attribution.alphaContribution >= 0 ? '+' : ''}${(attribution.alphaContribution * 100).toStringAsFixed(2)}%',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: attribution.alphaContribution >= 0 ? AppColors.positive : AppColors.negative,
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
                  style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
                Text(
                  '${attribution.totalExplainedAnnualizedReturn >= 0 ? '+' : ''}${(attribution.totalExplainedAnnualizedReturn * 100).toStringAsFixed(2)}%/yr',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.accent),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

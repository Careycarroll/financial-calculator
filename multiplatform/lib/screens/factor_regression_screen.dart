import 'package:flutter/material.dart';
import '../engine/factor_engine.dart';
import '../theme/app_theme.dart';
import '../widgets/factor_charts.dart';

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
  String _bulkStatus = '';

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

  void _applyBulkTickers(String raw) {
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

    final available = {for (final f in ds.preloadedFunds) f.ticker: f};
    final valid = <String>[];
    final unknown = <String>[];

    for (final t in tokens) {
      if (available.containsKey(t)) {
        valid.add(t);
      } else {
        unknown.add(t);
      }
    }

    setState(() {
      if (valid.isNotEmpty) {
        _activeTickers = valid;
        _focusTicker = valid.first;
        _bulkStatus = 'Loaded ${valid.length} fund${valid.length == 1 ? '' : 's'}'
            '${unknown.isNotEmpty ? ' · Not in preloaded set: ${unknown.join(', ')}' : ''}';
      } else {
        _bulkStatus = 'No matching preloaded funds for: ${unknown.join(', ')}';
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

    final model = ds.models.firstWhere(
      (m) => m.id == _selectedModelId,
      orElse: () => ds.models.first,
    );

    final focusFund = ds.preloadedFunds.firstWhere(
      (f) => f.ticker == _focusTicker,
      orElse: () => ds.preloadedFunds.first,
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

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(ds, model),
              const SizedBox(height: 16),
              _buildControlsCard(ds, model),
              const SizedBox(height: 16),
              if (regError != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(regError, style: const TextStyle(color: AppColors.negative)),
                  ),
                )
              else if (regression != null) ...[
                _buildScorecards(focusFund, regression),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 860;
                    final tableCard = _buildLoadingsTableCard(focusFund, model, regression!);
                    final barCard = _buildLoadingsChartCard(focusFund, regression);
                    if (wide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: tableCard),
                          const SizedBox(width: 16),
                          Expanded(flex: 2, child: barCard),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        tableCard,
                        const SizedBox(height: 16),
                        barCard,
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                _buildRollingCard(focusFund, regression, rolling),
                if (attribution != null) ...[
                  const SizedBox(height: 16),
                  _buildAttributionCard(focusFund, attribution),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(FactorDataset ds, FactorModel model) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Factor Regression & Style Analysis',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Multivariate OLS across Kenneth French factors (${ds.factorSeries.first.date} to ${ds.factorSeries.last.date}) · ${model.name}',
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  Widget _buildControlsCard(FactorDataset ds, FactorModel model) {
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
                final selected = m.id == _selectedModelId;
                return ChoiceChip(
                  label: Text(m.shortName),
                  selected: selected,
                  onSelected: (_) => setState(() => _selectedModelId = m.id),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            const Text(
              'Active Funds (click a chip to focus)',
              style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ds.preloadedFunds.map((f) {
                final isFocus = f.ticker == _focusTicker;
                final isActive = _activeTickers.contains(f.ticker);
                return FilterChip(
                  label: Text(f.ticker),
                  tooltip: f.name,
                  selected: isFocus,
                  side: BorderSide(
                    color: isFocus
                        ? AppColors.accent
                        : (isActive ? AppColors.positive.withValues(alpha: 0.6) : AppColors.border),
                  ),
                  onSelected: (_) {
                    setState(() {
                      if (!_activeTickers.contains(f.ticker)) {
                        _activeTickers = [..._activeTickers, f.ticker];
                      }
                      _focusTicker = f.ticker;
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _bulkController,
                    decoration: const InputDecoration(
                      hintText: 'Paste space, comma, or newline-delimited tickers (e.g. IJS IWN RZV VBR)...',
                    ),
                    onSubmitted: _applyBulkTickers,
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: () => _applyBulkTickers(_bulkController.text),
                  child: const Text('Load Tickers'),
                ),
              ],
            ),
            if (_bulkStatus.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                _bulkStatus,
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildScorecards(FactorFund fund, RegressionResult reg) {
    final alphaPct = (reg.alpha.annualized * 100).toStringAsFixed(2);
    final alphaSign = reg.alpha.annualized >= 0 ? '+' : '';
    final alphaColor = reg.alpha.annualized >= 0 ? AppColors.positive : AppColors.negative;

    final cards = [
      ('Model R²', '${(reg.rSquared * 100).toStringAsFixed(1)}%', 'Adj R²: ${(reg.adjRSquared * 100).toStringAsFixed(1)}%', AppColors.accent),
      ('Annualized Alpha', '$alphaSign$alphaPct%${reg.alpha.stars}', 't = ${reg.alpha.tStat.toStringAsFixed(2)} (p = ${reg.alpha.pVal.toStringAsFixed(3)})', alphaColor),
      ('Tracking Residual', '${(reg.annualizedResidualStdErr * 100).toStringAsFixed(2)}%', 'Monthly SE: ${(reg.residualStdErr * 100).toStringAsFixed(2)}%', AppColors.textPrimary),
      ('F-Statistic', reg.fStat.toStringAsFixed(1), '${reg.sampleSize} months (${fund.ticker})', AppColors.textPrimary),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 820 ? 4 : (constraints.maxWidth >= 460 ? 2 : 1);
        final itemWidth = (constraints.maxWidth - (cols - 1) * 12) / cols;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: cards.map((c) {
            return SizedBox(
              width: itemWidth,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.$1, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                      const SizedBox(height: 6),
                      Text(c.$2, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: c.$4)),
                      const SizedBox(height: 4),
                      Text(c.$3, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildLoadingsTableCard(FactorFund fund, FactorModel model, RegressionResult reg) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${fund.ticker} — ${model.name} Loadings',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowHeight: 36,
                dataRowMinHeight: 36,
                dataRowMaxHeight: 42,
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
                      DataCell(Text(l.stars, style: const TextStyle(color: AppColors.warning, fontWeight: FontWeight.w700))),
                    ],
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingsChartCard(FactorFund fund, RegressionResult reg) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${fund.ticker} Exposure Profile',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 12),
            FactorLoadingsChart(loadings: reg.loadings),
          ],
        ),
      ),
    );
  }

  Widget _buildRollingCard(
    FactorFund fund,
    RegressionResult reg,
    List<RollingRegressionPoint> rolling,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${fund.ticker} Rolling Factor Drift (${_rollingMonths}M Window)',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                ),
                Wrap(
                  spacing: 6,
                  children: [24, 36, 48, 60].map((w) {
                    return ChoiceChip(
                      label: Text('${w}M'),
                      selected: _rollingMonths == w,
                      onSelected: (_) => setState(() => _rollingMonths = w),
                    );
                  }).toList(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            RollingLoadingsChart(points: rolling, factorMeta: reg.loadings),
          ],
        ),
      ),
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
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 10),
            ...attribution.factors.map((f) {
              final pct = (f.contribution * 100).toStringAsFixed(2);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('${f.symbol} (β = ${f.beta.toStringAsFixed(2)})',
                        style: const TextStyle(color: AppColors.textSecondary)),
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
                const Text('Total Explained Excess Return',
                    style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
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

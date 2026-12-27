part of 'portfolio_optimizer_screen.dart';

extension _PortfolioOptimizerChartsPart on _PortfolioOptimizerScreenState {
  Widget _buildPortfolioGrowthChart(PortfolioOptimizationResult res) {
    return ChartCard(
      title: 'Portfolio Growth (\$10,000 Initial)',
      infoText:
          'Tracks cumulative growth of Optimal vs. Provided vs. Benchmark.',
      child: MultiSeriesLineChart(
        storageId: 'opt_growth',
        unitSuffix: '',
        series: [
          OverlayLineSeries(
            label: 'Optimal (${res.goal.label})',
            color: AppColors.positive,
            dates: res.dates,
            values: res.optimalGrowth,
          ),
          OverlayLineSeries(
            label: 'Provided (${res.baseline.label})',
            color: AppColors.accent,
            dates: res.dates,
            values: res.baselineGrowth,
          ),
          OverlayLineSeries(
            label: res.benchmarkTicker,
            color: AppColors.warning,
            dates: res.dates,
            values: res.benchmarkGrowth,
          ),
        ],
      ),
    );
  }

  Widget _buildAnnualReturnsChart(PortfolioOptimizationResult res) {
    final barRows = [
      for (final a in res.annualRows)
        BacktestAnnualRow(
          year: a.year,
          portfolioReturn: a.optimalReturn,
          benchmarkReturn: a.baselineReturn,
        ),
    ];
    return ChartCard(
      title: 'Annual Returns (Optimal vs. Provided)',
      child: AnnualComparisonBarChart(
        storageId: 'opt_annual',
        portfolioLabel: 'Optimal',
        benchmarkLabel: 'Provided',
        rows: barRows,
      ),
    );
  }

  Widget _buildHistoryCharts(PortfolioOptimizationResult res) {
    return Column(
      children: [
        _buildPortfolioGrowthChart(res),
        if (res.annualRows.isNotEmpty) ...[
          const SizedBox(height: 14),
          _buildAnnualReturnsChart(res),
        ],
      ],
    );
  }

  Widget _buildFrontierSection(PortfolioOptimizationResult res) {
    return Column(
      children: [
        _buildEfficientFrontierChart(res),
        const SizedBox(height: 14),
        _buildFrontierTransitionChart(res),
      ],
    );
  }

  Widget _buildEfficientFrontierChart(PortfolioOptimizationResult res) {
    final pts = <FrontierPoint>[
      for (final r in res.assetRows)
        FrontierPoint(
          label: r.ticker,
          risk: r.standaloneVol * 100.0,
          ret: r.expectedReturn * 100.0,
        ),
      FrontierPoint(
        label: 'Provided',
        risk: res.baselineMetrics.volatility * 100.0,
        ret: res.baselineMetrics.expectedReturn * 100.0,
        isPortfolio: true,
      ),
      FrontierPoint(
        label: 'Optimal',
        risk: res.optimalMetrics.volatility * 100.0,
        ret: res.optimalMetrics.expectedReturn * 100.0,
        isPortfolio: true,
      ),
    ];
    final curve = [
      for (final p in res.frontier)
        FrontierPoint(
          label: p.label,
          risk: p.volatility * 100.0,
          ret: p.expectedReturn * 100.0,
        ),
    ];
    return ChartCard(
      title: 'Efficient Frontier & Portfolio Placement',
      infoText:
          'Shows individual holdings, Provided portfolio, and Optimal portfolio against the efficient frontier.',
      child: SizedBox(
        height: 260,
        child: EfficientFrontierChart(frontierCurve: curve, assets: pts),
      ),
    );
  }

  Widget _buildFrontierTransitionChart(PortfolioOptimizationResult res) {
    return ChartCard(
      title: 'Portfolio Transition Map (Weight Shift Along Frontier)',
      child: FrontierTransitionChart(
        tickers: res.tickers,
        frontier: res.frontier,
      ),
    );
  }

  Widget _buildCorrelationSection(PortfolioOptimizationResult res) {
    return ChartCard(
      title: 'Asset Correlation Matrix (${res.sampleMonths}M)',
      infoText: 'Pairwise return correlations across the active holdings.',
      child: CorrelationHeatmapGrid(
        labels: res.tickers,
        matrix: res.corrMatrix,
      ),
    );
  }

  Widget _buildRegimeTable(PortfolioOptimizationResult res) {
    String pct(double v) => '${(v * 100).toStringAsFixed(2)}%';
    return AnalyticsTableCard(
      title: 'Market Regime Performance (Annualized)',
      infoText: 'Compares annualized return across Bull, Bear, Low-Volatility, and High-Volatility months.',
      columns: [
        const DataColumn(label: Text('Market Regime')),
        const DataColumn(label: Text('Months'), numeric: true),
        const DataColumn(label: Text('Provided'), numeric: true),
        const DataColumn(label: Text('Optimal'), numeric: true),
        DataColumn(label: Text(res.benchmarkTicker), numeric: true),
      ],
      rows: res.regimeRows.map((r) {
        final better = r.optimalCagr >= r.providedCagr;
        return DataRow(
          cells: [
            DataCell(
              Text(
                r.regime,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(Text('${r.months}')),
            DataCell(Text(pct(r.providedCagr))),
            DataCell(
              Text(
                pct(r.optimalCagr),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: better ? AppColors.positive : AppColors.accent,
                ),
              ),
            ),
            DataCell(Text(pct(r.benchmarkCagr))),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildHistoricalDrawdownChart(PortfolioOptimizationResult res) {
    return ChartCard(
      title: 'Historical Drawdowns (%)',
      child: MultiSeriesLineChart(
        storageId: 'opt_drawdown',
        unitSuffix: '%',
        series: [
          OverlayLineSeries(
            label: 'Optimal DD',
            color: AppColors.positive,
            dates: res.dates,
            values: res.optimalDrawdownPct,
          ),
          OverlayLineSeries(
            label: 'Provided DD',
            color: AppColors.negative,
            dates: res.dates,
            values: res.baselineDrawdownPct,
          ),
        ],
      ),
    );
  }

  Widget _buildTopDrawdownsTable(PortfolioOptimizationResult res) {
    return AnalyticsTableCard(
      title: 'Optimal Portfolio — Top Drawdown Periods',
      columns: const [
        DataColumn(label: Text('Start')),
        DataColumn(label: Text('Trough')),
        DataColumn(label: Text('Recovery')),
        DataColumn(label: Text('Depth'), numeric: true),
        DataColumn(label: Text('Length (M)'), numeric: true),
      ],
      rows: res.optimalTopDrawdowns
          .map(
            (d) => DataRow(
              cells: [
                DataCell(Text(d.start)),
                DataCell(Text(d.trough)),
                DataCell(Text(d.recovery)),
                DataCell(
                  Text(
                    '${d.depthPct.toStringAsFixed(2)}%',
                    style: TextStyle(
                      color: AppColors.negative,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                DataCell(Text('${d.lengthMonths}')),
              ],
            ),
          )
          .toList(),
    );
  }

  Widget _buildRollingReturnChart(PortfolioOptimizationResult res) {
    return ChartCard(
      title: 'Rolling 36M Annualized Return (%)',
      child: MultiSeriesLineChart(
        storageId: 'opt_rolling_36m',
        unitSuffix: '%',
        series: [
          OverlayLineSeries(
            label: 'Optimal',
            color: AppColors.positive,
            dates: res.rolling3YDates,
            values: res.rolling3YOpt,
          ),
          OverlayLineSeries(
            label: 'Provided',
            color: AppColors.accent,
            dates: res.rolling3YDates,
            values: res.rolling3YBase,
          ),
          OverlayLineSeries(
            label: res.benchmarkTicker,
            color: AppColors.warning,
            dates: res.rolling3YDates,
            values: res.rolling3YBench,
          ),
        ],
      ),
    );
  }

  Widget _buildDrawdownAndRollingSection(PortfolioOptimizationResult res) {
    return Column(
      children: [
        ChartCard(
          title: 'Historical Drawdowns (%)',
          child: MultiSeriesLineChart(
            storageId: 'opt_drawdown',
            unitSuffix: '%',
            series: [
              OverlayLineSeries(
                label: 'Optimal DD',
                color: AppColors.positive,
                dates: res.dates,
                values: res.optimalDrawdownPct,
              ),
              OverlayLineSeries(
                label: 'Provided DD',
                color: AppColors.negative,
                dates: res.dates,
                values: res.baselineDrawdownPct,
              ),
            ],
          ),
        ),
        if (res.optimalTopDrawdowns.isNotEmpty) ...[
          const SizedBox(height: 14),
          AnalyticsTableCard(
            title: 'Optimal Portfolio — Top Drawdown Periods',
            columns: const [
              DataColumn(label: Text('Start')),
              DataColumn(label: Text('Trough')),
              DataColumn(label: Text('Recovery')),
              DataColumn(label: Text('Depth'), numeric: true),
              DataColumn(label: Text('Length (M)'), numeric: true),
            ],
            rows: res.optimalTopDrawdowns
                .map(
                  (d) => DataRow(
                    cells: [
                      DataCell(Text(d.start)),
                      DataCell(Text(d.trough)),
                      DataCell(Text(d.recovery)),
                      DataCell(
                        Text(
                          '${d.depthPct.toStringAsFixed(2)}%',
                          style: TextStyle(
                            color: AppColors.negative,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      DataCell(Text('${d.lengthMonths}')),
                    ],
                  ),
                )
                .toList(),
          ),
        ],
        if (res.rolling3YDates.length >= 2) ...[
          const SizedBox(height: 14),
          ChartCard(
            title: 'Rolling 36M Annualized Return (%)',
            child: MultiSeriesLineChart(
              storageId: 'opt_rolling_36m',
              unitSuffix: '%',
              series: [
                OverlayLineSeries(
                  label: 'Optimal',
                  color: AppColors.positive,
                  dates: res.rolling3YDates,
                  values: res.rolling3YOpt,
                ),
                OverlayLineSeries(
                  label: 'Provided',
                  color: AppColors.accent,
                  dates: res.rolling3YDates,
                  values: res.rolling3YBase,
                ),
                OverlayLineSeries(
                  label: res.benchmarkTicker,
                  color: AppColors.warning,
                  dates: res.rolling3YDates,
                  values: res.rolling3YBench,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

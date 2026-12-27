part of 'portfolio_backtest_screen.dart';

extension _PortfolioBacktestTablesPart on _PortfolioBacktestScreenState {
  Widget _buildHighlightsBluf(PortfolioBacktestResult res, String benchTicker) {
    final p = res.portfolioStats;
    final b = res.benchmarkStats;
    final cagrDelta = (p.cagr - b.cagr) * 100.0;
    final ddDelta = (p.maxDrawdown - b.maxDrawdown) * 100.0;
    final volDelta = (p.annualVolatility - b.annualVolatility) * 100.0;
    final sharpeDelta = p.sharpeRatio - b.sharpeRatio;
    final outperformed = p.cagr >= b.cagr;
    final lowerRisk = p.annualVolatility <= b.annualVolatility;
    final shallowerDd = p.maxDrawdown >= b.maxDrawdown;

    final startDate = res.trajectory.first.date;
    final endDate = res.trajectory.last.date;

    Widget insightRow({
      required IconData icon,
      required Color color,
      required String label,
      required String value,
      required String delta,
    }) {
      return Padding(
        padding: const EdgeInsets.only(top: 9),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 10),
            SizedBox(
              width: 100,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            Expanded(
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            Text(
              delta,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          outperformed
                              ? Icons.check_circle
                              : Icons.warning_amber_rounded,
                          size: 22,
                          color: outperformed
                              ? AppColors.positive
                              : AppColors.warning,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          outperformed
                              ? 'Outperformed $benchTicker by +${cagrDelta.toStringAsFixed(2)}%/yr'
                              : 'Trailed $benchTicker by ${cagrDelta.toStringAsFixed(2)}%/yr',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: outperformed
                                ? AppColors.positive
                                : AppColors.negative,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      '$startDate → $endDate (${res.months}M)',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                Divider(color: AppColors.border, height: 22),
                insightRow(
                  icon: Icons.trending_up,
                  color: outperformed ? AppColors.positive : AppColors.negative,
                  label: 'Growth',
                  value:
                      '\$${(p.finalBalance / 1000).toStringAsFixed(1)}k vs. \$${(b.finalBalance / 1000).toStringAsFixed(1)}k',
                  delta:
                      '${p.finalBalance >= b.finalBalance ? '+' : ''}\$${((p.finalBalance - b.finalBalance) / 1000).toStringAsFixed(1)}k',
                ),
                insightRow(
                  icon: Icons.show_chart,
                  color: lowerRisk ? AppColors.positive : AppColors.warning,
                  label: 'Volatility',
                  value:
                      '${(p.annualVolatility * 100).toStringAsFixed(2)}% vs. ${(b.annualVolatility * 100).toStringAsFixed(2)}%',
                  delta:
                      '${volDelta >= 0 ? '+' : ''}${volDelta.toStringAsFixed(2)}%',
                ),
                insightRow(
                  icon: Icons.shield_outlined,
                  color: shallowerDd ? AppColors.positive : AppColors.negative,
                  label: 'Drawdown',
                  value:
                      '${(p.maxDrawdown * 100).toStringAsFixed(1)}% vs. ${(b.maxDrawdown * 100).toStringAsFixed(1)}%',
                  delta:
                      '${ddDelta >= 0 ? '+' : ''}${ddDelta.toStringAsFixed(1)}% ${shallowerDd ? 'shallower' : 'deeper'}',
                ),
                insightRow(
                  icon: Icons.speed,
                  color: sharpeDelta >= 0
                      ? AppColors.positive
                      : AppColors.negative,
                  label: 'Sharpe',
                  value:
                      '${p.sharpeRatio.toStringAsFixed(2)} vs. ${b.sharpeRatio.toStringAsFixed(2)}',
                  delta:
                      '${sharpeDelta >= 0 ? '+' : ''}${sharpeDelta.toStringAsFixed(2)}',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        ScorecardGrid(
          metrics: [
            ScorecardMetric(
              title: 'Final Portfolio Balance',
              value: '\$${(p.finalBalance / 1000).toStringAsFixed(1)}k',
              subtitle:
                  '$benchTicker: \$${(b.finalBalance / 1000).toStringAsFixed(1)}k',
              valueColor: AppColors.accent,
            ),
            ScorecardMetric(
              title: 'Portfolio CAGR',
              value: '${(p.cagr * 100).toStringAsFixed(2)}%',
              subtitle: '$benchTicker: ${(b.cagr * 100).toStringAsFixed(2)}%',
              valueColor: outperformed ? AppColors.positive : AppColors.warning,
              traceBuilder: () => FormulaCatalog.fromCatalog(
                metric: 'cagr',
                value: '${(p.cagr * 100).toStringAsFixed(2)}%',
                terms: {
                  'V_start': '\$${p.initialBalance.toStringAsFixed(0)}',
                  'V_end': '\$${p.finalBalance.toStringAsFixed(0)}',
                  'years': (res.months / 12.0).toStringAsFixed(2),
                },
              )!,
            ),
            ScorecardMetric(
              title: 'Sharpe / Sortino',
              value: p.sharpeRatio.toStringAsFixed(2),
              subtitle: 'Sortino: ${p.sortinoRatio.toStringAsFixed(2)}',
              traceBuilder: () => FormulaCatalog.fromCatalog(
                metric: 'sharpe',
                value: p.sharpeRatio.toStringAsFixed(2),
                terms: {
                  'R_p': '${(p.cagr * 100).toStringAsFixed(2)}%',
                  'sigma_p': '${(p.annualVolatility * 100).toStringAsFixed(2)}%',
                  'Sortino': p.sortinoRatio.toStringAsFixed(2),
                },
              )!,
            ),
            ScorecardMetric(
              title: 'Max Drawdown',
              value: '${(p.maxDrawdown * 100).toStringAsFixed(1)}%',
              subtitle:
                  '$benchTicker: ${(b.maxDrawdown * 100).toStringAsFixed(1)}%',
              valueColor: AppColors.negative,
              traceBuilder: () => FormulaCatalog.fromCatalog(
                metric: 'maxDrawdown',
                value: '${(p.maxDrawdown * 100).toStringAsFixed(1)}%',
                terms: {
                  'VaR_95_mo': '${(p.var95Monthly * 100).toStringAsFixed(2)}%',
                  'CVaR_95_mo': '${(p.cvar95Monthly * 100).toStringAsFixed(2)}%',
                },
              )!,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSummaryTable(PortfolioBacktestResult res, String benchTicker) {
    final p = res.portfolioStats;
    final b = res.benchmarkStats;
    String pct(double v) => '${(v * 100).toStringAsFixed(2)}%';
    String money(double v) => '\$${v.toStringAsFixed(0)}';

    final rows = [
      (
        'Initial Balance',
        money(p.initialBalance),
        money(b.initialBalance),
        AppColors.textPrimary,
      ),
      (
        'Total Contributed',
        money(p.totalContributed),
        money(b.totalContributed),
        AppColors.textPrimary,
      ),
      (
        'Final Balance',
        money(p.finalBalance),
        money(b.finalBalance),
        benchmarkCompareColor(p.finalBalance, b.finalBalance),
      ),
      ('CAGR', pct(p.cagr), pct(b.cagr), benchmarkCompareColor(p.cagr, b.cagr)),
      (
        'Volatility (Stdev)',
        pct(p.annualVolatility),
        pct(b.annualVolatility),
        benchmarkCompareColor(
          p.annualVolatility,
          b.annualVolatility,
          higherIsBetter: false,
        ),
      ),
      (
        'Best Year',
        '${p.bestYear.year}: ${pct(p.bestYear.ret)}',
        '${b.bestYear.year}: ${pct(b.bestYear.ret)}',
        benchmarkCompareColor(p.bestYear.ret, b.bestYear.ret),
      ),
      (
        'Worst Year',
        '${p.worstYear.year}: ${pct(p.worstYear.ret)}',
        '${b.worstYear.year}: ${pct(b.worstYear.ret)}',
        benchmarkCompareColor(p.worstYear.ret, b.worstYear.ret),
      ),
      (
        'Max Drawdown',
        pct(p.maxDrawdown),
        pct(b.maxDrawdown),
        benchmarkCompareColor(p.maxDrawdown, b.maxDrawdown),
      ),
      (
        'Sharpe Ratio',
        p.sharpeRatio.toStringAsFixed(2),
        b.sharpeRatio.toStringAsFixed(2),
        benchmarkCompareColor(p.sharpeRatio, b.sharpeRatio),
      ),
      (
        'Sortino Ratio',
        p.sortinoRatio.toStringAsFixed(2),
        b.sortinoRatio.toStringAsFixed(2),
        benchmarkCompareColor(p.sortinoRatio, b.sortinoRatio),
      ),
    ];

    return AnalyticsTableCard(
      title: 'Portfolio Performance Summary (${res.months}M)',
      columns: [
        const DataColumn(label: Text('Metric')),
        const DataColumn(label: Text('Portfolio'), numeric: true),
        DataColumn(label: Text(benchTicker), numeric: true),
      ],
      rows: rows
          .map(
            (r) => DataRow(
              cells: [
                DataCell(
                  Text(
                    r.$1,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
                DataCell(
                  Text(
                    r.$2,
                    style: TextStyle(fontWeight: FontWeight.w600, color: r.$4),
                  ),
                ),
                DataCell(
                  Text(
                    r.$3,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
          )
          .toList(),
    );
  }

  Widget _buildTrailingTable(
    List<BacktestTrailingRow> rows,
    String benchTicker,
  ) {
    String pct(double v) => '${(v * 100).toStringAsFixed(2)}%';
    return AnalyticsTableCard(
      title: 'Trailing Returns vs. $benchTicker',
      columns: [
        const DataColumn(label: Text('Period')),
        const DataColumn(label: Text('Portfolio'), numeric: true),
        DataColumn(label: Text(benchTicker), numeric: true),
        const DataColumn(label: Text('Excess'), numeric: true),
      ],
      rows: rows.map((r) {
        return DataRow(
          cells: [
            DataCell(
              Text(
                r.label,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text(
                pct(r.portfolioCagr),
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: benchmarkCompareColor(
                    r.portfolioCagr,
                    r.benchmarkCagr,
                  ),
                ),
              ),
            ),
            DataCell(Text(pct(r.benchmarkCagr))),
            DataCell(
              Text(
                '${r.excess >= 0 ? '+' : ''}${pct(r.excess)}',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: r.excess >= 0
                      ? AppColors.positive
                      : AppColors.negative,
                ),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildHoldingsContributionTable(List<HoldingContributionRow> rows) {
    String pct(double v) => '${(v * 100).toStringAsFixed(2)}%';
    return AnalyticsTableCard(
      title: 'Portfolio Holdings Return & Risk Contribution',
      columns: const [
        DataColumn(label: Text('Ticker')),
        DataColumn(label: Text('Weight'), numeric: true),
        DataColumn(label: Text('CAGR'), numeric: true),
        DataColumn(label: Text('Volatility'), numeric: true),
        DataColumn(label: Text('Return Contrib'), numeric: true),
        DataColumn(label: Text('Risk Contrib'), numeric: true),
      ],
      rows: rows.map((r) {
        return DataRow(
          cells: [
            DataCell(
              Text(
                r.ticker,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataCell(Text('${r.weightPct.toStringAsFixed(1)}%')),
            DataCell(Text(pct(r.cagr))),
            DataCell(Text(pct(r.volatility))),
            DataCell(Text('${r.returnContributionPct.toStringAsFixed(1)}%')),
            DataCell(Text('${r.riskContributionPct.toStringAsFixed(1)}%')),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildRiskAndReturnTable(
    PortfolioBacktestResult res,
    String benchTicker,
  ) {
    final pRets = [for (final t in res.trajectory) t.portfolioReturn];
    final bRets = [for (final t in res.trajectory) t.benchmarkReturn];
    final pairs = [
      for (final t in res.trajectory)
        AlignedReturnPair(
          date: t.date,
          rFund: t.portfolioReturn,
          rBench: t.benchmarkReturn,
        ),
    ];

    final pTail = computeTailRiskMetrics(
      pRets,
      annualRf: _ws.riskFreeRateAnnual,
    );
    final bTail = computeTailRiskMetrics(
      bRets,
      annualRf: _ws.riskFreeRateAnnual,
    );
    final capm = runCapmRegression(pairs, annualRf: _ws.riskFreeRateAnnual);
    final capture = computeDualBetaAndCapture(pairs);

    String pct(double v) => '${(v * 100).toStringAsFixed(2)}%';
    String num2(double v) => v.toStringAsFixed(2);

    final rows = [
      (
        'Arithmetic Mean (Annualized)',
        pct(pTail.arithmeticMeanAnnual),
        pct(bTail.arithmeticMeanAnnual),
        benchmarkCompareColor(
          pTail.arithmeticMeanAnnual,
          bTail.arithmeticMeanAnnual,
        ),
      ),
      (
        'Geometric Mean (CAGR)',
        pct(pTail.geometricMeanAnnual),
        pct(bTail.geometricMeanAnnual),
        benchmarkCompareColor(
          pTail.geometricMeanAnnual,
          bTail.geometricMeanAnnual,
        ),
      ),
      (
        'Downside Deviation (Annualized)',
        pct(pTail.downsideDeviationAnnual),
        pct(bTail.downsideDeviationAnnual),
        benchmarkCompareColor(
          pTail.downsideDeviationAnnual,
          bTail.downsideDeviationAnnual,
          higherIsBetter: false,
        ),
      ),
      (
        'Skewness',
        num2(pTail.skewness),
        num2(bTail.skewness),
        AppColors.textPrimary,
      ),
      (
        'Excess Kurtosis',
        num2(pTail.excessKurtosis),
        num2(bTail.excessKurtosis),
        AppColors.textPrimary,
      ),
      (
        'Historical VaR (5% Monthly)',
        pct(pTail.historicalVar95Monthly),
        pct(bTail.historicalVar95Monthly),
        benchmarkCompareColor(
          pTail.historicalVar95Monthly,
          bTail.historicalVar95Monthly,
        ),
      ),
      (
        'Conditional VaR / CVaR (5% Monthly)',
        pct(pTail.cvar95Monthly),
        pct(bTail.cvar95Monthly),
        benchmarkCompareColor(pTail.cvar95Monthly, bTail.cvar95Monthly),
      ),
      (
        'Beta (vs. $benchTicker)',
        num2(capm.beta),
        '1.00',
        AppColors.textPrimary,
      ),
      (
        'CAPM Alpha (Annualized)',
        pct(capm.annualizedAlpha),
        '0.00%',
        benchmarkCompareColor(capm.annualizedAlpha, 0.0),
      ),
      ('R²', pct(capm.rSquared), '100.00%', AppColors.textPrimary),
      (
        'Upside Capture',
        '${capture.upCapture.toStringAsFixed(1)}%',
        '100.0%',
        benchmarkCompareColor(capture.upCapture, 100.0),
      ),
      (
        'Downside Capture',
        '${capture.downCapture.toStringAsFixed(1)}%',
        '100.0%',
        benchmarkCompareColor(
          capture.downCapture,
          100.0,
          higherIsBetter: false,
        ),
      ),
      (
        'Positive Months',
        '${pTail.positiveMonthsPct.toStringAsFixed(1)}%',
        '${bTail.positiveMonthsPct.toStringAsFixed(1)}%',
        benchmarkCompareColor(pTail.positiveMonthsPct, bTail.positiveMonthsPct),
      ),
      (
        'Calmar Ratio (CAGR / |MaxDD|)',
        num2(res.portfolioStats.calmarRatio),
        num2(res.benchmarkStats.calmarRatio),
        benchmarkCompareColor(
          res.portfolioStats.calmarRatio,
          res.benchmarkStats.calmarRatio,
        ),
      ),
    ];

    return AnalyticsTableCard(
      title: 'Risk & Return Metrics (Portfolio vs. $benchTicker)',
      columns: [
        const DataColumn(label: Text('Metric')),
        const DataColumn(label: Text('Portfolio'), numeric: true),
        DataColumn(label: Text(benchTicker), numeric: true),
      ],
      rows: rows
          .map(
            (r) => DataRow(
              cells: [
                DataCell(
                  Text(
                    r.$1,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
                DataCell(
                  Text(
                    r.$2,
                    style: TextStyle(fontWeight: FontWeight.w600, color: r.$4),
                  ),
                ),
                DataCell(
                  Text(
                    r.$3,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
          )
          .toList(),
    );
  }

  Widget _buildMonthlyHeatmapTable(
    List<BacktestPoint> trajectory,
    List<BacktestAnnualRow> annuals,
  ) {
    final byYearMonth = <String, Map<int, double>>{};
    for (final pt in trajectory) {
      if (pt.date.length < 7) continue;
      final yr = pt.date.substring(0, 4);
      final mo = int.tryParse(pt.date.substring(5, 7)) ?? 0;
      if (mo >= 1 && mo <= 12) {
        byYearMonth.putIfAbsent(yr, () => {})[mo] = pt.portfolioReturn;
      }
    }
    final annMap = {for (final a in annuals) a.year: a.portfolioReturn};
    final years = byYearMonth.keys.toList()..sort((a, b) => b.compareTo(a));
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    return AnalyticsTableCard(
      title: 'Monthly Returns Calendar (%)',
      columns: [
        const DataColumn(label: Text('Year')),
        for (final m in months) DataColumn(label: Text(m), numeric: true),
        const DataColumn(label: Text('Annual'), numeric: true),
      ],
      rows: years.map((yr) {
        final mMap = byYearMonth[yr]!;
        final ann = annMap[yr] ?? 0.0;
        return DataRow(
          cells: [
            DataCell(
              Text(yr, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            for (int m = 1; m <= 12; m++)
              DataCell(
                mMap.containsKey(m)
                    ? Text(
                        '${(mMap[m]! * 100).toStringAsFixed(1)}%',
                        style: TextStyle(
                          fontSize: 12,
                          color: mMap[m]! >= 0
                              ? AppColors.positive
                              : AppColors.negative,
                        ),
                      )
                    : Text(
                        '—',
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
              ),
            DataCell(
              Text(
                '${(ann * 100).toStringAsFixed(1)}%',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: ann >= 0 ? AppColors.positive : AppColors.negative,
                ),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

}

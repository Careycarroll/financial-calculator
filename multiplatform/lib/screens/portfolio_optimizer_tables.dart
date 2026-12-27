part of 'portfolio_optimizer_screen.dart';

extension _PortfolioOptimizerTablesPart on _PortfolioOptimizerScreenState {
  Widget _buildScorecards(PortfolioOptimizationResult res) {
    final opt = res.optimalMetrics;
    final base = res.baselineMetrics;
    final dSharpe = opt.sharpe - base.sharpe;

    return ScorecardGrid(
      metrics: [
        ScorecardMetric(
          title: 'Optimal Return',
          value: '${(opt.expectedReturn * 100).toStringAsFixed(2)}%',
          subtitle:
              'Baseline: ${(base.expectedReturn * 100).toStringAsFixed(2)}%',
          valueColor: opt.expectedReturn >= base.expectedReturn
              ? AppColors.positive
              : AppColors.accent,
        ),
        ScorecardMetric(
          title: 'Optimal Volatility',
          value: '${(opt.volatility * 100).toStringAsFixed(2)}%',
          subtitle: 'Baseline: ${(base.volatility * 100).toStringAsFixed(2)}%',
          valueColor: opt.volatility <= base.volatility
              ? AppColors.positive
              : AppColors.warning,
          traceBuilder: () => FormulaCatalog.fromCatalog(
            metric: 'volatility',
            value: '${(opt.volatility * 100).toStringAsFixed(2)}%',
            terms: {
              'kappa(Sigma)': res.usedConditionNumber.toStringAsFixed(1),
              'shrinkage': '${(res.shrinkageIntensity * 100).toStringAsFixed(0)}%',
            },
          )!,
        ),
        ScorecardMetric(
          title: 'Sharpe / Sortino',
          value:
              '${opt.sharpe.toStringAsFixed(2)} / ${opt.sortino.toStringAsFixed(2)}',
          subtitle:
              'Δ Sharpe vs. base: ${dSharpe >= 0 ? '+' : ''}${dSharpe.toStringAsFixed(2)}',
          valueColor: dSharpe >= 0 ? AppColors.positive : AppColors.accent,
          traceBuilder: () => FormulaCatalog.fromCatalog(
            metric: 'sharpe',
            value: opt.sharpe.toStringAsFixed(2),
            terms: {
              'R_p': '${(opt.expectedReturn * 100).toStringAsFixed(2)}%',
              'sigma_p': '${(opt.volatility * 100).toStringAsFixed(2)}%',
              'Sortino': opt.sortino.toStringAsFixed(2),
            },
          )!,
        ),
        ScorecardMetric(
          title: 'CVaR 95% · κ(Σ)',
          value:
              '${(opt.cvar95 * 100).toStringAsFixed(1)}% · ${res.usedConditionNumber.toStringAsFixed(1)}',
          subtitle: res.covEstimator == CovarianceEstimator.ledoitWolf
              ? 'Shrinkage δ=${(res.shrinkageIntensity * 100).toStringAsFixed(0)}% (raw κ=${res.sampleConditionNumber.toStringAsFixed(1)})'
              : 'Raw sample covariance',
          infoText: 'CVaR 95% measures annualized expected loss in the worst 5% of months. Condition number κ(Σ) measures covariance matrix stability (lower is more stable).',
        ),
      ],
    );
  }

  Widget _buildProvidedDonut(PortfolioOptimizationResult res) {
    final baseSlices = [
      for (int i = 0; i < res.assetRows.length; i++)
        DonutSlice(
          label: res.assetRows[i].ticker,
          valuePct: res.assetRows[i].baselineWeight * 100.0,
          color: _PortfolioOptimizerScreenState._palette[i % _PortfolioOptimizerScreenState._palette.length],
        ),
    ];
    return ChartCard(
      title: 'Provided Portfolio (${res.baseline.label})',
      child: CompositionChart(
        storageId: 'opt_donut_provided',
        slices: baseSlices,
      ),
    );
  }

  Widget _buildOptimalDonut(PortfolioOptimizationResult res) {
    final optSlices = [
      for (int i = 0; i < res.assetRows.length; i++)
        DonutSlice(
          label: res.assetRows[i].ticker,
          valuePct: res.assetRows[i].optimalWeight * 100.0,
          color: _PortfolioOptimizerScreenState._palette[i % _PortfolioOptimizerScreenState._palette.length],
        ),
    ];
    return ChartCard(
      title: 'Optimal Portfolio (${res.goal.label})',
      infoText: 'Target capital weights solving the selected mandate under your min/max bounds.',
      child: CompositionChart(
        storageId: 'opt_donut_optimal',
        slices: optSlices,
      ),
    );
  }

  Widget _buildRiskDonut(PortfolioOptimizationResult res) {
    final riskSlices = [
      for (int i = 0; i < res.assetRows.length; i++)
        DonutSlice(
          label: res.assetRows[i].ticker,
          valuePct: math.max(0.0, res.assetRows[i].optimalRiskContrib * 100.0),
          color: _PortfolioOptimizerScreenState._palette[i % _PortfolioOptimizerScreenState._palette.length],
        ),
    ];
    return ChartCard(
      title: 'Optimal Risk Contribution (%)',
      infoText: 'Share of total portfolio variance contributed by each asset. Compare against capital weights to spot hidden risk concentration.',
      child: CompositionChart(
        storageId: 'opt_donut_risk',
        slices: riskSlices,
      ),
    );
  }

  Widget _buildDonutsRow(PortfolioOptimizationResult res) {
    final baseSlices = [
      for (int i = 0; i < res.assetRows.length; i++)
        DonutSlice(
          label: res.assetRows[i].ticker,
          valuePct: res.assetRows[i].baselineWeight * 100.0,
          color: _PortfolioOptimizerScreenState._palette[i % _PortfolioOptimizerScreenState._palette.length],
        ),
    ];
    final optSlices = [
      for (int i = 0; i < res.assetRows.length; i++)
        DonutSlice(
          label: res.assetRows[i].ticker,
          valuePct: res.assetRows[i].optimalWeight * 100.0,
          color: _PortfolioOptimizerScreenState._palette[i % _PortfolioOptimizerScreenState._palette.length],
        ),
    ];
    final riskSlices = [
      for (int i = 0; i < res.assetRows.length; i++)
        DonutSlice(
          label: res.assetRows[i].ticker,
          valuePct: math.max(0.0, res.assetRows[i].optimalRiskContrib * 100.0),
          color: _PortfolioOptimizerScreenState._palette[i % _PortfolioOptimizerScreenState._palette.length],
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final bCard = ChartCard(
          title: 'Provided Portfolio (${res.baseline.label})',
          child: AllocationDonutChart(slices: baseSlices),
        );
        final wCard = ChartCard(
          title: 'Optimal Portfolio (${res.goal.label})',
          infoText: 'Target capital weights solving the selected mandate under your min/max bounds.',
          child: AllocationDonutChart(slices: optSlices),
        );
        final rCard = ChartCard(
          title: 'Optimal Risk Contribution (%)',
          infoText: 'Share of total portfolio variance contributed by each asset. Compare against capital weights to spot hidden risk concentration.',
          child: AllocationDonutChart(slices: riskSlices),
        );
        final cardHeight = 365.0 + res.assetRows.length * 28.0;
        Widget minBox(Widget child) => ConstrainedBox(
          constraints: BoxConstraints(minHeight: cardHeight),
          child: child,
        );
        if (constraints.maxWidth >= 860) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: minBox(bCard)),
              const SizedBox(width: 12),
              Expanded(child: minBox(wCard)),
              const SizedBox(width: 12),
              Expanded(child: minBox(rCard)),
            ],
          );
        }
        if (constraints.maxWidth >= 560) {
          return Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: minBox(bCard)),
                  const SizedBox(width: 12),
                  Expanded(child: minBox(wCard)),
                ],
              ),
              const SizedBox(height: 12),
              rCard,
            ],
          );
        }
        return Column(
          children: [
            bCard,
            const SizedBox(height: 12),
            wCard,
            const SizedBox(height: 12),
            rCard,
          ],
        );
      },
    );
  }

  Widget _buildMetricsComparisonTable(PortfolioOptimizationResult res) {
    final o = res.optimalMetrics;
    final b = res.baselineMetrics;
    final m = res.benchmarkMetrics;

    DataRow row(
      String metric,
      String bStr,
      String oStr,
      String mStr,
      double diff, {
      bool lowerIsBetter = false,
    }) {
      final good = lowerIsBetter ? diff < 0 : diff > 0;
      final col = diff.abs() < 1e-4
          ? AppColors.textSecondary
          : (good ? AppColors.positive : AppColors.negative);
      return DataRow(
        cells: [
          DataCell(
            Text(metric, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          DataCell(Text(bStr)),
          DataCell(
            Text(
              oStr,
              style: TextStyle(fontWeight: FontWeight.w700, color: col),
            ),
          ),
          DataCell(Text(mStr)),
        ],
      );
    }

    return AnalyticsTableCard(
      title:
          'Portfolio Performance (Provided vs. Optimal vs. ${res.benchmarkTicker})',
      trailing: Wrap(
        spacing: 8,
        children: [
          FilledButton.icon(
            onPressed: () => _applyWeightsToWorkspace(res),
            icon: const Icon(Icons.sync, size: 16),
            label: const Text('Apply to Workspace'),
          ),
          OutlinedButton.icon(
            onPressed: () => _applyWeightsToWorkspace(res, openBacktest: true),
            icon: const Icon(Icons.play_arrow, size: 16),
            label: const Text('Backtest Optimal'),
          ),
        ],
      ),
      columns: [
        const DataColumn(label: Text('Metric')),
        const DataColumn(label: Text('Provided'), numeric: true),
        const DataColumn(label: Text('Optimal'), numeric: true),
        DataColumn(label: Text(res.benchmarkTicker), numeric: true),
      ],
      rows: [
        row('Start Balance', '\$10,000', '\$10,000', '\$10,000', 0),
        row(
          'End Balance',
          '\$${b.endBalance.toStringAsFixed(0)}',
          '\$${o.endBalance.toStringAsFixed(0)}',
          '\$${m.endBalance.toStringAsFixed(0)}',
          o.endBalance - b.endBalance,
        ),
        row(
          'Annualized Return (CAGR)',
          '${(b.cagr * 100).toStringAsFixed(2)}%',
          '${(o.cagr * 100).toStringAsFixed(2)}%',
          '${(m.cagr * 100).toStringAsFixed(2)}%',
          o.cagr - b.cagr,
        ),
        row(
          'Annual Volatility',
          '${(b.volatility * 100).toStringAsFixed(2)}%',
          '${(o.volatility * 100).toStringAsFixed(2)}%',
          '${(m.volatility * 100).toStringAsFixed(2)}%',
          o.volatility - b.volatility,
          lowerIsBetter: true,
        ),
        row(
          'Best Year',
          '${(b.bestYear * 100).toStringAsFixed(2)}%',
          '${(o.bestYear * 100).toStringAsFixed(2)}%',
          '${(m.bestYear * 100).toStringAsFixed(2)}%',
          o.bestYear - b.bestYear,
        ),
        row(
          'Worst Year',
          '${(b.worstYear * 100).toStringAsFixed(2)}%',
          '${(o.worstYear * 100).toStringAsFixed(2)}%',
          '${(m.worstYear * 100).toStringAsFixed(2)}%',
          o.worstYear - b.worstYear,
        ),
        row(
          'Max Drawdown',
          '${(b.maxDrawdown * 100).toStringAsFixed(2)}%',
          '${(o.maxDrawdown * 100).toStringAsFixed(2)}%',
          '${(m.maxDrawdown * 100).toStringAsFixed(2)}%',
          o.maxDrawdown - b.maxDrawdown,
        ),
        row(
          'Sharpe Ratio',
          b.sharpe.toStringAsFixed(2),
          o.sharpe.toStringAsFixed(2),
          m.sharpe.toStringAsFixed(2),
          o.sharpe - b.sharpe,
        ),
        row(
          'Sortino Ratio',
          b.sortino.toStringAsFixed(2),
          o.sortino.toStringAsFixed(2),
          m.sortino.toStringAsFixed(2),
          o.sortino - b.sortino,
        ),
        row(
          'Tail Risk (CVaR 95%)',
          '${(b.cvar95 * 100).toStringAsFixed(1)}%',
          '${(o.cvar95 * 100).toStringAsFixed(1)}%',
          '${(m.cvar95 * 100).toStringAsFixed(1)}%',
          o.cvar95 - b.cvar95,
        ),
        row(
          'Benchmark Correlation',
          b.benchCorr.toStringAsFixed(2),
          o.benchCorr.toStringAsFixed(2),
          '1.00',
          0,
        ),
        row(
          'Effective Risk Bets (ENB)',
          b.effectiveBets.toStringAsFixed(2),
          o.effectiveBets.toStringAsFixed(2),
          '1.00',
          o.effectiveBets - b.effectiveBets,
        ),
        row(
          'One-Way Turnover',
          '0.0%',
          '${res.oneWayTurnoverPct.toStringAsFixed(1)}%',
          '—',
          0,
        ),
        row(
          'Net CAGR (${_costBps.toStringAsFixed(0)} bps)',
          '${(b.cagr * 100).toStringAsFixed(2)}%',
          '${(res.netCagr * 100).toStringAsFixed(2)}%',
          '${(m.cagr * 100).toStringAsFixed(2)}%',
          res.netCagr - b.cagr,
        ),
      ],
    );
  }

  Widget _buildAllMandatesTable(PortfolioOptimizationResult res) {
    String shortLabel(OptimizationGoal g) => switch (g) {
      OptimizationGoal.maxSharpe => 'Max Sharpe',
      OptimizationGoal.minVol => 'Min Variance',
      OptimizationGoal.riskParity => 'Risk Parity (ERC)',
      OptimizationGoal.hrp => 'HRP',
      OptimizationGoal.minCvar => 'Min CVaR 95%',
      OptimizationGoal.maxKelly => 'Max Kelly',
      _ => g.label,
    };
    return AnalyticsTableCard(
      title: 'All-Mandate Comparison Matrix (Solve All)',
      infoText: 'Solves 6 institutional mandates simultaneously on your active basket & constraints. Click "Use" to switch the active studio mandate.',
      columns: const [
        DataColumn(label: Text('Mandate')),
        DataColumn(label: Text('CAGR'), numeric: true),
        DataColumn(label: Text('Vol'), numeric: true),
        DataColumn(label: Text('Sharpe'), numeric: true),
        DataColumn(label: Text('Sortino'), numeric: true),
        DataColumn(label: Text('Max DD'), numeric: true),
        DataColumn(label: Text('CVaR 95%'), numeric: true),
        DataColumn(label: Text('ENB'), numeric: true),
        DataColumn(label: Text('Turn %'), numeric: true),
        DataColumn(label: Text('Select')),
      ],
      rows: res.mandateComparison.map((m) {
        final active = m.goal == _goal;
        return DataRow(
          cells: [
            DataCell(
              Text(
                shortLabel(m.goal),
                style: TextStyle(
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? AppColors.accent : AppColors.textPrimary,
                ),
              ),
            ),
            DataCell(Text('${(m.cagr * 100).toStringAsFixed(2)}%')),
            DataCell(Text('${(m.volatility * 100).toStringAsFixed(2)}%')),
            DataCell(
              Text(
                m.sharpe.toStringAsFixed(2),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.positive,
                ),
              ),
            ),
            DataCell(Text(m.sortino.toStringAsFixed(2))),
            DataCell(
              Text(
                '${(m.maxDrawdown * 100).toStringAsFixed(1)}%',
                style: TextStyle(color: AppColors.negative),
              ),
            ),
            DataCell(Text('${(m.cvar95 * 100).toStringAsFixed(1)}%')),
            DataCell(Text(m.effectiveBets.toStringAsFixed(2))),
            DataCell(Text('${m.oneWayTurnoverPct.toStringAsFixed(1)}%')),
            DataCell(
              active
                  ? Text(
                      'Active',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.accent,
                        fontWeight: FontWeight.w700,
                      ),
                    )
                  : TextButton(
                      onPressed: () => _rebuild(() => _goal = m.goal),
                      child: const Text('Use'),
                    ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildWalkForwardSection(PortfolioOptimizationResult res) {
    final oos = res.walkForwardOos!;
    return ChartCard(
      title:
          'Out-of-Sample Walk-Forward Validation (${oos.rebalanceCount} Annual Rebalances)',
      infoText:
          'Re-solves the active mandate every 12M using ONLY trailing history available at that rebalance date (no look-ahead bias). OOS CAGR: ${(oos.oosCagr * 100).toStringAsFixed(2)}%, Vol: ${(oos.oosVol * 100).toStringAsFixed(2)}%, Sharpe: ${oos.oosSharpe.toStringAsFixed(2)}, Max DD: ${(oos.oosMaxDd * 100).toStringAsFixed(1)}%.',
      child: MultiSeriesLineChart(
        storageId: 'opt_walk_forward',
        unitSuffix: '',
        series: [
          OverlayLineSeries(
            label:
                'Walk-Forward OOS (Sharpe ${oos.oosSharpe.toStringAsFixed(2)})',
            color: AppColors.positive,
            dates: oos.dates,
            values: oos.oosGrowth,
          ),
          OverlayLineSeries(
            label: 'Provided (${res.baseline.label})',
            color: AppColors.accent,
            dates: oos.dates,
            values: oos.baselineGrowth,
          ),
        ],
      ),
    );
  }

  Widget _buildFactorExposureTable(PortfolioOptimizationResult res) {
    final opt = res.optimalFactorReg!;
    final prov = res.providedFactorReg!;
    const keys = ['mkt_rf', 'smb', 'hml', 'rmw', 'cma', 'mom'];
    const labels = {
      'mkt_rf': 'Market Beta (Mkt-RF)',
      'smb': 'Size (SMB)',
      'hml': 'Value (HML)',
      'rmw': 'Profitability (RMW)',
      'cma': 'Investment (CMA)',
      'mom': 'Momentum (MOM)',
    };

    double? betaOf(RegressionResult r, String k) =>
        r.loadings.where((c) => c.key == k).firstOrNull?.beta;

    return AnalyticsTableCard(
      title: 'FF6 Factor Exposure Check (Provided vs. Optimal)',
      infoText: 'Regresses both portfolios against the 6-Factor model to reveal whether optimization reduced market beta or shifted style tilts.',
      columns: const [
        DataColumn(label: Text('Factor / Metric')),
        DataColumn(label: Text('Provided'), numeric: true),
        DataColumn(label: Text('Optimal'), numeric: true),
        DataColumn(label: Text('Tilt Δ'), numeric: true),
      ],
      rows: [
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Annualized Alpha',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text('${(prov.alpha.annualized * 100).toStringAsFixed(2)}%'),
            ),
            DataCell(
              Text(
                '${(opt.alpha.annualized * 100).toStringAsFixed(2)}%',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: opt.alpha.annualized >= prov.alpha.annualized
                      ? AppColors.positive
                      : AppColors.negative,
                ),
              ),
            ),
            DataCell(
              Text(
                '${((opt.alpha.annualized - prov.alpha.annualized) * 100).toStringAsFixed(2)}%',
              ),
            ),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text('R-Squared', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
            DataCell(Text('${(prov.rSquared * 100).toStringAsFixed(1)}%')),
            DataCell(Text('${(opt.rSquared * 100).toStringAsFixed(1)}%')),
            DataCell(
              Text(
                '${((opt.rSquared - prov.rSquared) * 100).toStringAsFixed(1)}%',
              ),
            ),
          ],
        ),
        for (final k in keys)
          (() {
            final pb = betaOf(prov, k) ?? 0.0;
            final ob = betaOf(opt, k) ?? 0.0;
            final d = ob - pb;
            return DataRow(
              cells: [
                DataCell(
                  Text(
                    labels[k] ?? k,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                DataCell(Text(pb.toStringAsFixed(2))),
                DataCell(
                  Text(
                    ob.toStringAsFixed(2),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.accent,
                    ),
                  ),
                ),
                DataCell(Text('${d >= 0 ? '+' : ''}${d.toStringAsFixed(2)}')),
              ],
            );
          })(),
      ],
    );
  }

  Widget _buildTrailingReturnsTable(PortfolioOptimizationResult res) {
    String pct(double? v) =>
        v == null ? '—' : '${(v * 100).toStringAsFixed(2)}%';
    final b = res.baselineMetrics;
    final o = res.optimalMetrics;
    final m = res.benchmarkMetrics;

    return AnalyticsTableCard(
      title: 'Trailing Returns',
      columns: const [
        DataColumn(label: Text('Portfolio')),
        DataColumn(label: Text('1 Year'), numeric: true),
        DataColumn(label: Text('3 Year'), numeric: true),
        DataColumn(label: Text('5 Year'), numeric: true),
        DataColumn(label: Text('Full Sample'), numeric: true),
      ],
      rows: [
        DataRow(
          cells: [
            DataCell(Text('Provided (${res.baseline.label})')),
            DataCell(Text(pct(b.trailing1Y))),
            DataCell(Text(pct(b.trailing3Y))),
            DataCell(Text(pct(b.trailing5Y))),
            DataCell(Text(pct(b.cagr))),
          ],
        ),
        DataRow(
          cells: [
            DataCell(
              Text(
                'Optimal (${res.goal.label})',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.positive,
                ),
              ),
            ),
            DataCell(
              Text(
                pct(o.trailing1Y),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataCell(
              Text(
                pct(o.trailing3Y),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataCell(
              Text(
                pct(o.trailing5Y),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataCell(
              Text(
                pct(o.cagr),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        DataRow(
          cells: [
            DataCell(Text(res.benchmarkTicker)),
            DataCell(Text(pct(m.trailing1Y))),
            DataCell(Text(pct(m.trailing3Y))),
            DataCell(Text(pct(m.trailing5Y))),
            DataCell(Text(pct(m.cagr))),
          ],
        ),
      ],
    );
  }

  Widget _buildAssetWeightsTable(PortfolioOptimizationResult res) {
    return AnalyticsTableCard(
      title: 'Asset Expected Returns, Weights & Contributions',
      infoText: 'Compares capital weights against return contribution and variance risk contribution.',
      columns: const [
        DataColumn(label: Text('Ticker')),
        DataColumn(label: Text('Provided Wgt'), numeric: true),
        DataColumn(label: Text('Optimal Wgt'), numeric: true),
        DataColumn(label: Text('Shift'), numeric: true),
        DataColumn(label: Text('Ret Contrib'), numeric: true),
        DataColumn(label: Text('Risk Contrib'), numeric: true),
        DataColumn(label: Text('CAGR'), numeric: true),
        DataColumn(label: Text('Vol'), numeric: true),
        DataColumn(label: Text('Sharpe'), numeric: true),
      ],
      rows: res.assetRows.map((r) {
        final shift = (r.optimalWeight - r.baselineWeight) * 100.0;
        return DataRow(
          cells: [
            DataCell(
              Text(
                r.ticker,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataCell(Text('${(r.baselineWeight * 100).toStringAsFixed(1)}%')),
            DataCell(
              Text(
                '${(r.optimalWeight * 100).toStringAsFixed(1)}%',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ),
            DataCell(
              Text(
                '${shift >= 0 ? '+' : ''}${shift.toStringAsFixed(1)}%',
                style: TextStyle(
                  color: shift.abs() < 0.2
                      ? AppColors.textSecondary
                      : (shift > 0 ? AppColors.positive : AppColors.negative),
                ),
              ),
            ),
            DataCell(
              Text('${(r.optimalReturnContrib * 100).toStringAsFixed(1)}%'),
            ),
            DataCell(
              Text('${(r.optimalRiskContrib * 100).toStringAsFixed(1)}%'),
            ),
            DataCell(Text('${(r.expectedReturn * 100).toStringAsFixed(2)}%')),
            DataCell(Text('${(r.standaloneVol * 100).toStringAsFixed(2)}%')),
            DataCell(Text(r.standaloneSharpe.toStringAsFixed(2))),
          ],
        );
      }).toList(),
    );
  }

}

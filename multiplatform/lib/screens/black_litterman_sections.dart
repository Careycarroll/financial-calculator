part of 'black_litterman_screen.dart';

extension _BlackLittermanSectionsPart on _BlackLittermanScreenState {
  Widget _buildScorecards(BlackLittermanResult res) {
    final activeTilt =
        res.assets.fold<double>(0.0, (s, a) => s + a.weightDelta.abs()) *
        50.0; // one-way turnover %
    return ScorecardGrid(
      metrics: [
        ScorecardMetric(
          title: 'Posterior Return',
          value:
              '${(res.posteriorPortfolio.expectedReturn * 100).toStringAsFixed(2)}%',
          subtitle:
              'Prior: ${(res.priorPortfolio.expectedReturn * 100).toStringAsFixed(2)}%',
          valueColor: AppColors.positive,
          infoText: 'Expected annual return of the Black-Litterman optimal portfolio after blending prior and views.',
        ),
        ScorecardMetric(
          title: 'Posterior Volatility',
          value:
              '${(res.posteriorPortfolio.volatility * 100).toStringAsFixed(2)}%',
          subtitle:
              'Prior: ${(res.priorPortfolio.volatility * 100).toStringAsFixed(2)}%',
          valueColor: AppColors.accent,
        ),
        ScorecardMetric(
          title: 'Posterior Sharpe',
          value: res.posteriorPortfolio.sharpeRatio.toStringAsFixed(2),
          subtitle:
              'Prior: ${res.priorPortfolio.sharpeRatio.toStringAsFixed(2)}',
          valueColor: AppColors.warning,
        ),
        ScorecardMetric(
          title: 'Active Risk vs. Prior',
          value: '${(res.trackingErrorVsPrior * 100).toStringAsFixed(2)}%',
          subtitle:
              'Tilt: ${activeTilt.toStringAsFixed(1)}% · IR: ${res.informationRatioVsPrior.toStringAsFixed(2)}',
          infoText: 'Tracking Error and Information Ratio of the Black-Litterman portfolio relative to the Equilibrium Prior.',
        ),
      ],
    );
  }

  Widget _buildAutoComparisonCard(
    BlackLittermanResult res,
    List<BlAutoComparisonRow> rows,
  ) {
    return AnalyticsTableCard(
      title:
          'Auto-Generated Assumption Portfolios (Blend: ${_autoEmpiricalPct.toInt()}% Empirical)',
      infoText: 'Computes Sharpe Ratio, 12M Momentum, and Full CAGR views simultaneously so you can compare resulting portfolios side-by-side and load any view set with one click.',
      columns: [
        const DataColumn(label: Text('Assumption Basis')),
        const DataColumn(label: Text('Exp Ret'), numeric: true),
        const DataColumn(label: Text('Vol'), numeric: true),
        const DataColumn(label: Text('Sharpe'), numeric: true),
        const DataColumn(label: Text('Track Err'), numeric: true),
        for (final a in res.assets)
          DataColumn(label: Text(a.ticker), numeric: true),
        const DataColumn(label: Text('Action')),
      ],
      rows: rows.map((r) {
        return DataRow(
          cells: [
            DataCell(
              Text(
                r.basis.label,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(Text('${(r.expectedReturn * 100).toStringAsFixed(2)}%')),
            DataCell(Text('${(r.volatility * 100).toStringAsFixed(2)}%')),
            DataCell(
              Text(
                r.sharpeRatio.toStringAsFixed(2),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ),
            DataCell(Text('${(r.trackingError * 100).toStringAsFixed(2)}%')),
            for (int i = 0; i < res.assets.length; i++)
              DataCell(Text('${(r.weights[i] * 100).toStringAsFixed(1)}%')),
            DataCell(
              TextButton(
                onPressed: () {
                  _rebuild(() {
                    _viewsVersion++;
                    _autoBasis = r.basis;
                    _views
                      ..clear()
                      ..addAll(r.views);
                  });
                },
                child: const Text('Use Views'),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildPosteriorTable(BlackLittermanResult res) {
    return AnalyticsTableCard(
      title: 'Implied Prior (Π) vs. Posterior (μ_BL) & Weight Shifts',
      infoText: 'Compares market-implied equilibrium returns against Black-Litterman posterior returns, and shows how each weight shifts from Prior to Optimal.',
      trailing: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          FilledButton.tonalIcon(
            onPressed: () {
              final nextWeights = {
                for (final a in res.assets) a.ticker: a.blWeight * 100.0,
              };
              _ws.setActiveTickers([
                for (final a in res.assets) a.ticker,
              ], weightsPct: nextWeights);
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  const SnackBar(
                    duration: Duration(seconds: 2),
                    content: Text(
                      'Applied Black-Litterman weights to Workspace.',
                    ),
                  ),
                );
            },
            icon: const Icon(Icons.sync, size: 16),
            label: const Text('Apply to Workspace'),
          ),
          FilledButton.icon(
            onPressed: () {
              final nextWeights = {
                for (final a in res.assets) a.ticker: a.blWeight * 100.0,
              };
              _ws.setActiveTickers([
                for (final a in res.assets) a.ticker,
              ], weightsPct: nextWeights);
              _ws.requestOpenTool('portfolio-backtest');
            },
            icon: const Icon(Icons.play_arrow, size: 16),
            label: const Text('Backtest Optimal'),
          ),
        ],
      ),
      columns: const [
        DataColumn(label: Text('Asset')),
        DataColumn(label: Text('Prior Wgt'), numeric: true),
        DataColumn(label: Text('BL Optimal'), numeric: true),
        DataColumn(label: Text('Wgt Shift'), numeric: true),
        DataColumn(label: Text('Implied Π'), numeric: true),
        DataColumn(label: Text('Posterior μ'), numeric: true),
      ],
      rows: res.assets.map((a) {
        final wShift = a.weightDelta * 100.0;
        return DataRow(
          cells: [
            DataCell(
              Text(
                a.ticker,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataCell(Text('${(a.priorWeight * 100).toStringAsFixed(1)}%')),
            DataCell(
              Text(
                '${(a.blWeight * 100).toStringAsFixed(1)}%',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ),
            DataCell(
              Text(
                '${wShift >= 0 ? '+' : ''}${wShift.toStringAsFixed(1)}%',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: wShift > 0.05
                      ? AppColors.positive
                      : (wShift < -0.05
                            ? AppColors.negative
                            : AppColors.textSecondary),
                ),
              ),
            ),
            DataCell(Text('${(a.impliedReturn * 100).toStringAsFixed(2)}%')),
            DataCell(
              Text(
                '${(a.posteriorReturn * 100).toStringAsFixed(2)}%',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: a.returnDelta >= 0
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

  Widget _buildInlineViewsCard(List<FactorFund> activeFunds) {
    final tickers = [for (final f in activeFunds) f.ticker];
    const confOptions = [10.0, 20.0, 25.0, 40.0, 50.0, 65.0, 75.0, 90.0];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'Investor Views & Opinion-Based Adjustments',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const InfoBubbleIcon(
                      title: 'Investor Views & Confidence',
                      message: 'Edit views inline: pick an asset, choose "will return" (absolute) or "will outperform" (relative spread), set the expected % and Confidence %. Higher confidence pulls posterior weights closer to your view.',
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: activeFunds.length < 2
                              ? null
                              : () {
                                  final auto = generateAutoBlViews(
                                    activeFunds,
                                    impliedReturns: [
                                      for (final a
                                          in _cachedRes?.assets ?? const [])
                                        a.impliedReturn,
                                    ],
                                    empiricalWeight: _autoEmpiricalPct / 100.0,
                                    basis: _autoBasis,
                                    maxMonths: _ws.dateWindow.months,
                                  );
                                  if (auto.isNotEmpty) {
                                    _rebuild(() {
                                      _viewsVersion++;
                                      _views
                                        ..clear()
                                        ..addAll(auto);
                                    });
                                  }
                                },
                          icon: const Icon(Icons.auto_awesome, size: 16),
                          label: const Text('Auto-Generate Views'),
                        ),
                        const SizedBox(width: 4),
                        const InfoBubbleIcon(
                          title: 'How Auto-Generate Views Works',
                          message:
                              '1. Ranks your active assets by historical Sharpe ratio.\n\n'
                              '2. Blends the top asset\'s historical return 50/50 with its Implied Equilibrium Return (Π) so forecasts stay realistic (James-Stein shrinkage), creating an Absolute view at 60% confidence.\n\n'
                              '3. Adds a Relative spread view comparing the highest- vs. lowest-Sharpe asset (halved spread, 45% confidence).',
                        ),
                      ],
                    ),
                    FilledButton.tonalIcon(
                      onPressed: activeFunds.isEmpty
                          ? null
                          : _showAddFactorViewDialog,
                      icon: const Icon(Icons.auto_graph, size: 16),
                      label: const Text('Factor View'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: activeFunds.isEmpty
                          ? null
                          : () {
                              _rebuild(() {
                                _views.add(
                                  BlInvestorView(
                                    type: BlViewType.absolute,
                                    assetA: tickers.first,
                                    expectedReturnPct: 12.0,
                                    confidencePct: 65.0,
                                  ),
                                );
                              });
                            },
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Add View'),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 170,
                  child: DropdownButtonFormField<BlAutoViewBasis>(
                    isExpanded: true,
                    initialValue: _autoBasis,
                    dropdownColor: AppColors.surfaceElevated,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Auto-View Basis',
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                    ),
                    items: BlAutoViewBasis.values
                        .map(
                          (b) =>
                              DropdownMenuItem(value: b, child: Text(b.label)),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) _rebuild(() => _autoBasis = v);
                    },
                  ),
                ),
                SizedBox(
                  width: 260,
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          'Empirical Blend: ${_autoEmpiricalPct.toInt()}%',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Slider(
                          value: _autoEmpiricalPct,
                          min: 0,
                          max: 100,
                          divisions: 20,
                          onChanged: (v) =>
                              _rebuild(() => _autoEmpiricalPct = v),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_views.isEmpty)
              Text(
                'No active views — using pure equilibrium prior.',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              )
            else
              for (int i = 0; i < _views.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 110,
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: tickers.contains(_views[i].assetA)
                              ? _views[i].assetA
                              : tickers.first,
                          dropdownColor: AppColors.surfaceElevated,
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                          items: tickers
                              .map(
                                (t) =>
                                    DropdownMenuItem(value: t, child: Text(t)),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            _rebuild(() {
                              final cur = _views[i];
                              _views[i] = BlInvestorView(
                                type: cur.type,
                                assetA: v,
                                assetB: cur.assetB,
                                expectedReturnPct: cur.expectedReturnPct,
                                confidencePct: cur.confidencePct,
                              );
                            });
                          },
                        ),
                      ),
                      SizedBox(
                        width: 165,
                        child: DropdownButtonFormField<BlViewType>(
                          isExpanded: true,
                          initialValue: _views[i].type,
                          dropdownColor: AppColors.surfaceElevated,
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: BlViewType.absolute,
                              child: Text('will return'),
                            ),
                            DropdownMenuItem(
                              value: BlViewType.relative,
                              child: Text('will outperform'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            _rebuild(() {
                              final cur = _views[i];
                              _views[i] = BlInvestorView(
                                type: v,
                                assetA: cur.assetA,
                                assetB: v == BlViewType.relative
                                    ? (cur.assetB ??
                                          (tickers.length > 1
                                              ? tickers[1]
                                              : tickers.first))
                                    : null,
                                expectedReturnPct: v == BlViewType.relative
                                    ? 4.0
                                    : 12.0,
                                confidencePct: cur.confidencePct,
                              );
                            });
                          },
                        ),
                      ),
                      if (_views[i].type == BlViewType.relative)
                        SizedBox(
                          width: 110,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: tickers.contains(_views[i].assetB)
                                ? _views[i].assetB!
                                : (tickers.length > 1
                                      ? tickers[1]
                                      : tickers.first),
                            dropdownColor: AppColors.surfaceElevated,
                            decoration: const InputDecoration(
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 8,
                              ),
                            ),
                            items: tickers
                                .map(
                                  (t) => DropdownMenuItem(
                                    value: t,
                                    child: Text(t),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              _rebuild(() {
                                final cur = _views[i];
                                _views[i] = BlInvestorView(
                                  type: cur.type,
                                  assetA: cur.assetA,
                                  assetB: v,
                                  expectedReturnPct: cur.expectedReturnPct,
                                  confidencePct: cur.confidencePct,
                                );
                              });
                            },
                          ),
                        ),
                      SizedBox(
                        width: 105,
                        child: TextFormField(
                          key: ValueKey(
                            'bl_ret_${i}_${_views[i].type.name}_$_viewsVersion',
                          ),
                          initialValue: _views[i].expectedReturnPct
                              .toStringAsFixed(1),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          decoration: const InputDecoration(
                            isDense: true,
                            suffixText: '%',
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                          onChanged: (raw) {
                            final val = double.tryParse(raw.trim());
                            if (val != null) {
                              _rebuild(() {
                                final cur = _views[i];
                                _views[i] = BlInvestorView(
                                  type: cur.type,
                                  assetA: cur.assetA,
                                  assetB: cur.assetB,
                                  expectedReturnPct: val.clamp(-30.0, 60.0),
                                  confidencePct: cur.confidencePct,
                                );
                              });
                            }
                          },
                        ),
                      ),
                      SizedBox(
                        width: 115,
                        child: DropdownButtonFormField<double>(
                          isExpanded: true,
                          initialValue:
                              confOptions.contains(_views[i].confidencePct)
                              ? _views[i].confidencePct
                              : confOptions.reduce(
                                  (a, b) =>
                                      (a - _views[i].confidencePct).abs() <
                                          (b - _views[i].confidencePct).abs()
                                      ? a
                                      : b,
                                ),
                          dropdownColor: AppColors.surfaceElevated,
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Confidence',
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                          items: confOptions
                              .map(
                                (c) => DropdownMenuItem(
                                  value: c,
                                  child: Text('${c.toInt()}%'),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            _rebuild(() {
                              final cur = _views[i];
                              _views[i] = BlInvestorView(
                                type: cur.type,
                                assetA: cur.assetA,
                                assetB: cur.assetB,
                                expectedReturnPct: cur.expectedReturnPct,
                                confidencePct: v,
                              );
                            });
                          },
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove view',
                        icon: Icon(
                          Icons.close,
                          size: 18,
                          color: AppColors.textSecondary,
                        ),
                        onPressed: () => _rebuild(() => _views.removeAt(i)),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildConfidenceSweepCard(
    BlackLittermanResult res,
    List<BlSweepPoint> sweep,
  ) {
    final labels = [for (final s in sweep) s.label];
    return ChartCard(
      title: 'Weight Sensitivity Curve — View Confidence Sweep (10% → 95%)',
      infoText: 'Sweeps view confidence from 10% to 95% while holding views fixed. Smooth curves indicate robust allocations; steep jumps reveal fragile corner solutions.',
      child: MultiSeriesLineChart(
        unitSuffix: '%',
        sortDates: false,
        series: [
          for (int i = 0; i < res.assets.length; i++)
            OverlayLineSeries(
              label: res.assets[i].ticker,
              color: paletteColor(i),
              dates: labels,
              values: [for (final pt in sweep) pt.weights[i] * 100.0],
            ),
        ],
      ),
    );
  }

  Widget _buildReturnSweepCard(
    BlackLittermanResult res,
    List<BlSweepPoint> sweep,
  ) {
    final labels = [for (final s in sweep) s.label];
    return ChartCard(
      title: 'Weight Sensitivity Curve — Return Assumption Sweep (-10% → +15%)',
      infoText: 'Sweeps your expected return assumptions from -10% below to +15% above your current views. Shows exactly how bullish or bearish your return assumption must be to tilt each weight.',
      child: MultiSeriesLineChart(
        unitSuffix: '%',
        sortDates: false,
        series: [
          for (int i = 0; i < res.assets.length; i++)
            OverlayLineSeries(
              label: res.assets[i].ticker,
              color: paletteColor(i),
              dates: labels,
              values: [for (final pt in sweep) pt.weights[i] * 100.0],
            ),
        ],
      ),
    );
  }

  Widget _buildScenarioMatrixCard(
    BlackLittermanResult res,
    List<BlScenarioRow> scenarios,
  ) {
    return AnalyticsTableCard(
      title: 'Bear / Base / Bull Scenario Matrix',
      infoText: 'Compares Black-Litterman optimal portfolios across Bear (-6% view shock), Base, and Bull (+6% view shock) regimes to stress-test your conviction.',
      columns: [
        const DataColumn(label: Text('Scenario')),
        const DataColumn(label: Text('Exp Ret'), numeric: true),
        const DataColumn(label: Text('Vol'), numeric: true),
        const DataColumn(label: Text('Sharpe'), numeric: true),
        const DataColumn(label: Text('Track Err'), numeric: true),
        for (final a in res.assets)
          DataColumn(label: Text(a.ticker), numeric: true),
      ],
      rows: scenarios.map((sc) {
        return DataRow(
          cells: [
            DataCell(
              Text(
                sc.scenario,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(Text('${(sc.expectedReturn * 100).toStringAsFixed(2)}%')),
            DataCell(Text('${(sc.volatility * 100).toStringAsFixed(2)}%')),
            DataCell(
              Text(
                sc.sharpeRatio.toStringAsFixed(2),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ),
            DataCell(Text('${(sc.trackingError * 100).toStringAsFixed(2)}%')),
            for (int i = 0; i < res.assets.length; i++)
              DataCell(Text('${(sc.weights[i] * 100).toStringAsFixed(1)}%')),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildRollingDriftCard(BlackLittermanResult res) {
    return ChartCard(
      title:
          'Rolling ${_rollingLookback}M Black-Litterman Allocation Drift (%)',
      infoText: 'Tracks how optimal Black-Litterman weights evolve as the trailing covariance matrix shifts through different market regimes.',
      trailing: Wrap(
        spacing: 6,
        children: [
          for (final m in [24, 36, 60])
            ChoiceChip(
              label: Text('${m}M'),
              selected: _rollingLookback == m,
              onSelected: (_) => _rebuild(() => _rollingLookback = m),
            ),
        ],
      ),
      child: res.rollingWeights.length < 2
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'Need at least ${_rollingLookback + 3} overlapping months to plot rolling allocation drift.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            )
          : MultiSeriesLineChart(
              unitSuffix: '%',
              series: [
                for (int i = 0; i < res.assets.length; i++)
                  OverlayLineSeries(
                    label: res.assets[i].ticker,
                    color: paletteColor(i),
                    dates: [for (final p in res.rollingWeights) p.date],
                    values: [
                      for (final p in res.rollingWeights) p.weights[i] * 100.0,
                    ],
                  ),
              ],
            ),
    );
  }
}

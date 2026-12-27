part of 'portfolio_optimizer_screen.dart';

extension _PortfolioOptimizerSidebarPart on _PortfolioOptimizerScreenState {
  Widget _buildViewTabs() {
    const tabs = [
      (0, 'Overview', Icons.dashboard_outlined),
      (1, 'Performance', Icons.show_chart_rounded),
      (2, 'Frontier & Risk', Icons.scatter_plot_outlined),
      (3, 'All', Icons.view_agenda_outlined),
    ];
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (idx, label, icon) in tabs) ...[
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => _rebuild(() => _activeTab = idx),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: _activeTab == idx
                      ? AppColors.accent.withValues(alpha: 0.16)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: _activeTab == idx
                        ? AppColors.accent.withValues(alpha: 0.45)
                        : Colors.transparent,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: 14,
                      color: _activeTab == idx
                          ? AppColors.accent
                          : AppColors.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: _activeTab == idx
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: _activeTab == idx
                            ? AppColors.accent
                            : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSidebar(
    List<FactorFund> allFunds,
    List<FactorFund> benchPool,
    FactorFund benchFund,
    List<FactorFund> activeFunds,
  ) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    final showTargetSlider =
        _goal == OptimizationGoal.targetReturn ||
        _goal == OptimizationGoal.targetRisk ||
        _goal == OptimizationGoal.minCvarTargetRet ||
        _goal == OptimizationGoal.maxRetTargetCvar ||
        _goal == OptimizationGoal.maxExcessTargetTe ||
        _goal == OptimizationGoal.minMaxDrawdown ||
        _goal == OptimizationGoal.maxOmega ||
        _goal == OptimizationGoal.maxSortino;
    final targetLabel = switch (_goal) {
      OptimizationGoal.targetRisk => 'Max Annual Volatility',
      OptimizationGoal.maxRetTargetCvar => 'Max Tail Risk (|CVaR 95%|)',
      OptimizationGoal.maxExcessTargetTe => 'Max Tracking Error',
      _ => 'Min Target Annual Return',
    };
    final showUtilitySlider = _goal == OptimizationGoal.maxUtility;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    'Optimization Mandate',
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
                  title: 'Optimization Mandate',
                  message: 'Choose the mathematical objective: Max Sharpe (tangency), Min Volatility (GMV), Equal Risk Contribution (Risk Parity), Hierarchical Risk Parity (HRP), Min CVaR (95% tail-risk), Max Utility, or Target Return/Risk.',
                  size: 13,
                ),
              ],
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<OptimizationGoal>(
              isExpanded: true,
              initialValue: _goal,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: OptimizationGoal.values
                  .map((g) => DropdownMenuItem(value: g, child: Text(g.label)))
                  .toList(),
              onChanged: (v) {
                if (v != null) _rebuild(() => _goal = v);
              },
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Flexible(
                  child: Text(
                    'Covariance Estimator',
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
                  title: 'Ledoit-Wolf Shrinkage',
                  message: 'Sample covariance matrices can amplify estimation noise into extreme corner weights. Ledoit-Wolf shrinks sample covariances toward a constant-correlation target, lowering condition number κ(Σ) and stabilizing out-of-sample weights.',
                  size: 13,
                ),
              ],
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<CovarianceEstimator>(
              isExpanded: true,
              initialValue: _covEstimator,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: CovarianceEstimator.values
                  .map((c) => DropdownMenuItem(value: c, child: Text(c.label)))
                  .toList(),
              onChanged: (v) {
                if (v != null) _rebuild(() => _covEstimator = v);
              },
            ),
            const SizedBox(height: 10),
            Text(
              'Comparison Baseline',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<OptimizerBaseline>(
              isExpanded: true,
              initialValue: _baseline,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: OptimizerBaseline.values
                  .map((b) => DropdownMenuItem(value: b, child: Text(b.label)))
                  .toList(),
              onChanged: (v) {
                if (v != null) _rebuild(() => _baseline = v);
              },
            ),
            const SizedBox(height: 10),
            Text(
              'Benchmark',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: benchPool.any((f) => f.ticker == benchFund.ticker)
                  ? benchFund.ticker
                  : benchPool.first.ticker,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: benchPool
                  .map(
                    (f) => DropdownMenuItem(
                      value: f.ticker,
                      child: Text(
                        '${f.ticker} — ${f.name}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) _ws.setBenchmarkTicker(v);
              },
            ),
            const SizedBox(height: 10),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                'Robust Optimization (Resampled)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              value: _robustOptimization,
              onChanged: (v) => _rebuild(() => _robustOptimization = v),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                'Show Regime Performance',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              value: _showRegimePerformance,
              onChanged: (v) => _rebuild(() => _showRegimePerformance = v),
            ),
            const SizedBox(height: 8),
            ParameterSliderGroup(
              title: 'Constraints & Targets',
              infoText: 'Cap min/max allocation weights to avoid single-asset concentration.',
              items: [
                if (showTargetSlider)
                  ParameterSliderItem(
                    id: 'target',
                    label: targetLabel,
                    value: _targetPct,
                    min: 2.0,
                    max: 30.0,
                    divisions: 28,
                    formatValue: (v) => '${v.toStringAsFixed(1)}%',
                  ),
                if (showUtilitySlider)
                  ParameterSliderItem(
                    id: 'riskAversion',
                    label: 'Risk Aversion (λ)',
                    value: _riskAversion,
                    min: 1.0,
                    max: 10.0,
                    divisions: 18,
                    formatValue: (v) => v.toStringAsFixed(1),
                  ),
                ParameterSliderItem(
                  id: 'minW',
                  label: 'Global Min Weight %',
                  value: _globalMinPct,
                  min: 0.0,
                  max: 25.0,
                  divisions: 25,
                  formatValue: (v) => '${v.toStringAsFixed(0)}%',
                ),
                ParameterSliderItem(
                  id: 'maxW',
                  label: 'Global Max Weight %',
                  value: _globalMaxPct,
                  min: 15.0,
                  max: 100.0,
                  divisions: 17,
                  formatValue: (v) => '${v.toStringAsFixed(0)}%',
                ),
                ParameterSliderItem(
                  id: 'maxTo',
                  label: 'Max One-Way Turnover %',
                  value: _maxTurnoverPct,
                  min: 10.0,
                  max: 100.0,
                  divisions: 18,
                  formatValue: (v) =>
                      v >= 100.0 ? 'Uncapped' : '${v.toStringAsFixed(0)}%',
                ),
                ParameterSliderItem(
                  id: 'costBps',
                  label: 'Rebalance Cost (bps)',
                  value: _costBps,
                  min: 0.0,
                  max: 50.0,
                  divisions: 10,
                  formatValue: (v) => '${v.toStringAsFixed(0)} bps',
                ),
              ],
              onChanged: (id, val) => _rebuild(() {
                if (id == 'target') _targetPct = val;
                if (id == 'riskAversion') _riskAversion = val;
                if (id == 'minW') {
                  _globalMinPct = val;
                  _perAssetBounds.clear();
                }
                if (id == 'maxW') {
                  _globalMaxPct = val;
                  _perAssetBounds.clear();
                }
                if (id == 'maxTo') _maxTurnoverPct = val;
                if (id == 'costBps') _costBps = val;
              }),
            ),
            if (activeFunds.isNotEmpty) ...[
              const SizedBox(height: 8),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  'Per-Asset Weight Bounds',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                children: activeFunds.map((f) {
                  final b = _boundsFor(f.ticker);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              f.ticker,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${b.min.toStringAsFixed(0)}% – ${b.max.toStringAsFixed(0)}%',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        RangeSlider(
                          values: RangeValues(
                            b.min.clamp(0.0, 100.0),
                            b.max.clamp(0.0, 100.0),
                          ),
                          min: 0.0,
                          max: 100.0,
                          divisions: 20,
                          onChanged: (rv) {
                            _rebuild(() {
                              _perAssetBounds[f.ticker] = (
                                min: rv.start,
                                max: rv.end,
                              );
                            });
                          },
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  'Asset Group / Sleeve Caps',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                children: [
                  for (final f in activeFunds)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 54,
                            child: Text(
                              f.ticker,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Expanded(
                            child: DropdownButtonFormField<AssetGroup>(
                              isExpanded: true,
                              initialValue:
                                  _assetGroups[f.ticker] ?? AssetGroup.other,
                              dropdownColor: AppColors.surfaceElevated,
                              decoration: const InputDecoration(
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 6,
                                ),
                              ),
                              items: AssetGroup.values
                                  .map(
                                    (g) => DropdownMenuItem(
                                      value: g,
                                      child: Text(
                                        g.label,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (g) {
                                if (g != null) {
                                  _rebuild(() => _assetGroups[f.ticker] = g);
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 6),
                  for (final grp in [
                    AssetGroup.equities,
                    AssetGroup.fixedIncome,
                    AssetGroup.hedges,
                  ])
                    (() {
                      final gb = _groupBoundsPct[grp] ?? (min: 0.0, max: 100.0);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${grp.label} Cap',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${gb.min.toStringAsFixed(0)}% – ${gb.max.toStringAsFixed(0)}%',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                          RangeSlider(
                            values: RangeValues(gb.min, gb.max),
                            min: 0.0,
                            max: 100.0,
                            divisions: 20,
                            onChanged: (rv) {
                              _rebuild(() {
                                _groupBoundsPct[grp] = (
                                  min: rv.start,
                                  max: rv.end,
                                );
                              });
                            },
                          ),
                        ],
                      );
                    })(),
                ],
              ),
            ],
            const SizedBox(height: 12),
            TickerUniverseBar(
              label: 'Asset Universe (min 2 assets)',
              items: allFunds
                  .map(
                    (f) => UniverseTickerItem(
                      ticker: f.ticker,
                      name: f.name,
                      isActive: _ws.activeTickers.contains(f.ticker),
                      isFocused: f.ticker == _ws.focusTicker,
                    ),
                  )
                  .toList(),
              onSelectTicker: _ws.setFocusTicker,
              onRemoveTicker: _ws.activeTickers.length > 2
                  ? _ws.removeActiveTicker
                  : null,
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

}

part of 'portfolio_backtest_screen.dart';

extension _PortfolioBacktestSidebarPart on _PortfolioBacktestScreenState {
  Widget _buildSidebar(
    List<FactorFund> allFunds,
    FactorFund benchFund,
    List<FactorFund> activeHoldings,
    Map<String, double> weightsMap,
    List<String> availableYears,
    String effectiveStartYear,
    String effectiveEndYear,
  ) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Portfolio Model Configuration',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _SidebarTabButton(
                    label: 'Settings',
                    selected: _sidebarTab == 0,
                    onTap: () => _rebuild(() => _sidebarTab = 0),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _SidebarTabButton(
                    label: 'Portfolio Assets',
                    selected: _sidebarTab == 1,
                    onTap: () => _rebuild(() => _sidebarTab = 1),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_sidebarTab == 0)
              _buildSettingsTab(
                activeHoldings,
                availableYears,
                effectiveStartYear,
                effectiveEndYear,
              )
            else ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Benchmark',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    onPressed: () async {
                      final pickedId = await showSyntheticBenchmarkDialog(
                        context: context,
                        availableTickers: [
                          for (final f in allFunds)
                            if (!f.ticker.startsWith('SYNTH_') &&
                                f.ticker != 'MKT')
                              f.ticker,
                        ],
                      );
                      if (pickedId != null && mounted) {
                        _ws.setBenchmarkTicker(pickedId);
                      }
                    },
                    icon: const Icon(Icons.tune, size: 13),
                    label: const Text(
                      'Synthetic...',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: allFunds.any((f) => f.ticker == benchFund.ticker)
                    ? benchFund.ticker
                    : allFunds.first.ticker,
                dropdownColor: AppColors.surfaceElevated,
                items: allFunds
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
                onChanged: (val) {
                  if (val != null) _ws.setBenchmarkTicker(val);
                },
              ),
              const SizedBox(height: 14),
              WeightAllocationEditor(
                items: [
                  for (final h in activeHoldings)
                    WeightAllocationItem(
                      ticker: h.ticker,
                      name: h.name,
                      weightPct: weightsMap[h.ticker] ?? 0.0,
                    ),
                ],
                onWeightChanged: (ticker, val) {
                  final next = Map<String, double>.from(weightsMap)
                    ..[ticker] = val;
                  _ws.setActiveTickers(_ws.activeTickers, weightsPct: next);
                },
                onNormalize: () {
                  final total = weightsMap.values.fold<double>(
                    0.0,
                    (a, b) => a + b,
                  );
                  if (total <= 0) return;
                  final next = {
                    for (final e in weightsMap.entries)
                      e.key: (e.value / total) * 100.0,
                  };
                  _ws.setActiveTickers(_ws.activeTickers, weightsPct: next);
                },
              ),
              const SizedBox(height: 12),
              TickerUniverseBar(
                label: 'Holdings Universe',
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
                onRemoveTicker: _ws.activeTickers.length > 1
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
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsTab(
    List<FactorFund> activeHoldings,
    List<String> availableYears,
    String effectiveStartYear,
    String effectiveEndYear,
  ) {
    const monthNames = [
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _settingDropdown<TimePeriodMode>(
          label: 'Time Period',
          infoText: 'Choose Year-to-Year for full calendar years or Month-to-Month to slice exact start/end months.',
          value: _timePeriod,
          items: TimePeriodMode.values
              .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) _rebuild(() => _timePeriod = v);
          },
        ),
        if (availableYears.isNotEmpty) ...[
          _settingDropdown<String>(
            label: 'Start Year',
            value: effectiveStartYear,
            items: availableYears
                .map((y) => DropdownMenuItem(value: y, child: Text(y)))
                .toList(),
            onChanged: (v) {
              if (v != null) _rebuild(() => _startYear = v);
            },
          ),
          if (_timePeriod == TimePeriodMode.monthToMonth)
            _settingDropdown<int>(
              label: 'Start Month',
              value: _startMonth,
              items: [
                for (int m = 1; m <= 12; m++)
                  DropdownMenuItem(value: m, child: Text(monthNames[m - 1])),
              ],
              onChanged: (v) {
                if (v != null) _rebuild(() => _startMonth = v);
              },
            ),
          _settingDropdown<String>(
            label: 'End Year',
            value: effectiveEndYear,
            items: availableYears.reversed
                .map((y) => DropdownMenuItem(value: y, child: Text(y)))
                .toList(),
            onChanged: (v) {
              if (v != null) _rebuild(() => _endYear = v);
            },
          ),
          if (_timePeriod == TimePeriodMode.monthToMonth)
            _settingDropdown<int>(
              label: 'End Month',
              value: _endMonth,
              items: [
                for (int m = 1; m <= 12; m++)
                  DropdownMenuItem(value: m, child: Text(monthNames[m - 1])),
              ],
              onChanged: (v) {
                if (v != null) _rebuild(() => _endMonth = v);
              },
            ),
        ],
        _yesNoDropdown(
          label: 'Include YTD',
          infoText: 'When No, excludes an incomplete current year so all performance metrics reflect full calendar years only.',
          value: _includeYtd,
          onChanged: (v) => _rebuild(() => _includeYtd = v),
        ),
        Row(
          children: [
            Flexible(
              child: Text(
                'Initial Amount (\$)',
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
              title: 'Initial Amount',
              message: 'Starting capital invested on day one. Scales dollar balances and cashflow impact.',
              size: 13,
            ),
          ],
        ),
        const SizedBox(height: 4),
        TextField(
          controller: _initialAmtCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            isDense: true,
            prefixText: '\$ ',
            suffixText: '.00',
            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          ),
          onChanged: (raw) {
            final parsed = double.tryParse(raw.replaceAll(',', '').trim());
            if (parsed != null && parsed > 0) {
              _rebuild(() => _initialBalance = parsed);
            }
          },
        ),
        const SizedBox(height: 10),
        _settingDropdown<CashflowMode>(
          label: 'Cashflows',
          infoText: 'Add fixed monthly contributions or model fixed-dollar / fixed-percentage withdrawals. Impacts final balance and sequence risk.',
          value: _cashflowMode,
          items: CashflowMode.values
              .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) _rebuild(() => _cashflowMode = v);
          },
        ),
        if (_cashflowMode == CashflowMode.contributeFixed ||
            _cashflowMode == CashflowMode.withdrawFixed)
          ParameterSliderGroup(
            title: _cashflowMode == CashflowMode.contributeFixed
                ? 'Monthly Contribution'
                : 'Monthly Withdrawal',
            items: [
              ParameterSliderItem(
                id: 'cfAmt',
                label: 'Amount',
                value: _cashflowAmount,
                min: 0,
                max: 5000,
                divisions: 100,
                formatValue: (v) => '\$${v.toStringAsFixed(0)}/mo',
              ),
            ],
            onChanged: (_, val) => _rebuild(() => _cashflowAmount = val),
          ),
        if (_cashflowMode == CashflowMode.withdrawPercent)
          ParameterSliderGroup(
            title: 'Annual Withdrawal Rate',
            items: [
              ParameterSliderItem(
                id: 'cfPct',
                label: 'Annual %',
                value: _cashflowPercent,
                min: 0.5,
                max: 12.0,
                divisions: 23,
                formatValue: (v) => '${v.toStringAsFixed(1)}%/yr',
              ),
            ],
            onChanged: (_, val) => _rebuild(() => _cashflowPercent = val),
          ),
        _settingDropdown<RebalanceFrequency>(
          label: 'Rebalancing',
          infoText: 'Controls how often drifted weights reset to target. Monthly/Bands (±5%) tighten risk control; Buy & Hold lets winners run.',
          value: _rebalance,
          items: RebalanceFrequency.values
              .map((r) => DropdownMenuItem(value: r, child: Text(r.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) _rebuild(() => _rebalance = v);
          },
        ),
        _settingDropdown<LeverageType>(
          label: 'Leverage Type',
          infoText: 'Apply Fixed Leverage Ratio (e.g. 1.5x) or Fixed Debt Amount minus monthly borrowing cost. Amplifies both returns and drawdowns.',
          value: _leverageType,
          items: LeverageType.values
              .map((l) => DropdownMenuItem(value: l, child: Text(l.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) _rebuild(() => _leverageType = v);
          },
        ),
        if (_leverageType == LeverageType.fixedRatio)
          ParameterSliderGroup(
            title: 'Leverage Parameters',
            items: [
              ParameterSliderItem(
                id: 'levRatio',
                label: 'Leverage Ratio',
                value: _leverageRatio,
                min: 1.0,
                max: 3.0,
                divisions: 20,
                formatValue: (v) => '${v.toStringAsFixed(2)}x',
              ),
              ParameterSliderItem(
                id: 'borrowRate',
                label: 'Borrow Cost (Annual)',
                value: _borrowRatePct,
                min: 0.0,
                max: 12.0,
                divisions: 24,
                formatValue: (v) => '${v.toStringAsFixed(1)}%',
              ),
            ],
            onChanged: (id, val) => _rebuild(() {
              if (id == 'levRatio') _leverageRatio = val;
              if (id == 'borrowRate') _borrowRatePct = val;
            }),
          ),
        if (_leverageType == LeverageType.fixedDebt)
          ParameterSliderGroup(
            title: 'Debt Parameters',
            items: [
              ParameterSliderItem(
                id: 'debtAmt',
                label: 'Fixed Debt (\$)',
                value: _fixedDebtAmount,
                min: 1000,
                max: 100000,
                divisions: 99,
                formatValue: (v) => '\$${(v / 1000).toStringAsFixed(0)}k',
              ),
              ParameterSliderItem(
                id: 'borrowRate',
                label: 'Borrow Cost (Annual)',
                value: _borrowRatePct,
                min: 0.0,
                max: 12.0,
                divisions: 24,
                formatValue: (v) => '${v.toStringAsFixed(1)}%',
              ),
            ],
            onChanged: (id, val) => _rebuild(() {
              if (id == 'debtAmt') _fixedDebtAmount = val;
              if (id == 'borrowRate') _borrowRatePct = val;
            }),
          ),
        _yesNoDropdown(
          label: 'Reinvest Dividends',
          infoText: 'Yes compounds total returns; No pays out estimated yield as cash instead of reinvesting into portfolio value.',
          value: _reinvestDividends,
          onChanged: (v) => _rebuild(() => _reinvestDividends = v),
        ),
        if (!_reinvestDividends || _displayIncome)
          ParameterSliderGroup(
            title: 'Estimated Annual Yield',
            items: [
              ParameterSliderItem(
                id: 'yield',
                label: 'Yield (Annual %)',
                value: _estimatedYieldPct,
                min: 0.5,
                max: 8.0,
                divisions: 15,
                formatValue: (v) => '${v.toStringAsFixed(1)}%',
              ),
            ],
            onChanged: (_, val) => _rebuild(() => _estimatedYieldPct = val),
          ),
        _yesNoDropdown(
          label: 'Display Income',
          infoText: 'Shows an annual estimated dividend/income table alongside ending portfolio value.',
          value: _displayIncome,
          onChanged: (v) => _rebuild(() => _displayIncome = v),
        ),
        _yesNoDropdown(
          label: 'Style Analysis',
          infoText: 'Runs Fama-French 3-Factor attribution on your backtested portfolio to reveal Market, Size, and Value tilts.',
          value: _styleAnalysis,
          onChanged: (v) => _rebuild(() => _styleAnalysis = v),
        ),
        _yesNoDropdown(
          label: 'Factor Regression',
          infoText: 'Displays the full 5-Factor OLS regression table (betas, t-stats, p-values, and annualized alpha) for your portfolio.',
          value: _factorRegression,
          onChanged: (v) => _rebuild(() => _factorRegression = v),
        ),
        _settingDropdown<RegimeMode>(
          label: 'Show Regime Performance',
          infoText: 'Splits history into High/Low Volatility or Bull/Bear markets to show where your portfolio earns its excess return.',
          value: _regimeMode,
          items: RegimeMode.values
              .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) _rebuild(() => _regimeMode = v);
          },
        ),
        ParameterSliderGroup(
          title: 'Implementation Friction',
          items: [
            ParameterSliderItem(
              id: 'expRatio',
              label: 'Expense Ratio (Annual %)',
              value: _expenseRatioPct,
              min: 0.0,
              max: 2.0,
              divisions: 40,
              formatValue: (v) => '${v.toStringAsFixed(2)}%',
            ),
            ParameterSliderItem(
              id: 'txBps',
              label: 'Rebalance Cost (bps)',
              value: _rebalanceCostBps,
              min: 0.0,
              max: 50.0,
              divisions: 50,
              formatValue: (v) => '${v.toStringAsFixed(0)} bps',
            ),
          ],
          onChanged: (id, val) => _rebuild(() {
            if (id == 'expRatio') _expenseRatioPct = val;
            if (id == 'txBps') _rebalanceCostBps = val;
          }),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            'Rebalance Cost is the flat round-trip fallback; per-ticker overrides set one-way half-spread bps per leg.',
            style: TextStyle(
              fontSize: 10.5,
              color: AppColors.textMuted,
            ),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text(
            'Use Per-Ticker Half-Spreads',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          value: _usePerTickerSpreads,
          onChanged: (v) => _rebuild(() => _usePerTickerSpreads = v),
        ),
        if (_usePerTickerSpreads)
          _buildPerTickerSpreadOverrides(activeHoldings),
      ],
    );
  }

  Map<String, double>? _effectivePerTickerHalfSpreadBps(
    List<FactorFund> activeHoldings,
  ) {
    if (!_usePerTickerSpreads || activeHoldings.isEmpty) return null;
    final out = <String, double>{};
    for (final h in activeHoldings) {
      final tier = _tickerTiers[h.ticker] ??
          HypothesisContextService.defaultTierFor(h.ticker);
      out[h.ticker] = tier == LiquidityTier.custom
          ? (_customHalfSpreadBps[h.ticker] ?? 0.5 * _rebalanceCostBps)
          : tier.defaultHalfSpreadBps;
    }
    return out;
  }

  Widget _buildPerTickerSpreadOverrides(List<FactorFund> activeHoldings) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        children: [
          for (final h in activeHoldings)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 48,
                    child: Text(
                      h.ticker,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: DropdownButton<LiquidityTier>(
                      isExpanded: true,
                      isDense: true,
                      value: _tickerTiers[h.ticker] ??
                          HypothesisContextService.defaultTierFor(h.ticker),
                      items: [
                        for (final t in LiquidityTier.values)
                          DropdownMenuItem(
                            value: t,
                            child: Text(
                              t == LiquidityTier.custom
                                  ? 'Custom bps'
                                  : '${t.label} (${t.defaultHalfSpreadBps.toStringAsFixed(0)} bps)',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                      ],
                      onChanged: (tier) {
                        if (tier == null) return;
                        _rebuild(() {
                          _tickerTiers[h.ticker] = tier;
                          if (tier == LiquidityTier.custom) {
                            _customHalfSpreadBps.putIfAbsent(
                              h.ticker,
                              () => 0.5 * _rebalanceCostBps,
                            );
                            _spreadImportGen++;
                          }
                        });
                      },
                    ),
                  ),
                  if ((_tickerTiers[h.ticker] ??
                          HypothesisContextService.defaultTierFor(h.ticker)) ==
                      LiquidityTier.custom) ...[
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 62,
                      child: TextFormField(
                        key: ValueKey('spread_${h.ticker}_$_spreadImportGen'),
                        initialValue: (_customHalfSpreadBps[h.ticker] ??
                                0.5 * _rebalanceCostBps)
                            .toStringAsFixed(1),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'bps',
                          isDense: true,
                        ),
                        style: const TextStyle(fontSize: 11),
                        onChanged: (raw) {
                          final val = double.tryParse(raw.trim());
                          if (val != null && val.isFinite && val >= 0) {
                            _rebuild(() {
                              _customHalfSpreadBps[h.ticker] =
                                  val.clamp(0.0, 200.0).toDouble();
                            });
                          }
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _settingDropdown<T>({
    required String label,
    String? infoText,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              if (infoText != null) ...[
                const SizedBox(width: 5),
                InfoBubbleIcon(title: label, message: infoText, size: 13),
              ],
            ],
          ),
          const SizedBox(height: 4),
          DropdownButtonFormField<T>(
            isExpanded: true,
            initialValue: value,
            dropdownColor: AppColors.surfaceElevated,
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            ),
            items: items,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _yesNoDropdown({
    required String label,
    String? infoText,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return _settingDropdown<bool>(
      label: label,
      infoText: infoText,
      value: value,
      items: const [
        DropdownMenuItem(value: true, child: Text('Yes')),
        DropdownMenuItem(value: false, child: Text('No')),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

}

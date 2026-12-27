part of 'monte_carlo_screen.dart';

extension _MonteCarloSidebarPart on _MonteCarloScreenState {
  Widget _buildSidebar(List<FactorFund> allFunds) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Monte Carlo Configuration',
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
                  child: _McTabBtn(
                    label: 'Settings',
                    selected: _sidebarTab == 0,
                    onTap: () => _rebuild(() => _sidebarTab = 0),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _McTabBtn(
                    label: 'Goals & ALM',
                    selected: _sidebarTab == 1,
                    onTap: () => _rebuild(() => _sidebarTab = 1),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _McTabBtn(
                    label: 'Holdings',
                    selected: _sidebarTab == 2,
                    onTap: () => _rebuild(() => _sidebarTab = 2),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_sidebarTab == 0)
              _buildSettingsTab()
            else if (_sidebarTab == 1)
              _buildGoalsTab()
            else
              _buildHoldingsTab(allFunds),
          ],
        ),
      ),
    );
  }

  Widget _buildHoldingsTab(List<FactorFund> allFunds) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    return TickerUniverseBar(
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
      onRemoveTicker:
          _ws.activeTickers.length > 1 ? _ws.removeActiveTicker : null,
      bulkController: _bulkController,
      onLoadBulk: _applyBulkTickers,
      onBulkInputChanged: _onBulkInputChanged,
      suggestions: _suggestions,
      indexBadge: indexed > 0
          ? '$indexed local tickers indexed — type any ticker to search & load'
          : null,
      bulkStatus: _bulkStatus,
    );
  }

  Widget _buildSettingsTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ParameterSliderGroup(
          title: 'Capital & Horizon',
          items: [
            ParameterSliderItem(
              id: 'init',
              label: 'Initial Balance',
              value: _initialBalance,
              min: 500,
              max: 2000000,
              divisions: 199,
              formatValue: formatCompactDollar,
            ),
            ParameterSliderItem(
              id: 'horizon',
              label: 'Horizon (Years)',
              value: _horizonYears.toDouble(),
              min: 5,
              max: 50,
              divisions: 45,
              formatValue: (v) => '${v.toInt()} yrs',
            ),
            ParameterSliderItem(
              id: 'sims',
              label: 'Simulations',
              value: _numSims.toDouble(),
              min: 1000,
              max: 20000,
              divisions: 19,
              formatValue: (v) => '${(v / 1000).toStringAsFixed(0)}k',
            ),
          ],
          onChanged: (id, val) => _rebuild(() {
            if (id == 'init') _initialBalance = val;
            if (id == 'horizon') _horizonYears = val.round();
            if (id == 'sims') _numSims = val.round();
          }),
        ),
        const SizedBox(height: 8),
        _mcDropdown<MonteCarloModel>(
          label: 'Simulation Model',
          infoText: 'Historical Bootstrap resamples annual returns from your active portfolio; 3Y Block Bootstrap preserves multi-year regimes; Parameterized Normal uses custom Mean & Volatility.',
          value: _model,
          items: MonteCarloModel.values
              .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) _rebuild(() => _model = v);
          },
        ),
        if (_model == MonteCarloModel.parameterized ||
            _model == MonteCarloModel.fatTailStudentT)
          ParameterSliderGroup(
            title: 'Parameterized Assumptions',
            items: [
              ParameterSliderItem(
                id: 'pRet',
                label: 'Expected Return',
                value: _paramReturnPct,
                min: 2.0,
                max: 20.0,
                divisions: 36,
                formatValue: (v) => '${v.toStringAsFixed(1)}%',
              ),
              ParameterSliderItem(
                id: 'pVol',
                label: 'Annual Volatility',
                value: _paramVolPct,
                min: 3.0,
                max: 35.0,
                divisions: 32,
                formatValue: (v) => '${v.toStringAsFixed(1)}%',
              ),
            ],
            onChanged: (id, val) => _rebuild(() {
              if (id == 'pRet') _paramReturnPct = val;
              if (id == 'pVol') _paramVolPct = val;
            }),
          ),
        _mcDropdown<SequenceRiskStress>(
          label: 'Sequence-of-Returns Stress',
          infoText: 'Forces the worst 1, 3, or 5 return years to occur immediately at retirement start to stress-test sequence risk.',
          value: _sequenceStress,
          items: SequenceRiskStress.values
              .map((s) => DropdownMenuItem(value: s, child: Text(s.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) _rebuild(() => _sequenceStress = v);
          },
        ),
        _mcDropdown<WithdrawalRule>(
          label: 'Withdrawal Rule',
          infoText: 'Fixed keeps inflation-adjusted spending rigid. Guyton-Klinger Guardrails skips inflation raises in down years and trims/raises spending dynamically when withdrawal rate breaches guardrails.',
          value: _withdrawalRule,
          items: WithdrawalRule.values
              .map((w) => DropdownMenuItem(value: w, child: Text(w.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) _rebuild(() => _withdrawalRule = v);
          },
        ),
        if (_withdrawalRule == WithdrawalRule.guytonKlinger)
          ParameterSliderGroup(
            title: 'Guyton-Klinger Guardrails',
            items: [
              ParameterSliderItem(
                id: 'gkUp',
                label: 'Upper Trigger (+%)',
                value: _gkUpperTriggerPct,
                min: 10,
                max: 40,
                divisions: 6,
                formatValue: (v) => '+${v.toInt()}%',
              ),
              ParameterSliderItem(
                id: 'gkLo',
                label: 'Lower Trigger (-%)',
                value: _gkLowerTriggerPct,
                min: 10,
                max: 40,
                divisions: 6,
                formatValue: (v) => '-${v.toInt()}%',
              ),
              ParameterSliderItem(
                id: 'gkAdj',
                label: 'Spend Adjust (±%)',
                value: _gkAdjustPct,
                min: 5,
                max: 25,
                divisions: 4,
                formatValue: (v) => '±${v.toInt()}%',
              ),
            ],
            onChanged: (id, val) => _rebuild(() {
              if (id == 'gkUp') _gkUpperTriggerPct = val;
              if (id == 'gkLo') _gkLowerTriggerPct = val;
              if (id == 'gkAdj') _gkAdjustPct = val;
            }),
          ),
        _mcDropdown<bool>(
          label: 'Multi-Stage Glide Path',
          infoText: 'Transitions your portfolio linearly from your current equity-heavy allocation to a defensive retirement allocation over the glide-path window.',
          value: _useGlidePath,
          items: const [
            DropdownMenuItem(value: false, child: Text('No (Single Stage)')),
            DropdownMenuItem(
              value: true,
              child: Text('Yes (Linear Glide Path)'),
            ),
          ],
          onChanged: (v) {
            if (v != null) _rebuild(() => _useGlidePath = v);
          },
        ),
        if (_useGlidePath)
          ParameterSliderGroup(
            title: 'Glide Path Schedule',
            items: [
              ParameterSliderItem(
                id: 'yRetire',
                label: 'Years to Retirement',
                value: _yearsToRetire.toDouble(),
                min: 1,
                max: _horizonYears.toDouble(),
                divisions: (_horizonYears - 1).clamp(1, 50),
                formatValue: (v) => 'Yr ${v.toInt()}',
              ),
              ParameterSliderItem(
                id: 'gYears',
                label: 'Transition Years',
                value: _glidePathYears.toDouble(),
                min: 1,
                max: 20,
                divisions: 19,
                formatValue: (v) => '${v.toInt()} yrs',
              ),
              ParameterSliderItem(
                id: 'endRet',
                label: 'Retirement Return',
                value: _endReturnPct,
                min: 2.0,
                max: 12.0,
                divisions: 20,
                formatValue: (v) => '${v.toStringAsFixed(1)}%',
              ),
            ],
            onChanged: (id, val) => _rebuild(() {
              if (id == 'yRetire') _yearsToRetire = val.round();
              if (id == 'gYears') _glidePathYears = val.round();
              if (id == 'endRet') _endReturnPct = val;
            }),
          ),
        _mcDropdown<bool>(
          label: 'Inflation Model',
          infoText: 'Fixed % applies constant annual inflation; Historical US CPI resamples actual 1970–2025 US inflation shocks.',
          value: _useHistInflation,
          items: const [
            DropdownMenuItem(value: false, child: Text('Fixed Annual %')),
            DropdownMenuItem(
              value: true,
              child: Text('Historical US CPI (1970–2025)'),
            ),
          ],
          onChanged: (v) {
            if (v != null) _rebuild(() => _useHistInflation = v);
          },
        ),
        ParameterSliderGroup(
          title: 'Inflation & Tax Drag',
          items: [
            if (!_useHistInflation)
              ParameterSliderItem(
                id: 'infl',
                label: 'Inflation Rate',
                value: _inflationPct,
                min: 0.0,
                max: 7.0,
                divisions: 28,
                formatValue: (v) => '${v.toStringAsFixed(2)}%',
              ),
            ParameterSliderItem(
              id: 'tax',
              label: 'Tax Drag (on Gains)',
              value: _taxDragPct,
              min: 0.0,
              max: 35.0,
              divisions: 35,
              formatValue: (v) => '${v.toStringAsFixed(0)}%',
            ),
          ],
          onChanged: (id, val) => _rebuild(() {
            if (id == 'infl') _inflationPct = val;
            if (id == 'tax') _taxDragPct = val;
          }),
        ),
      ],
    );
  }

  Widget _buildGoalsTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Cashflow Goals',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            Row(
              children: [
                if (RetirementPlanStore.instance.ssAnnual > 0 ||
                    RetirementPlanStore.instance.tipsFloorAnnual > 0)
                  IconButton(
                    tooltip: 'Import SS & TIPS Floor from Retirement Plan',
                    icon: Icon(
                      Icons.sync_alt,
                      color: AppColors.positive,
                      size: 18,
                    ),
                    onPressed: () {
                      final plan = RetirementPlanStore.instance;
                      final startYr = math.max(
                        1,
                        plan.retirementAge - plan.currentAge,
                      );
                      _rebuild(() {
                        if (plan.tipsFloorAnnual > 0) {
                          final yrs = math.max(1, plan.tipsFloorYears);
                          _goals.add(
                            FinancialGoal(
                              name: 'TIPS Spending Floor',
                              type: GoalCashflowType.withdrawal,
                              annualAmount: plan.tipsFloorAnnual,
                              startYear: startYr,
                              endYear: math.min(
                                _horizonYears,
                                startYr + yrs - 1,
                              ),
                            ),
                          );
                        }
                        if (plan.ssAnnual > 0) {
                          final ssYr = math.max(
                            1,
                            plan.ssStartAge - plan.currentAge,
                          );
                          _goals.add(
                            FinancialGoal(
                              name: 'Social Security Income',
                              type: GoalCashflowType.contribution,
                              annualAmount: plan.ssAnnual,
                              startYear: ssYr,
                              endYear: _horizonYears,
                            ),
                          );
                        }
                      });
                    },
                  ),
                IconButton(
                  tooltip: 'Add Goal',
                  icon: Icon(
                    Icons.add_circle_outline,
                    color: AppColors.accent,
                    size: 20,
                  ),
                  onPressed: _showAddGoalDialog,
                ),
              ],
            ),
          ],
        ),
        if (_goals.isEmpty)
          Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text(
              'No cashflow goals active — tap + to add savings or retirement withdrawals.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          )
        else
          for (int i = 0; i < _goals.length; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _goals[i].name,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${_goals[i].type == GoalCashflowType.contribution ? '+' : '-'}\$${_goals[i].annualAmount.toStringAsFixed(0)}/yr · Yrs ${_goals[i].startYear}–${_goals[i].endYear}',
                          style: TextStyle(
                            fontSize: 11,
                            color:
                                _goals[i].type == GoalCashflowType.contribution
                                ? AppColors.positive
                                : AppColors.warning,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.close,
                      size: 15,
                      color: AppColors.textSecondary,
                    ),
                    onPressed: () => _rebuild(() => _goals.removeAt(i)),
                  ),
                ],
              ),
            ),
        Divider(color: AppColors.border, height: 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                const Text(
                  'ALM Liabilities',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 6),
                const InfoBubbleIcon(
                  title: 'Asset-Liability Modeling (ALM)',
                  message: 'Add future liabilities (e.g., college tuition, pension obligation) to track your Funded Ratio % (Portfolio Assets / PV of Remaining Liabilities).',
                  size: 14,
                ),
              ],
            ),
            IconButton(
              tooltip: 'Add Liability',
              icon: Icon(
                Icons.add_circle_outline,
                color: AppColors.accent,
                size: 20,
              ),
              onPressed: _showAddLiabilityDialog,
            ),
          ],
        ),
        if (_liabilities.isEmpty)
          Text(
            'No liabilities added — Funded Ratio defaults to 100%.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          )
        else
          for (int i = 0; i < _liabilities.length; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _liabilities[i].name,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '\$${_liabilities[i].annualAmount.toStringAsFixed(0)}/yr · Yrs ${_liabilities[i].startYear}–${_liabilities[i].endYear}',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.negative,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.close,
                      size: 15,
                      color: AppColors.textSecondary,
                    ),
                    onPressed: () => _rebuild(() => _liabilities.removeAt(i)),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Future<void> _showAddGoalDialog() async {
    final nameCtrl = TextEditingController(text: 'Custom Goal');
    var type = GoalCashflowType.withdrawal;
    double amt = 24000;
    int startYr = 10;
    int endYr = 25;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('Add Cashflow Goal'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Goal Name'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<GoalCashflowType>(
                  initialValue: type,
                  dropdownColor: AppColors.surfaceElevated,
                  items: GoalCashflowType.values
                      .map(
                        (t) => DropdownMenuItem(value: t, child: Text(t.label)),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => type = v);
                  },
                ),
                const SizedBox(height: 10),
                Text('Annual Amount: \$${amt.toStringAsFixed(0)}/yr'),
                Slider(
                  value: amt,
                  min: 2000,
                  max: 120000,
                  divisions: 59,
                  onChanged: (v) => setDlg(() => amt = v),
                ),
                Text('Years: $startYr to $endYr'),
                RangeSlider(
                  values: RangeValues(startYr.toDouble(), endYr.toDouble()),
                  min: 1,
                  max: _horizonYears.toDouble(),
                  divisions: (_horizonYears - 1).clamp(1, 50),
                  onChanged: (r) => setDlg(() {
                    startYr = r.start.round();
                    endYr = r.end.round();
                  }),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                _rebuild(() {
                  _goals.add(
                    FinancialGoal(
                      name: nameCtrl.text.trim().isEmpty
                          ? 'Goal'
                          : nameCtrl.text.trim(),
                      type: type,
                      annualAmount: amt,
                      startYear: startYr,
                      endYear: endYr,
                    ),
                  );
                });
                Navigator.of(ctx).pop();
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddLiabilityDialog() async {
    final nameCtrl = TextEditingController(text: 'College / Liability');
    double amt = 30000;
    int startYr = 5;
    int endYr = 9;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('Add ALM Liability'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Liability Name',
                  ),
                ),
                const SizedBox(height: 10),
                Text('Annual Obligation: \$${amt.toStringAsFixed(0)}/yr'),
                Slider(
                  value: amt,
                  min: 2000,
                  max: 150000,
                  divisions: 74,
                  onChanged: (v) => setDlg(() => amt = v),
                ),
                Text('Years: $startYr to $endYr'),
                RangeSlider(
                  values: RangeValues(startYr.toDouble(), endYr.toDouble()),
                  min: 1,
                  max: _horizonYears.toDouble(),
                  divisions: (_horizonYears - 1).clamp(1, 50),
                  onChanged: (r) => setDlg(() {
                    startYr = r.start.round();
                    endYr = r.end.round();
                  }),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                _rebuild(() {
                  _liabilities.add(
                    AlmLiability(
                      name: nameCtrl.text.trim().isEmpty
                          ? 'Liability'
                          : nameCtrl.text.trim(),
                      annualAmount: amt,
                      startYear: startYr,
                      endYear: endYr,
                    ),
                  );
                });
                Navigator.of(ctx).pop();
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
  }

}

part of 'black_litterman_screen.dart';

extension _BlackLittermanSidebarPart on _BlackLittermanScreenState {
  Widget _buildSidebar(
    List<FactorFund> allFunds,
    List<FactorFund> activeFunds,
  ) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Black-Litterman Configuration',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Text(
                  'Prior Weights',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 5),
                const InfoBubbleIcon(
                  title: 'Equilibrium Prior Weights',
                  message: 'Equal Weight (1/N) starts neutral across assets; Workspace Weights uses your currently configured portfolio weights as the equilibrium anchor.',
                  size: 13,
                ),
              ],
            ),
            const SizedBox(height: 6),
            DropdownButtonFormField<bool>(
              isExpanded: true,
              initialValue: _useWorkspacePrior,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: const [
                DropdownMenuItem(
                  value: false,
                  child: Text('Equal Weight (1/N)'),
                ),
                DropdownMenuItem(
                  value: true,
                  child: Text('Current Workspace Weights'),
                ),
              ],
              onChanged: (v) {
                if (v != null) _rebuild(() => _useWorkspacePrior = v);
              },
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Flexible(
                  child: Text(
                    'Calibrate δ from Target Return',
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
                  title: 'Risk Aversion Calibration',
                  message: 'Yes derives Risk Aversion (δ) automatically from your Target Market Return % and prior portfolio variance. No lets you set δ manually.',
                  size: 13,
                ),
              ],
            ),
            const SizedBox(height: 6),
            DropdownButtonFormField<bool>(
              isExpanded: true,
              initialValue: _calibrateDelta,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: const [
                DropdownMenuItem(
                  value: true,
                  child: Text('Yes (Target Market Return)'),
                ),
                DropdownMenuItem(value: false, child: Text('No (Manual δ)')),
              ],
              onChanged: (v) {
                if (v != null) _rebuild(() => _calibrateDelta = v);
              },
            ),
            const SizedBox(height: 14),
            ParameterSliderGroup(
              title: 'Bayesian Parameters',
              infoText: 'Risk Aversion (δ) scales implied equilibrium returns (Π = δΣw). Tau (τ) controls how much weight your views carry vs. the prior (higher τ = stronger tilt toward views).',
              items: [
                if (_calibrateDelta)
                  ParameterSliderItem(
                    id: 'targetRet',
                    label: 'Target Market Return',
                    value: _targetMarketReturnPct,
                    min: 6.0,
                    max: 40.0,
                    divisions: 34,
                    formatValue: (v) => '${v.toStringAsFixed(1)}%',
                  )
                else
                  ParameterSliderItem(
                    id: 'delta',
                    label: 'Risk Aversion (δ)',
                    value: _riskAversion,
                    min: 1.0,
                    max: 5.0,
                    divisions: 16,
                    formatValue: (v) => v.toStringAsFixed(2),
                  ),
                ParameterSliderItem(
                  id: 'tau',
                  label: 'Prior Uncertainty (τ)',
                  value: _tau,
                  min: 0.01,
                  max: 0.25,
                  divisions: 24,
                  formatValue: (v) => v.toStringAsFixed(2),
                ),
                ParameterSliderItem(
                  id: 'minW',
                  label: 'Min Weight %',
                  value: _minWeightPct,
                  min: 0,
                  max: 25,
                  divisions: 25,
                  formatValue: (v) => '${v.toStringAsFixed(0)}%',
                ),
                ParameterSliderItem(
                  id: 'maxW',
                  label: 'Max Weight %',
                  value: _maxWeightPct,
                  min: 20,
                  max: 100,
                  divisions: 16,
                  formatValue: (v) => '${v.toStringAsFixed(0)}%',
                ),
              ],
              onChanged: (id, val) => _rebuild(() {
                if (id == 'targetRet') _targetMarketReturnPct = val;
                if (id == 'delta') _riskAversion = val;
                if (id == 'tau') _tau = val;
                if (id == 'minW') _minWeightPct = val;
                if (id == 'maxW') _maxWeightPct = val;
              }),
            ),
            Divider(color: AppColors.border, height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          'Investor Views',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const InfoBubbleIcon(
                        title: 'Investor Views (P·μ = Q)',
                        message: 'Add Absolute views (e.g. "SMH returns 15%/yr") or Relative views (e.g. "DXJ beats XLE by +4%/yr") with a Confidence % (10%–95%).',
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Add Investor View',
                  onPressed: activeFunds.isEmpty
                      ? null
                      : () => _showAddViewDialog(activeFunds),
                  icon: Icon(
                    Icons.add_circle_outline,
                    color: AppColors.accent,
                    size: 20,
                  ),
                ),
              ],
            ),
            if (_views.isEmpty && _factorViews.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'No views active — using pure equilibrium prior.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              )
            else ...[
              for (int i = 0; i < _views.length; i++)
                _buildViewTile(i, _views[i]),
              for (int i = 0; i < _factorViews.length; i++)
                _buildFactorViewTile(i, _factorViews[i]),
            ],
            const SizedBox(height: 12),
            TickerUniverseBar(
              label: 'Asset Pool',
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

  Widget _buildViewTile(int index, BlInvestorView v) {
    final desc = v.type == BlViewType.absolute
        ? '${v.assetA}: ${v.expectedReturnPct.toStringAsFixed(1)}%/yr'
        : '${v.assetA} > ${v.assetB}: +${v.expectedReturnPct.toStringAsFixed(1)}%/yr';
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
                  desc,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '${v.type.label} · Conf ${v.confidencePct.toStringAsFixed(0)}%',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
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
            onPressed: () => _rebuild(() => _views.removeAt(index)),
          ),
        ],
      ),
    );
  }

  Widget _buildFactorViewTile(int index, BlFactorView fv) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Factor ${fv.factorSymbol}: ${fv.expectedPremiumPct >= 0 ? '+' : ''}${fv.expectedPremiumPct.toStringAsFixed(1)}%/yr',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.accent,
                  ),
                ),
                Text(
                  'Factor-Implied View · Conf ${fv.confidencePct.toStringAsFixed(0)}%',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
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
            onPressed: () => _rebuild(() => _factorViews.removeAt(index)),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddFactorViewDialog() async {
    const factors = [
      (key: 'smb', sym: 'SMB (Size)'),
      (key: 'hml', sym: 'HML (Value)'),
      (key: 'rmw', sym: 'RMW (Profitability)'),
      (key: 'cma', sym: 'CMA (Investment)'),
      (key: 'mom', sym: 'MOM (Momentum)'),
    ];
    var selected = factors[1];
    double premPct = 3.0;
    double confPct = 60.0;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('Add Factor-Implied View'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selected.key,
                  dropdownColor: AppColors.surfaceElevated,
                  decoration: const InputDecoration(
                    labelText: 'Fama-French Factor',
                  ),
                  items: factors
                      .map(
                        (f) =>
                            DropdownMenuItem(value: f.key, child: Text(f.sym)),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setDlgState(() {
                        selected = factors.firstWhere((f) => f.key == v);
                      });
                    }
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  'Expected Factor Premium: ${premPct >= 0 ? '+' : ''}${premPct.toStringAsFixed(1)}%/yr',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Slider(
                  value: premPct,
                  min: -8.0,
                  max: 10.0,
                  divisions: 36,
                  onChanged: (v) => setDlgState(() => premPct = v),
                ),
                Text(
                  'Confidence: ${confPct.toStringAsFixed(0)}%',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Slider(
                  value: confPct,
                  min: 10.0,
                  max: 95.0,
                  divisions: 17,
                  onChanged: (v) => setDlgState(() => confPct = v),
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
                  _factorViews.add(
                    BlFactorView(
                      factorKey: selected.key,
                      factorSymbol: selected.sym.split(' ').first,
                      expectedPremiumPct: premPct,
                      confidencePct: confPct,
                    ),
                  );
                });
                Navigator.of(ctx).pop();
              },
              child: const Text('Add Factor View'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddViewDialog(List<FactorFund> activeFunds) async {
    var type = BlViewType.absolute;
    var assetA = activeFunds.first.ticker;
    var assetB = activeFunds.length > 1
        ? activeFunds[1].ticker
        : activeFunds.first.ticker;
    double retPct = 12.0;
    double confPct = 65.0;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('Add Investor View'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<BlViewType>(
                  initialValue: type,
                  dropdownColor: AppColors.surfaceElevated,
                  items: BlViewType.values
                      .map(
                        (t) => DropdownMenuItem(value: t, child: Text(t.label)),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setDlgState(() {
                        type = v;
                        retPct = v == BlViewType.absolute ? 12.0 : 4.0;
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: assetA,
                  dropdownColor: AppColors.surfaceElevated,
                  decoration: InputDecoration(
                    labelText: type == BlViewType.absolute
                        ? 'Asset'
                        : 'Outperforming Asset (A)',
                  ),
                  items: activeFunds
                      .map(
                        (f) => DropdownMenuItem(
                          value: f.ticker,
                          child: Text(f.ticker),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlgState(() => assetA = v);
                  },
                ),
                if (type == BlViewType.relative) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: assetB,
                    dropdownColor: AppColors.surfaceElevated,
                    decoration: const InputDecoration(
                      labelText: 'Underperforming Asset (B)',
                    ),
                    items: activeFunds
                        .map(
                          (f) => DropdownMenuItem(
                            value: f.ticker,
                            child: Text(f.ticker),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDlgState(() => assetB = v);
                    },
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  type == BlViewType.absolute
                      ? 'Expected Return: ${retPct.toStringAsFixed(1)}%/yr'
                      : 'Expected Outperformance: +${retPct.toStringAsFixed(1)}%/yr',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Slider(
                  value: retPct,
                  min: type == BlViewType.absolute ? -5.0 : 0.5,
                  max: type == BlViewType.absolute ? 30.0 : 15.0,
                  divisions: 35,
                  onChanged: (v) => setDlgState(() => retPct = v),
                ),
                Text(
                  'View Confidence: ${confPct.toStringAsFixed(0)}%',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Slider(
                  value: confPct,
                  min: 10.0,
                  max: 95.0,
                  divisions: 17,
                  onChanged: (v) => setDlgState(() => confPct = v),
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
                  _views.add(
                    BlInvestorView(
                      type: type,
                      assetA: assetA,
                      assetB: type == BlViewType.relative ? assetB : null,
                      expectedReturnPct: retPct,
                      confidencePct: confPct,
                    ),
                  );
                });
                Navigator.of(ctx).pop();
              },
              child: const Text('Add View'),
            ),
          ],
        ),
      ),
    );
  }

}

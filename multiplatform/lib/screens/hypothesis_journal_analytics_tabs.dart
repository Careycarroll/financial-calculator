part of 'hypothesis_journal_screen.dart';

extension _HypothesisJournalAnalyticsTabsPart on _HypothesisJournalScreenState {
  Widget _buildCalibrationTab() {
    final summary = computeCalibrationSummary(
      hypotheses: _store.hypotheses,
      reviews: _store.latestReviews,
    );

    if (summary.totalReviewed == 0) {
      return Card(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Append at least one post-mortem review to see calibration metrics and hit rates.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            _kpiTile('Reviewed', '${summary.totalReviewed}'),
            _kpiTile(
              'Hit Rate',
              '${(summary.overallHitRate * 100).toStringAsFixed(1)}%',
            ),
            _kpiTile(
              'Overconf. Gap',
              '${summary.overconfidenceGap >= 0 ? '+' : ''}${(summary.overconfidenceGap * 100).toStringAsFixed(1)}%',
            ),
            _kpiTile(
              'Brier Score',
              summary.brierScore.toStringAsFixed(3),
            ),
            _kpiTile(
              'Avg Gross Excess',
              '${(summary.avgGrossExcessDecimal * 100).toStringAsFixed(2)}%',
            ),
            _kpiTile(
              'Avg Net Excess',
              '${(summary.avgNetExcessDecimal * 100).toStringAsFixed(2)}%',
            ),
            if (summary.counterfactualCount > 0) ...[
              _kpiTile(
                'Beat Counterfactual',
                '${((summary.counterfactualBeatRate ?? 0.0) * 100).toStringAsFixed(1)}%',
              ),
              _kpiTile(
                'Avg vs CF (${summary.counterfactualCount})',
                '${((summary.avgVsCounterfactualDecimal ?? 0.0) * 100) >= 0 ? '+' : ''}${((summary.avgVsCounterfactualDecimal ?? 0.0) * 100).toStringAsFixed(2)}%',
              ),
            ],
            const InfoBubbleIcon(
              title: 'Calibration Metrics',
              message:
                  'Brier Score = mean((p − outcome)²) where 0.0 is perfect and 0.25 equals coin-flipping at 50%. Overconfidence Gap = avg stated probability minus realized hit rate. Beat Counterfactual compares thesis returns against the saved alternative ticker (e.g., SGOV).',
            ),
          ],
        ),
        const SizedBox(height: 12),
        _bucketCard('By Macro Regime (VIX)', summary.byVixRegime),
        const SizedBox(height: 10),
        _bucketCard('By Confidence (1–5)', summary.byConfidence),
        const SizedBox(height: 10),
        _bucketCard('By Category', summary.byCategory),
        const SizedBox(height: 10),
        _bucketCard('By Horizon (Trading Days)', summary.byHorizonDays),
        const SizedBox(height: 10),
        _bucketCard('By Decision', summary.byDecision),
      ],
    );
  }

  Widget _kpiTile(String label, String value) {
    return SizedBox(
      width: 170,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(
                      fontSize: 11.5, color: AppColors.textSecondary)),
              const SizedBox(height: 4),
              Text(value,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bucketCard(String title, List<CalibrationBucket> buckets) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Table(
              columnWidths: const {
                0: FlexColumnWidth(2),
                1: FlexColumnWidth(1),
                2: FlexColumnWidth(1.2),
                3: FlexColumnWidth(1.4),
                4: FlexColumnWidth(1.4),
              },
              children: [
                TableRow(
                  children: [
                    Text('Bucket',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                    Text('Count',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                    Text('Hit Rate',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                    Text('Avg Gross',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                    Text('Avg Net',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                  ],
                ),
                for (final b in buckets)
                  TableRow(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(b.key, style: const TextStyle(fontSize: 12)),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child:
                            Text('${b.count}', style: const TextStyle(fontSize: 12)),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          '${(b.hitRate * 100).toStringAsFixed(0)}%',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          '${(b.avgGrossExcessDecimal * 100).toStringAsFixed(2)}%',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          '${(b.avgNetExcessDecimal * 100).toStringAsFixed(2)}%',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFrictionLabTab() {
    final notional = double.tryParse(_notionalCtrl.text) ?? 25000;
    final edgePct = double.tryParse(_edgePctCtrl.text) ?? 0.0;
    final gainPct = double.tryParse(_gainPctCtrl.text) ?? 0.0;
    final horizonYrs = double.tryParse(_horizonYearsCtrl.text) ?? 1.0;

    SwapEvaluationResult? result;
    String? errorMsg;
    try {
      result = evaluateSwapVsHold(
        SwapEvaluationInput(
          notionalUsd: notional,
          fromCost: TickerExecutionCost.fromTier(
            _fromTickerCtrl.text,
            _fromTier,
          ),
          toCost: TickerExecutionCost.fromTier(
            _toTickerCtrl.text,
            _toTier,
          ),
          expectedGrossEdgeDecimal: edgePct / 100.0,
          horizonYears: horizonYrs,
          accountType: _accountType,
          unrealizedGainFraction: gainPct / 100.0,
          isLongTermGain: _isLongTermGain,
          includeExitRoundTrip: _includeExitRoundTrip,
        ),
      );
    } catch (e) {
      errorMsg = '$e';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Swap vs. Hold Trading Friction Check (#225)',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: 140,
                  child: TextField(
                    controller: _notionalCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Notional (\$)', isDense: true),
                    onChanged: (_) => _rebuild(() {}),
                  ),
                ),
                SizedBox(
                  width: 128,
                  child: TextField(
                    controller: _fromTickerCtrl,
                    decoration: InputDecoration(
                      labelText: 'Sell Ticker',
                      isDense: true,
                      suffixIcon: IconButton(
                        tooltip: 'Pick sell ticker',
                        icon: const Icon(Icons.manage_search, size: 16),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: () =>
                            _openSingleTickerPicker(_fromTickerCtrl),
                      ),
                    ),
                    onChanged: (_) => _rebuild(() {}),
                  ),
                ),
                SizedBox(
                  width: 195,
                  child: DropdownButtonFormField<LiquidityTier>(
                    initialValue: _fromTier,
                    isDense: true,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'Sell Tier', isDense: true),
                    items: [
                      for (final t in LiquidityTier.values)
                        if (t != LiquidityTier.custom)
                          DropdownMenuItem(
                            value: t,
                            child: Text(t.label, overflow: TextOverflow.ellipsis),
                          ),
                    ],
                    onChanged: (v) {
                      if (v != null) _rebuild(() => _fromTier = v);
                    },
                  ),
                ),
                SizedBox(
                  width: 128,
                  child: TextField(
                    controller: _toTickerCtrl,
                    decoration: InputDecoration(
                      labelText: 'Buy Ticker',
                      isDense: true,
                      suffixIcon: IconButton(
                        tooltip: 'Pick buy ticker',
                        icon: const Icon(Icons.manage_search, size: 16),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: () =>
                            _openSingleTickerPicker(_toTickerCtrl),
                      ),
                    ),
                    onChanged: (_) => _rebuild(() {}),
                  ),
                ),
                SizedBox(
                  width: 195,
                  child: DropdownButtonFormField<LiquidityTier>(
                    initialValue: _toTier,
                    isDense: true,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'Buy Tier', isDense: true),
                    items: [
                      for (final t in LiquidityTier.values)
                        if (t != LiquidityTier.custom)
                          DropdownMenuItem(
                            value: t,
                            child: Text(t.label, overflow: TextOverflow.ellipsis),
                          ),
                    ],
                    onChanged: (v) {
                      if (v != null) _rebuild(() => _toTier = v);
                    },
                  ),
                ),
                SizedBox(
                  width: 130,
                  child: TextField(
                    controller: _edgePctCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Gross Edge (%)', isDense: true),
                    onChanged: (_) => _rebuild(() {}),
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: TextField(
                    controller: _horizonYearsCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Horizon (yrs)', isDense: true),
                    onChanged: (_) => _rebuild(() {}),
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: DropdownButtonFormField<AccountTaxType>(
                    initialValue: _accountType,
                    isDense: true,
                    decoration: const InputDecoration(
                        labelText: 'Account Type', isDense: true),
                    items: [
                      for (final a in AccountTaxType.values)
                        DropdownMenuItem(value: a, child: Text(a.label)),
                    ],
                    onChanged: (v) {
                      if (v != null) _rebuild(() => _accountType = v);
                    },
                  ),
                ),
                if (_accountType == AccountTaxType.taxable) ...[
                  SizedBox(
                    width: 140,
                    child: TextField(
                      controller: _gainPctCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Unreal. Gain (%)', isDense: true),
                      onChanged: (_) => _rebuild(() {}),
                    ),
                  ),
                  FilterChip(
                    label: Text(_isLongTermGain ? 'Long-Term' : 'Short-Term'),
                    selected: _isLongTermGain,
                    onSelected: (v) => _rebuild(() => _isLongTermGain = v),
                  ),
                ],
                FilterChip(
                  label: const Text('Include Exit Round-Trip'),
                  selected: _includeExitRoundTrip,
                  onSelected: (v) => _rebuild(() => _includeExitRoundTrip = v),
                ),
              ],
            ),
            const Divider(height: 24),
            if (errorMsg != null)
              Text(errorMsg,
                  style: TextStyle(color: AppColors.negative))
            else if (result != null) ...[
              Row(
                children: [
                  Chip(
                    label: Text(
                      'Verdict: ${result.verdict.label}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: switch (result.verdict) {
                          SwapVerdict.swap => AppColors.positive,
                          SwapVerdict.marginal => AppColors.warning,
                          SwapVerdict.hold => AppColors.negative,
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(result.reason,
                        style: const TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  _kpiTile(
                    'Execution Cost',
                    '${result.totalExecutionCostBps.toStringAsFixed(1)} bps',
                  ),
                  _kpiTile(
                    'Tax Drag',
                    '${result.estimatedTaxDragBps.toStringAsFixed(1)} bps',
                  ),
                  _kpiTile(
                    'Total Friction',
                    '\$${result.totalFrictionUsd.toStringAsFixed(0)}',
                  ),
                  _kpiTile(
                    'Net Alpha',
                    '${result.netAlphaBps.toStringAsFixed(1)} bps',
                  ),
                  _kpiTile(
                    'Breakeven / yr',
                    '${result.annualizedBreakevenEdgeBps.toStringAsFixed(1)} bps',
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Investment Committee Memo export (#275)
  // ---------------------------------------------------------------------------

  String _buildIcMemoMarkdown(MarketHypothesis h) {
    final status = _store.statusFor(h);
    final latest = _store.latestReviewFor(h.id);
    final statusLabel = status == HypothesisStatus.reviewed
        ? ((latest?.hit ?? false) ? 'Reviewed · Hit' : 'Reviewed · Miss')
        : status.label;
    final runMap = {for (final e in _runJournal.entries) e.runId: e};
    final linkedEnvs = <ToolIoEnvelope>[];
    final linkedNotes = <String, String>{};
    for (final rid in h.linkedRunIds) {
      final entry = runMap[rid];
      if (entry == null) continue;
      linkedEnvs.add(entry.envelope);
      if (entry.note.isNotEmpty) linkedNotes[rid] = entry.note;
    }
    final estFriction = HypothesisContextService.estimateDefaultFrictionBps(
      h.affectedTickers,
      benchmarkTicker: h.benchmarkTicker,
    );
    return RunMemoExporter.toInvestmentCommitteeMarkdown(
      hypothesis: h,
      statusLabel: statusLabel,
      reviews: _store.reviewsFor(h.id),
      linkedRunEnvelopes: linkedEnvs,
      linkedRunNotes: linkedNotes,
      estimatedFrictionBps: estFriction,
    );
  }

  String _safeMemoFileBase(MarketHypothesis h) {
    final clean = h.id
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    return 'ic_memo_$clean';
  }

  Future<void> _exportIcMemo(MarketHypothesis h, String action) async {
    try {
      final md = _buildIcMemoMarkdown(h);
      final baseName = _safeMemoFileBase(h);
      if (action == 'copy_md') {
        await Clipboard.setData(ClipboardData(text: md));
        _showSnack('Copied IC Memo Markdown to clipboard.');
      } else if (action == 'save_md') {
        final msg = await ExportService.exportMarkdown(
          fileName: '$baseName.md',
          content: md,
        );
        _showSnack(msg, isError: msg.startsWith('Save failed'));
      } else if (action == 'save_pdf') {
        final bytes = await RunPdfExporter.fromMarkdown(
          md,
          title: 'IC Memo: ${h.eventSummary}',
          footerLabel: 'Hypothesis ${h.id} · ${h.asOfDate}',
        );
        final msg = await ExportService.exportBytes(
          fileName: '$baseName.pdf',
          bytes: bytes,
        );
        _showSnack(msg, isError: msg.startsWith('Save failed'));
      }
    } catch (e) {
      _showSnack('IC Memo export failed: $e', isError: true);
    }
  }

}

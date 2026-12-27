part of 'hypothesis_journal_screen.dart';

extension _HypothesisJournalReviewDialogPart on _HypothesisJournalScreenState {
  Future<void> _openReviewDialog(MarketHypothesis h) async {
    final cached = _autoPreviews[h.id];
    final defaultBps = HypothesisContextService.estimateDefaultFrictionBps(
      h.affectedTickers,
      benchmarkTicker: h.benchmarkTicker,
    );
    final grossCtrl = TextEditingController(
      text: cached != null
          ? (cached.grossReturnDecimal * 100).toStringAsFixed(2)
          : '0.0',
    );
    final benchCtrl = TextEditingController(
      text: cached != null
          ? (cached.benchmarkReturnDecimal * 100).toStringAsFixed(2)
          : '0.0',
    );
    final cfTicker = h.counterfactualTicker;
    final cfCtrl = cfTicker != null
        ? TextEditingController(
            text: cached?.counterfactualReturnDecimal != null
                ? (cached!.counterfactualReturnDecimal! * 100)
                    .toStringAsFixed(2)
                : '',
          )
        : null;
    final ddCtrl = TextEditingController(
      text: cached != null
          ? (cached.maxDrawdownDecimal * 100).toStringAsFixed(2)
          : '0.0',
    );
    final frictionCtrl = TextEditingController(
      text: (cached?.frictionBps ?? defaultBps).toStringAsFixed(1),
    );
    final noteCtrl = TextEditingController();
    bool invalidationTriggered = false;
    bool pullingDb = false;
    String? dbStatus = cached != null
        ? 'Pre-filled from batch check: ${cached.entryDate} → ${cached.exitDate} (${cached.tradingDaysElapsed}d).'
        : 'Default friction est.: ${defaultBps.toStringAsFixed(1)} bps (from LiquidityTier).';
    String entryDate = cached?.entryDate ?? h.asOfDate;
    String exitDate = _HypothesisJournalScreenState._todayIso();
    int tradingDaysElapsed = h.horizonDays;
    SnapshotVerification? snapshotCheck = _snapshotChecks[h.id];
    String? reviewSnapshotId;

    Future<void> pullFromMarketDb(StateSetter setLocal) async {
      setLocal(() {
        pullingDb = true;
        dbStatus = null;
      });
      try {
        final seriesMap = <String, List<DailyPricePoint>>{};
        final symbols = <String>{
          ...h.affectedTickers,
          h.benchmarkTicker.trim().toUpperCase(),
          if (cfTicker != null) cfTicker.trim().toUpperCase(),
        };
        for (final sym in symbols) {
          seriesMap[sym] = await market_db.loadMarketDbDailySeries(sym);
        }
        final check = MarketSnapshotService.verifyDailySnapshot(
          pinnedSnapshotId: h.dataSnapshotId,
          asOfDate: h.asOfDate,
          seriesByTicker: seriesMap,
        );
        snapshotCheck = check;
        if (mounted) _rebuild(() => _snapshotChecks[h.id] = check);
        if (check.isMismatch) {
          DiagnosticsLog.instance.log(
            'JOURNAL',
            'Snapshot mismatch during review of "${h.eventSummary}" (${h.id}): '
                'pinned=${check.shortId(check.pinnedId)} vs current=${check.shortId(check.currentId)}.',
            tag: DiagnosticTag.warn,
          );
        }
        final frictionBps = (double.tryParse(frictionCtrl.text) ?? 0.0)
            .clamp(0.0, 10000.0)
            .toDouble();
        final evaluated = evaluateHypothesisOnDailySeries(
          hypothesis: h,
          priceSeriesByTicker: seriesMap,
          frictionBps: frictionBps,
        );
        if (evaluated == null) {
          setLocal(() {
            pullingDb = false;
            dbStatus =
                'Insufficient Market DB daily prices for ${h.horizonDays}d from ${h.asOfDate} — enter manually.';
          });
          return;
        }
        grossCtrl.text = (evaluated.grossReturnDecimal * 100).toStringAsFixed(2);
        benchCtrl.text =
            (evaluated.benchmarkReturnDecimal * 100).toStringAsFixed(2);
        if (cfCtrl != null && evaluated.counterfactualReturnDecimal != null) {
          cfCtrl.text =
              (evaluated.counterfactualReturnDecimal! * 100).toStringAsFixed(2);
        }
        ddCtrl.text = (evaluated.maxDrawdownDecimal * 100).toStringAsFixed(2);
        entryDate = evaluated.entryDate;
        exitDate = evaluated.exitDate;
        tradingDaysElapsed = evaluated.tradingDaysElapsed;
        reviewSnapshotId = MarketSnapshotService.idForDailySeries(
          seriesMap,
          asOfDate: exitDate,
        );
        setLocal(() {
          pullingDb = false;
          dbStatus =
              'Loaded from Market DB: $entryDate → $exitDate ($tradingDaysElapsed trading days).';
        });
      } catch (e) {
        setLocal(() {
          pullingDb = false;
          dbStatus = 'Market DB lookup failed: $e';
        });
      }
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Append Post-Mortem Review'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    h.eventSummary,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: pullingDb ? null : () => pullFromMarketDb(setLocal),
                    icon: pullingDb
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.storage_outlined, size: 15),
                    label: Text(
                      pullingDb
                          ? 'Loading Market DB...'
                          : 'Auto-Evaluate from Market DB',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  if (dbStatus != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      dbStatus!,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                  if (snapshotCheck != null && snapshotCheck!.isMismatch) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.warning.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: AppColors.warning.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        'Data snapshot mismatch as of ${h.asOfDate}: pinned '
                        '${snapshotCheck!.shortId(snapshotCheck!.pinnedId)} vs current '
                        '${snapshotCheck!.shortId(snapshotCheck!.currentId)}. '
                        'Historical prices on/before entry may have been restated (split/dividend).',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.warning,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: grossCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Gross Return (%)',
                            isDense: true,
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                              signed: true, decimal: true),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: benchCtrl,
                          decoration: InputDecoration(
                            labelText: '${h.benchmarkTicker} Return (%)',
                            isDense: true,
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                              signed: true, decimal: true),
                        ),
                      ),
                    ],
                  ),
                  if (cfCtrl != null && cfTicker != null) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: cfCtrl,
                      decoration: InputDecoration(
                        labelText: '$cfTicker Counterfactual Return (%)',
                        hintText: 'Optional do-nothing hurdle',
                        isDense: true,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                          signed: true, decimal: true),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: ddCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Max Drawdown (%)',
                            isDense: true,
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                              signed: true, decimal: true),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: frictionCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Friction (bps)',
                            isDense: true,
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Invalidation rule triggered'),
                    value: invalidationTriggered,
                    onChanged: (v) =>
                        setLocal(() => invalidationTriggered = v ?? false),
                  ),
                  TextField(
                    controller: noteCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Post-mortem note',
                      hintText: 'What worked, what surprised you?',
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save Review'),
            ),
          ],
        ),
      ),
    );

    if (saved != true) {
      grossCtrl.dispose();
      benchCtrl.dispose();
      cfCtrl?.dispose();
      ddCtrl.dispose();
      frictionCtrl.dispose();
      noteCtrl.dispose();
      return;
    }

    final gross = (double.tryParse(grossCtrl.text) ?? 0.0) / 100.0;
    final bench = (double.tryParse(benchCtrl.text) ?? 0.0) / 100.0;
    final cfParsed =
        cfCtrl != null ? double.tryParse(cfCtrl.text.trim()) : null;
    final cfReturn = cfParsed != null ? cfParsed / 100.0 : null;
    final cfExcess = cfReturn != null ? gross - cfReturn : null;
    final dd = (double.tryParse(ddCtrl.text) ?? 0.0) / 100.0;
    final frictionBps = (double.tryParse(frictionCtrl.text) ?? 0.0)
        .clamp(0.0, 10000.0)
        .toDouble();
    final excess = gross - bench;
    final frictionDec = frictionBps / 10000.0;
    final netExcess = switch (h.direction) {
      HypothesisDirection.bearish => -gross - frictionDec,
      HypothesisDirection.bullish ||
      HypothesisDirection.relativeOutperform =>
        excess - frictionDec,
    };
    final hit = switch (h.direction) {
      HypothesisDirection.bullish => gross > 0,
      HypothesisDirection.bearish => gross < 0,
      HypothesisDirection.relativeOutperform => excess > 0,
    };

    await _store.appendReview(
      HypothesisReview(
        hypothesisId: h.id,
        reviewedAt: DateTime.now().toIso8601String(),
        entryDate: entryDate,
        exitDate: exitDate,
        tradingDaysElapsed: tradingDaysElapsed,
        grossReturnDecimal: gross,
        benchmarkReturnDecimal: bench,
        excessReturnDecimal: excess,
        counterfactualReturnDecimal: cfReturn,
        counterfactualExcessReturnDecimal: cfExcess,
        frictionBps: frictionBps,
        netExcessReturnDecimal: netExcess,
        maxDrawdownDecimal: dd > 0 ? -dd : dd,
        hit: hit,
        invalidationTriggered: invalidationTriggered,
        postMortemNote: noteCtrl.text.trim(),
        dataSnapshotId: reviewSnapshotId,
      ),
    );

    grossCtrl.dispose();
    benchCtrl.dispose();
    cfCtrl?.dispose();
    ddCtrl.dispose();
    frictionCtrl.dispose();
    noteCtrl.dispose();
    _showSnack('Review appended (original thesis preserved).');
  }

}

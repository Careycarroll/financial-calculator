part of 'hypothesis_journal_screen.dart';

extension _HypothesisJournalQueueTabPart on _HypothesisJournalScreenState {
  Widget _buildQueueTab() {
    final all = _store.hypotheses;
    final pendingCount = _store.pending().length;
    final dueCount = _store.dueForReview().length;
    final reviewedCount = _store.reviewed().length;

    final filtered = _statusFilter == null
        ? all
        : all.where((h) => _store.statusFor(h) == _statusFilter).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: Text('All (${all.length})'),
              selected: _statusFilter == null,
              onSelected: (_) => _rebuild(() => _statusFilter = null),
            ),
            ChoiceChip(
              label: Text('Pending ($pendingCount)'),
              selected: _statusFilter == HypothesisStatus.pending,
              onSelected: (_) =>
                  _rebuild(() => _statusFilter = HypothesisStatus.pending),
            ),
            ChoiceChip(
              label: Text('Due for Review ($dueCount)'),
              selected: _statusFilter == HypothesisStatus.dueForReview,
              onSelected: (_) =>
                  _rebuild(() => _statusFilter = HypothesisStatus.dueForReview),
            ),
            ChoiceChip(
              label: Text('Reviewed ($reviewedCount)'),
              selected: _statusFilter == HypothesisStatus.reviewed,
              onSelected: (_) =>
                  _rebuild(() => _statusFilter = HypothesisStatus.reviewed),
            ),
            if (dueCount > 0)
              OutlinedButton.icon(
                onPressed: _evaluatingDue ? null : _evaluateAllDue,
                icon: _evaluatingDue
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.storage_outlined, size: 15),
                label: Text(
                  _evaluatingDue ? 'Evaluating...' : 'Evaluate Due ($dueCount)',
                  style: const TextStyle(fontSize: 11.5),
                ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(Icons.edit_note,
                      size: 36, color: AppColors.textSecondary),
                  const SizedBox(height: 8),
                  const Text(
                    'No hypotheses in this queue yet.',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Create a thesis in the "New Thesis" tab or import one via ⋮ → JSON I/O.',
                    style: TextStyle(
                        fontSize: 12, color: AppColors.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => _rebuild(() => _activeTab = 1),
                    icon: const Icon(Icons.add_box_outlined, size: 16),
                    label: const Text('New Thesis'),
                  ),
                ],
              ),
            ),
          )
        else
          for (final h in filtered) _buildHypothesisCard(h),
      ],
    );
  }

  Widget _buildHypothesisCard(MarketHypothesis h) {
    final status = _store.statusFor(h);
    final review = _store.latestReviewFor(h.id);
    final statusColor = switch (status) {
      HypothesisStatus.pending => AppColors.textSecondary,
      HypothesisStatus.dueForReview => AppColors.warning,
      HypothesisStatus.reviewed =>
        (review?.hit ?? false) ? AppColors.positive : AppColors.negative,
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    h.eventSummary,
                    style: const TextStyle(
                        fontSize: 14.5, fontWeight: FontWeight.w700),
                  ),
                ),
                Chip(
                  label: Text(
                    status == HypothesisStatus.reviewed
                        ? (review!.hit ? 'Reviewed · Hit' : 'Reviewed · Miss')
                        : status.label,
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: statusColor),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(h.asOfDate,
                    style: TextStyle(
                        fontSize: 11.5, color: AppColors.textSecondary)),
                Text(h.affectedTickers.join(', '),
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w600)),
                Text('vs ${h.benchmarkTicker}',
                    style: TextStyle(
                        fontSize: 11.5, color: AppColors.textSecondary)),
                if (h.counterfactualTicker != null)
                  Text('CF ${h.counterfactualTicker}',
                      style: TextStyle(
                          fontSize: 11.5, color: AppColors.textSecondary)),
                Text('${h.horizonDays}d',
                    style: const TextStyle(fontSize: 11.5)),
                Text('${h.category.label} · ${h.direction.label}',
                    style: const TextStyle(fontSize: 11.5)),
                Text('Decision: ${h.decision.label}',
                    style: TextStyle(
                        fontSize: 11.5, color: AppColors.accent)),
                Text('Conf: ${h.confidence}/5',
                    style: const TextStyle(fontSize: 11.5)),
                if (h.dataSnapshotId != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      _shortRunId(h.dataSnapshotId!),
                      style: TextStyle(
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
            if (h.reasoning.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(h.reasoning, style: const TextStyle(fontSize: 12.5)),
            ],
            if (h.invalidationNote.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Invalidation: ${h.invalidationNote}',
                style: TextStyle(
                    fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
            if (h.linkedRunIds.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Runs:',
                    style: TextStyle(
                        fontSize: 11, color: AppColors.textSecondary),
                  ),
                  for (final rid in h.linkedRunIds)
                    ActionChip(
                      avatar: const Icon(Icons.push_pin_outlined, size: 13),
                      label: Text(
                        _shortRunId(rid),
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontFamily: 'monospace',
                        ),
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _jumpToRunInJournal(rid),
                    ),
                ],
              ),
            ],
            if (h.macroContext != null) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (h.macroContext!.vix != null)
                    Text('VIX ${h.macroContext!.vix!.toStringAsFixed(1)}',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                  if (h.macroContext!.spy1mPct != null)
                    Text(
                        'SPY 1M ${(h.macroContext!.spy1mPct! * 100).toStringAsFixed(1)}%',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                  if (h.macroContext!.spy3mPct != null)
                    Text(
                        'SPY 3M ${(h.macroContext!.spy3mPct! * 100).toStringAsFixed(1)}%',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                  if (h.macroContext!.treasury10yPct != null)
                    Text(
                        '10Y ${(h.macroContext!.treasury10yPct! * 100).toStringAsFixed(2)}%',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                ],
              ),
            ],
            if (h.dataPoints.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final d in h.dataPoints)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${d.label}: ${d.value}${d.unit ?? ''}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                ],
              ),
            ],
            if (h.articles.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final a in h.articles)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: (a.url != null && a.url!.trim().isNotEmpty)
                            ? () {
                                final uri = Uri.tryParse(a.url!.trim());
                                if (uri != null) {
                                  launchUrl(
                                    uri,
                                    mode: LaunchMode.externalApplication,
                                  );
                                }
                              }
                            : null,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                '• ${a.title}${a.source != null ? ' (${a.source})' : ''}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: (a.url != null &&
                                          a.url!.trim().isNotEmpty)
                                      ? AppColors.accent
                                      : AppColors.textSecondary,
                                  decoration: (a.url != null &&
                                          a.url!.trim().isNotEmpty)
                                      ? TextDecoration.underline
                                      : TextDecoration.none,
                                ),
                              ),
                            ),
                            if (a.url != null && a.url!.trim().isNotEmpty) ...[
                              const SizedBox(width: 4),
                              Icon(
                                Icons.open_in_new,
                                size: 11,
                                color: AppColors.accent,
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (a.excerpt != null && a.excerpt!.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(left: 10, top: 1),
                          child: Text(
                            a.excerpt!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: AppColors.textSecondary,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
            if (review == null && _autoPreviews.containsKey(h.id)) ...[
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Market DB Preview ready: Gross ${(_autoPreviews[h.id]!.grossReturnDecimal * 100).toStringAsFixed(2)}% · Net Excess ${(_autoPreviews[h.id]!.netExcessReturnDecimal * 100).toStringAsFixed(2)}% · Est. Friction ${_autoPreviews[h.id]!.frictionBps.toStringAsFixed(1)} bps'
                  '${_snapshotChecks[h.id]?.isMismatch == true ? ' · ⚠ Snapshot restated (${_snapshotChecks[h.id]!.shortId(_snapshotChecks[h.id]!.pinnedId)} ≠ ${_snapshotChecks[h.id]!.shortId(_snapshotChecks[h.id]!.currentId)})' : ''}',
                  style: TextStyle(
                    fontSize: 11,
                    color: _snapshotChecks[h.id]?.isMismatch == true
                        ? AppColors.warning
                        : AppColors.accent,
                  ),
                ),
              ),
            ],
            if (review != null) ...[
              const Divider(height: 18),
              Wrap(
                spacing: 14,
                runSpacing: 4,
                children: [
                  Text(
                    'Gross: ${(review.grossReturnDecimal * 100).toStringAsFixed(2)}%',
                    style: const TextStyle(fontSize: 12),
                  ),
                  Text(
                    'Net Excess: ${(review.netExcessReturnDecimal * 100).toStringAsFixed(2)}%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: review.netExcessReturnDecimal >= 0
                          ? AppColors.positive
                          : AppColors.negative,
                    ),
                  ),
                  if (review.counterfactualExcessReturnDecimal != null)
                    Text(
                      'vs CF${h.counterfactualTicker != null ? ' (${h.counterfactualTicker})' : ''}: ${(review.counterfactualExcessReturnDecimal! * 100) >= 0 ? '+' : ''}${(review.counterfactualExcessReturnDecimal! * 100).toStringAsFixed(2)}%',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: review.counterfactualExcessReturnDecimal! >= 0
                            ? AppColors.positive
                            : AppColors.negative,
                      ),
                    ),
                  Text(
                    'Max DD: ${(review.maxDrawdownDecimal * 100).toStringAsFixed(2)}%',
                    style: const TextStyle(fontSize: 12),
                  ),
                  Text(
                    'Friction: ${review.frictionBps.toStringAsFixed(1)} bps',
                    style: TextStyle(
                        fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ),
              if (review.postMortemNote.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  'Post-mortem: ${review.postMortemNote}',
                  style: TextStyle(
                      fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ],
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                PopupMenuButton<String>(
                  tooltip: 'Export Investment Committee Memo',
                  onSelected: (action) => _exportIcMemo(h, action),
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'copy_md',
                      child: ListTile(
                        dense: true,
                        leading: Icon(Icons.content_copy_outlined, size: 16),
                        title: Text('Copy Markdown'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'save_md',
                      child: ListTile(
                        dense: true,
                        leading: Icon(Icons.description_outlined, size: 16),
                        title: Text('Save Markdown (.md)'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'save_pdf',
                      child: ListTile(
                        dense: true,
                        leading: Icon(Icons.picture_as_pdf_outlined, size: 16),
                        title: Text('Save PDF (.pdf)'),
                      ),
                    ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.article_outlined,
                            size: 15, color: AppColors.accent),
                        const SizedBox(width: 4),
                        Text(
                          'IC Memo',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                TextButton.icon(
                  onPressed: () => _openReviewDialog(h),
                  icon: const Icon(Icons.rate_review_outlined, size: 15),
                  label: Text(
                    review == null ? 'Add Review' : 'Append Review',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Delete hypothesis',
                  icon: Icon(Icons.delete_outline,
                      size: 18, color: AppColors.textSecondary),
                  onPressed: () => _store.deleteHypothesis(h.id),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

}

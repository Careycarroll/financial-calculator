part of 'hypothesis_journal_screen.dart';

String _shortRunId(String runId) =>
    runId.length > 10 ? runId.substring(0, 10) : runId;

String _compactVal(Object? v) {
  if (v == null) return '—';
  if (v is num) {
    if (v is int) return '$v';
    final abs = v.abs();
    if (abs >= 1000) return v.toStringAsFixed(1);
    if (abs >= 1) return v.toStringAsFixed(3);
    return v.toStringAsFixed(4);
  }
  final raw = ToolIoEnvelope.canonicalJsonEncode(v);
  return raw.length > 64 ? '${raw.substring(0, 61)}...' : raw;
}

String _formatDelta(double delta) {
  final sign = delta > 0 ? '+' : '';
  final abs = delta.abs();
  if (abs >= 1000) return '$sign${delta.toStringAsFixed(1)}';
  if (abs >= 1) return '$sign${delta.toStringAsFixed(3)}';
  return '$sign${delta.toStringAsFixed(4)}';
}


extension _HypothesisJournalRunsTabPart on _HypothesisJournalScreenState {
  void _jumpToRunInJournal(String runId) {
    final found = _runJournal.entries.any((e) => e.runId == runId);
    if (!found) {
      _showSnack('Run ${_shortRunId(runId)} is no longer in local Run Journal.',
          isError: true);
      return;
    }
    _rebuild(() {
      _activeTab = 4;
      _runToolFilter = null;
      _diffAfterRunId = runId;
    });
  }

  Widget _buildDraftLinkedRunsSection() {
    final availableRuns = _runJournal.entries;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Linked Model Runs',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
              ),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                minimumSize: const Size(0, 26),
              ),
              onPressed: availableRuns.isEmpty ? null : _pickLinkedRunDialog,
              icon: const Icon(Icons.add_link, size: 14),
              label: const Text('Attach Run', style: TextStyle(fontSize: 11)),
            ),
          ],
        ),
        if (_draftLinkedRunIds.isEmpty)
          Text(
            availableRuns.isEmpty
                ? 'Pin runs via any studio\'s JSON I/O → Export JSON → Pin Run.'
                : 'No runs attached yet.',
            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
          )
        else
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final rid in _draftLinkedRunIds)
                InputChip(
                  avatar: const Icon(Icons.push_pin_outlined, size: 13),
                  label: Text(
                    _shortRunId(rid),
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontFamily: 'monospace',
                    ),
                  ),
                  visualDensity: VisualDensity.compact,
                  onDeleted: () =>
                      _rebuild(() => _draftLinkedRunIds.remove(rid)),
                ),
            ],
          ),
      ],
    );
  }

  Future<void> _pickLinkedRunDialog() async {
    final entries = _runJournal.entries;
    final picked = await showDialog<RunJournalEntry>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Attach Pinned Run as Evidence'),
        content: SizedBox(
          width: 460,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 340),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: entries.length,
              itemBuilder: (_, i) {
                final e = entries[i];
                final already = _draftLinkedRunIds.contains(e.runId);
                return ListTile(
                  dense: true,
                  leading: Icon(
                    e.pinned ? Icons.push_pin : Icons.history,
                    size: 16,
                    color: e.pinned ? AppColors.accent : AppColors.textMuted,
                  ),
                  title: Text(
                    '${e.envelope.tool} · ${_shortRunId(e.runId)}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    e.note.isNotEmpty ? e.note : e.savedAt,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11),
                  ),
                  trailing: already
                      ? const Icon(Icons.check, size: 16)
                      : null,
                  onTap: () => Navigator.of(ctx).pop(e),
                );
              },
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    _rebuild(() {
      if (!_draftLinkedRunIds.contains(picked.runId)) {
        _draftLinkedRunIds.add(picked.runId);
      }
    });
  }

  Future<void> _editRunNoteDialog(RunJournalEntry entry) async {
    final ctrl = TextEditingController(text: entry.note);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit Note · ${_shortRunId(entry.runId)}'),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Thesis Note',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == null) return;
    await _runJournal.updateNote(entry.runId, saved);
  }

  Widget _buildRunsTab() {
    final allEntries = _runJournal.entries;
    final pinnedCount = allEntries.where((e) => e.pinned).length;
    final unpinnedCount = allEntries.length - pinnedCount;
    final tools = allEntries.map((e) => e.envelope.tool).toSet().toList()
      ..sort();
    final filtered = _runToolFilter == null
        ? allEntries
        : allEntries.where((e) => e.envelope.tool == _runToolFilter).toList();

    final beforeEntry = _diffBeforeRunId == null
        ? null
        : allEntries.where((e) => e.runId == _diffBeforeRunId).firstOrNull;
    final afterEntry = _diffAfterRunId == null
        ? null
        : allEntries.where((e) => e.runId == _diffAfterRunId).firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '$pinnedCount pinned · $unpinnedCount auto-logged',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
                if (tools.isNotEmpty)
                  DropdownButtonHideUnderline(
                    child: DropdownButton<String?>(
                      key: ValueKey('run_tool_filter_${_runToolFilter ?? 'all'}'),
                      value: tools.contains(_runToolFilter) ? _runToolFilter : null,
                      hint: const Text('All tools',
                          style: TextStyle(fontSize: 12)),
                      isDense: true,
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('All tools',
                              style: TextStyle(fontSize: 12)),
                        ),
                        for (final t in tools)
                          DropdownMenuItem<String?>(
                            value: t,
                            child: Text(t, style: const TextStyle(fontSize: 12)),
                          ),
                      ],
                      onChanged: (v) => _rebuild(() => _runToolFilter = v),
                    ),
                  ),
                FilterChip(
                  label: const Text('Auto-log runs',
                      style: TextStyle(fontSize: 11.5)),
                  selected: _runJournal.autoLogEnabled,
                  onSelected: (v) => _runJournal.setAutoLogEnabled(v),
                  visualDensity: VisualDensity.compact,
                ),
                Chip(
                  avatar: Icon(
                    Icons.storage_outlined,
                    size: 14,
                    color: _runJournal.isNearQuota
                        ? AppColors.warning
                        : AppColors.textMuted,
                  ),
                  label: Text(
                    '${RunJournalService.formatBytes(_runJournal.estimatedBytes)} / ${RunJournalService.formatBytes(RunJournalService.softQuotaBytes)}',
                    style: const TextStyle(fontSize: 11),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: unpinnedCount == 0
                      ? null
                      : () async {
                          await _runJournal.clearUnpinned();
                          _showSnack('Cleared unpinned runs.');
                        },
                  icon: const Icon(Icons.cleaning_services_outlined, size: 14),
                  label: const Text('Clear Unpinned',
                      style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ),
        ),
        if (_runJournal.lastPersistError != null ||
            _runJournal.isNearQuota ||
            _runJournal.skippedCorruptCount > 0) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: (_runJournal.lastPersistError != null
                      ? AppColors.negative
                      : AppColors.warning)
                  .withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: (_runJournal.lastPersistError != null
                        ? AppColors.negative
                        : AppColors.warning)
                    .withValues(alpha: 0.4),
              ),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 16,
                  color: _runJournal.lastPersistError != null
                      ? AppColors.negative
                      : AppColors.warning,
                ),
                Text(
                  _runJournal.lastPersistError ??
                      (_runJournal.skippedCorruptCount > 0
                          ? 'Skipped ${_runJournal.skippedCorruptCount} unreadable journal entry(ies) during load.'
                          : 'Run journal storage is above 50% of the 4 MB local budget. Consider clearing unpinned runs.'),
                  style: const TextStyle(fontSize: 12),
                ),
                if (_runJournal.lastPersistError != null)
                  TextButton(
                    onPressed: _runJournal.clearLastPersistError,
                    child: const Text('Dismiss'),
                  ),
                if (_runJournal.lastPersistError == null &&
                    _runJournal.skippedCorruptCount > 0)
                  TextButton(
                    onPressed: _runJournal.dismissCorruptWarning,
                    child: const Text('Dismiss'),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (allEntries.isEmpty)
          Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(Icons.push_pin_outlined,
                      size: 32, color: AppColors.textMuted),
                  SizedBox(height: 8),
                  Text(
                    'No runs saved yet',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Open any studio\'s ⋮ → JSON I/O → Export JSON tab and click Pin Run to snapshot inputs, outputs, warnings, and a thesis note for side-by-side diffing.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          )
        else ...[
          _buildRunDiffPanel(allEntries, beforeEntry, afterEntry),
          const SizedBox(height: 12),
          for (final entry in filtered) _buildRunCard(entry),
        ],
      ],
    );
  }

  Widget _buildRunDiffPanel(
    List<RunJournalEntry> entries,
    RunJournalEntry? before,
    RunJournalEntry? after,
  ) {
    Widget picker(
      String label,
      RunJournalEntry? selected,
      ValueChanged<String?> onChanged,
    ) {
      return Expanded(
        child: DropdownButtonFormField<String>(
          key: ValueKey('${label}_${selected?.runId ?? 'none'}'),
          initialValue: selected?.runId,
          isExpanded: true,
          isDense: true,
          decoration: InputDecoration(
            labelText: label,
            isDense: true,
            border: const OutlineInputBorder(),
          ),
          items: [
            for (final e in entries)
              DropdownMenuItem<String>(
                value: e.runId,
                child: Text(
                  '${e.envelope.tool} · ${_shortRunId(e.runId)}${e.note.isNotEmpty ? ' — ${e.note}' : ''}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
          ],
          onChanged: onChanged,
        ),
      );
    }

    Widget diffContent;
    final sanity = (before != null && after != null)
        ? CrossEngineSanity.compare([before.envelope, after.envelope])
        : null;
    final Widget? sanityCard = sanity == null
        ? null
        : Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: (sanity.passed ? AppColors.positive : AppColors.warning)
                  .withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: (sanity.passed ? AppColors.positive : AppColors.warning)
                    .withValues(alpha: 0.35),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(
                      sanity.passed
                          ? Icons.verified_outlined
                          : Icons.warning_amber_rounded,
                      size: 15,
                      color: sanity.passed
                          ? AppColors.positive
                          : AppColors.warning,
                    ),
                    Text(
                      sanity.comparisonsRun == 0
                          ? 'Cross-Engine Sanity: no overlapping metrics'
                          : sanity.passed
                              ? 'Cross-Engine Sanity: PASS (${sanity.comparisonsRun} checked)'
                              : 'Cross-Engine Sanity: ${sanity.discrepancies.length} mismatch(es) / ${sanity.comparisonsRun} checked',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: sanity.passed
                            ? AppColors.positive
                            : AppColors.warning,
                      ),
                    ),
                  ],
                ),
                for (final d in sanity.discrepancies)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '• ${d.metric}: ${d.toolA} ${d.valueA.toStringAsFixed(4)} vs ${d.toolB} ${d.valueB.toStringAsFixed(4)} (|Δ|=${d.absDiff.toStringAsFixed(4)} > ${d.tolerance})',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                for (final n in sanity.notes)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Note: $n',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          );

    if (before == null || after == null) {
      diffContent = Text(
        'Select two runs (Baseline A and Candidate B) or click Set A / Set B on any run card below to inspect numeric deltas and warning diffs.',
        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
      );
    } else if (before.envelope.tool != after.envelope.tool) {
      diffContent = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border:
                  Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded,
                    size: 16, color: AppColors.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Cannot diff different tools: "${before.envelope.tool}" vs "${after.envelope.tool}". Pick two runs from the same tool for field-level deltas; overlapping metrics are cross-checked below.',
                    style:
                        TextStyle(fontSize: 12, color: AppColors.warning),
                  ),
                ),
              ],
            ),
          ),
          ?sanityCard,
        ],
      );
    } else {
      final diff = RunDiff.compare(before.envelope, after.envelope);
      diffContent = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${diff.tool} · ${_shortRunId(before.runId)} → ${_shortRunId(after.runId)}',
                style: const TextStyle(
                  fontSize: 12,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w600,
                ),
              ),
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  diff.hasChanges
                      ? '${diff.inputChanges.length} input · ${diff.outputChanges.length} output · ${diff.warningsAdded.length + diff.warningsRemoved.length} warning'
                      : 'Identical runs',
                  style: TextStyle(
                    fontSize: 11,
                    color: diff.hasChanges
                        ? AppColors.accent
                        : AppColors.positive,
                  ),
                ),
              ),
            ],
          ),
          if (diff.warningsAdded.isNotEmpty ||
              diff.warningsRemoved.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final w in diff.warningsAdded)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('+warn: $w',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.warning)),
                  ),
                for (final w in diff.warningsRemoved)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('-warn: $w',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.positive)),
                  ),
              ],
            ),
          ],
          if (diff.inputChanges.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text('Input Changes',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            _buildDeltaTable(diff.inputChanges),
          ],
          if (diff.outputChanges.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text('Output Changes',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            _buildDeltaTable(diff.outputChanges),
          ],
          ?sanityCard,
        ],
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.compare_arrows,
                    size: 18, color: AppColors.accent),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Run Diff (Side-by-Side)',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
                if (before != null || after != null)
                  TextButton(
                    onPressed: () => _rebuild(() {
                      _diffBeforeRunId = null;
                      _diffAfterRunId = null;
                    }),
                    child: const Text('Clear', style: TextStyle(fontSize: 11.5)),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                picker('Baseline (A)', before,
                    (id) => _rebuild(() => _diffBeforeRunId = id)),
                const SizedBox(width: 10),
                picker('Candidate (B)', after,
                    (id) => _rebuild(() => _diffAfterRunId = id)),
              ],
            ),
            const SizedBox(height: 12),
            diffContent,
          ],
        ),
      ),
    );
  }

  Widget _buildDeltaTable(List<FieldDelta> changes) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 32,
        dataRowMinHeight: 30,
        dataRowMaxHeight: 40,
        columnSpacing: 20,
        columns: const [
          DataColumn(label: Text('Field', style: TextStyle(fontSize: 11.5))),
          DataColumn(label: Text('Before', style: TextStyle(fontSize: 11.5))),
          DataColumn(label: Text('After', style: TextStyle(fontSize: 11.5))),
          DataColumn(
            label: Text('Delta', style: TextStyle(fontSize: 11.5)),
            numeric: true,
          ),
        ],
        rows: [
          for (final d in changes)
            DataRow(
              cells: [
                DataCell(Text(d.key,
                    style: const TextStyle(
                        fontSize: 11.5, fontFamily: 'monospace'))),
                DataCell(Text(_compactVal(d.before),
                    style: const TextStyle(fontSize: 11.5))),
                DataCell(Text(_compactVal(d.after),
                    style: const TextStyle(fontSize: 11.5))),
                DataCell(Text(
                  d.numericDelta != null ? _formatDelta(d.numericDelta!) : 'changed',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: d.numericDelta == null
                        ? AppColors.textMuted
                        : d.numericDelta! >= 0
                            ? AppColors.positive
                            : AppColors.negative,
                  ),
                )),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildRunCard(RunJournalEntry entry) {
    final isA = _diffBeforeRunId == entry.runId;
    final isB = _diffAfterRunId == entry.runId;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  entry.pinned ? Icons.push_pin : Icons.history,
                  size: 16,
                  color: entry.pinned ? AppColors.accent : AppColors.textMuted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${entry.envelope.tool} · ${_shortRunId(entry.runId)}',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (entry.envelope.seed != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(
                      'seed ${entry.envelope.seed}',
                      style: TextStyle(
                          fontSize: 11, color: AppColors.textSecondary),
                    ),
                  ),
                if (entry.envelope.dataSnapshotId != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(
                      entry.envelope.dataSnapshotId!,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                Text(
                  entry.savedAt.length >= 10
                      ? entry.savedAt.substring(0, 10)
                      : entry.savedAt,
                  style: TextStyle(
                      fontSize: 11, color: AppColors.textMuted),
                ),
              ],
            ),
            if (entry.note.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(entry.note, style: const TextStyle(fontSize: 12)),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                ChoiceChip(
                  label: const Text('Set A', style: TextStyle(fontSize: 11)),
                  selected: isA,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => _rebuild(() => _diffBeforeRunId = entry.runId),
                ),
                ChoiceChip(
                  label: const Text('Set B', style: TextStyle(fontSize: 11)),
                  selected: isB,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => _rebuild(() => _diffAfterRunId = entry.runId),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  ),
                  onPressed: () {
                    _rebuild(() {
                      if (!_draftLinkedRunIds.contains(entry.runId)) {
                        _draftLinkedRunIds.add(entry.runId);
                      }
                      _activeTab = 1;
                    });
                    _showSnack('Run ${_shortRunId(entry.runId)} attached to New Thesis.');
                  },
                  icon: const Icon(Icons.add_link, size: 13),
                  label: const Text('Use as Evidence',
                      style: TextStyle(fontSize: 11)),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  ),
                  onPressed: () => _editRunNoteDialog(entry),
                  icon: const Icon(Icons.edit_note, size: 14),
                  label: const Text('Note', style: TextStyle(fontSize: 11)),
                ),
                if (!entry.pinned)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                    ),
                    onPressed: () =>
                        _runJournal.pinRun(entry.envelope, note: entry.note),
                    icon: const Icon(Icons.push_pin_outlined, size: 13),
                    label: const Text('Pin', style: TextStyle(fontSize: 11)),
                  ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  ),
                  onPressed: () async {
                    final token = entry.envelope.encodeCompactToken();
                    await Clipboard.setData(ClipboardData(text: token));
                    _showSnack('Copied compact token for ${_shortRunId(entry.runId)}.');
                  },
                  icon: const Icon(Icons.link, size: 13),
                  label: const Text('Token', style: TextStyle(fontSize: 11)),
                ),
                IconButton(
                  tooltip: 'Delete run',
                  visualDensity: VisualDensity.compact,
                  onPressed: () async {
                    await _runJournal.remove(entry.runId);
                    if (!mounted) return;
                    _rebuild(() {
                      if (_diffBeforeRunId == entry.runId) {
                        _diffBeforeRunId = null;
                      }
                      if (_diffAfterRunId == entry.runId) {
                        _diffAfterRunId = null;
                      }
                    });
                  },
                  icon: const Icon(Icons.delete_outline, size: 16),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

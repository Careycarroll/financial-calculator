part of 'hypothesis_journal_screen.dart';

extension _HypothesisJournalThesisTabPart on _HypothesisJournalScreenState {
  Widget _buildNewThesisTab() {
    final leftFields = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Log New Hypothesis',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
            TextButton(
              onPressed: _loadSampleThesis,
              child: const Text('Load Sample',
                  style: TextStyle(fontSize: 11.5)),
            ),
          ],
        ),
            const SizedBox(height: 8),
            TextField(
              controller: _asOfCtrl,
              decoration: const InputDecoration(
                labelText: 'As-Of Date (YYYY-MM-DD)',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _tickersCtrl,
                    decoration: InputDecoration(
                      labelText: 'Tickers',
                      isDense: true,
                      suffixIcon: IconButton(
                        tooltip: 'Browse tickers & saved portfolios',
                        icon: const Icon(Icons.manage_search, size: 18),
                        onPressed: _openMultiTickerPicker,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 96,
                  child: TextField(
                    controller: _benchmarkCtrl,
                    decoration: InputDecoration(
                      labelText: 'Bench',
                      isDense: true,
                      suffixIcon: IconButton(
                        tooltip: 'Pick benchmark ticker',
                        icon: const Icon(Icons.manage_search, size: 16),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: () =>
                            _openSingleTickerPicker(_benchmarkCtrl),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 108,
                  child: TextField(
                    controller: _counterfactualCtrl,
                    decoration: InputDecoration(
                      labelText: 'CF (opt)',
                      hintText: 'SGOV',
                      isDense: true,
                      suffixIcon: IconButton(
                        tooltip: 'Pick counterfactual ticker',
                        icon: const Icon(Icons.manage_search, size: 16),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: () =>
                            _openSingleTickerPicker(_counterfactualCtrl),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<HypothesisCategory>(
              initialValue: _category,
              isDense: true,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Category',
                isDense: true,
              ),
              items: [
                for (final c in HypothesisCategory.values)
                  DropdownMenuItem(
                    value: c,
                    child: Text(c.label, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) {
                if (v != null) _rebuild(() => _category = v);
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<HypothesisDirection>(
              initialValue: _direction,
              isDense: true,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Direction',
                isDense: true,
              ),
              items: [
                for (final d in HypothesisDirection.values)
                  DropdownMenuItem(
                    value: d,
                    child: Text(d.label, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) {
                if (v != null) _rebuild(() => _direction = v);
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _horizonDays,
                    isDense: true,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Horizon',
                      isDense: true,
                    ),
                    items: [
                      for (final h in MarketHypothesis.standardHorizons)
                        DropdownMenuItem(value: h, child: Text('${h}d')),
                    ],
                    onChanged: (v) {
                      if (v != null) _rebuild(() => _horizonDays = v);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<HypothesisDecision>(
                    initialValue: _decision,
                    isDense: true,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Decision',
                      isDense: true,
                    ),
                    items: [
                      for (final d in HypothesisDecision.values)
                        DropdownMenuItem(
                          value: d,
                          child: Text(d.label, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) _rebuild(() => _decision = v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  'Confidence: $_confidence / 5',
                  style: TextStyle(
                      fontSize: 12, color: AppColors.textSecondary),
                ),
                Expanded(
                  child: Slider(
                    value: _confidence.toDouble(),
                    min: 1,
                    max: 5,
                    divisions: 4,
                    onChanged: (v) =>
                        _rebuild(() => _confidence = v.round()),
                  ),
                ),
              ],
            ),
            TextField(
              controller: _summaryCtrl,
              decoration: const InputDecoration(
                labelText: 'Event Summary',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _reasoningCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Reasoning',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _invalidationCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Invalidation Rule',
                isDense: true,
              ),
            ),
          ],
        );

    final rightContext = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
            const Text(
              'Snapshot Data Points',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _dataLabelCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Metric',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 80,
                  child: TextField(
                    controller: _dataValueCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Value',
                      isDense: true,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Add data point',
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  onPressed: () {
                    final l = _dataLabelCtrl.text.trim();
                    final v = _dataValueCtrl.text.trim();
                    if (l.isEmpty || v.isEmpty) return;
                    _rebuild(() {
                      _draftDataPoints
                          .add(HypothesisDataPoint(label: l, value: v));
                      _dataLabelCtrl.clear();
                      _dataValueCtrl.clear();
                    });
                  },
                ),
              ],
            ),
            if (_draftDataPoints.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (int i = 0; i < _draftDataPoints.length; i++)
                    InputChip(
                      label: Text(
                        '${_draftDataPoints[i].label}: ${_draftDataPoints[i].value}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      onDeleted: () =>
                          _rebuild(() => _draftDataPoints.removeAt(i)),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _pullingContext
                  ? null
                  : () => _pullMacroAndNews(forceLiveNews: true),
              icon: _pullingContext
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_awesome_outlined, size: 15),
              label: Text(
                _pullingContext
                    ? 'Pulling Macro & News...'
                    : 'Auto-Pull Macro & News',
                style: const TextStyle(fontSize: 11.5),
              ),
            ),
            if (_draftMacro != null) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (_draftMacro!.vix != null)
                    Chip(
                      label: Text('VIX ${_draftMacro!.vix!.toStringAsFixed(1)}',
                          style: const TextStyle(fontSize: 10.5)),
                      visualDensity: VisualDensity.compact,
                    ),
                  if (_draftMacro!.spy1mPct != null)
                    Chip(
                      label: Text(
                          'SPY 1M ${(_draftMacro!.spy1mPct! * 100).toStringAsFixed(1)}%',
                          style: const TextStyle(fontSize: 10.5)),
                      visualDensity: VisualDensity.compact,
                    ),
                  if (_draftMacro!.spy3mPct != null)
                    Chip(
                      label: Text(
                          'SPY 3M ${(_draftMacro!.spy3mPct! * 100).toStringAsFixed(1)}%',
                          style: const TextStyle(fontSize: 10.5)),
                      visualDensity: VisualDensity.compact,
                    ),
                  if (_draftMacro!.treasury10yPct != null)
                    Chip(
                      label: Text(
                          '10Y ${(_draftMacro!.treasury10yPct! * 100).toStringAsFixed(2)}%',
                          style: const TextStyle(fontSize: 10.5)),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            const Text(
              'News & Articles (curate before saving)',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _articleTitleCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Add headline/note',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 84,
                  child: TextField(
                    controller: _articleUrlCtrl,
                    decoration: const InputDecoration(
                      hintText: 'URL (opt)',
                      isDense: true,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Add article',
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  onPressed: () {
                    final t = _articleTitleCtrl.text.trim();
                    if (t.isEmpty) return;
                    final u = _articleUrlCtrl.text.trim();
                    final ex = _articleExcerptCtrl.text.trim();
                    _rebuild(() {
                      _draftArticles.add(
                        HypothesisArticle(
                          title: t,
                          url: u.isEmpty ? null : u,
                          source: 'manual',
                          excerpt: ex.isEmpty ? null : ex,
                        ),
                      );
                      _articleTitleCtrl.clear();
                      _articleUrlCtrl.clear();
                      _articleExcerptCtrl.clear();
                    });
                  },
                ),
              ],
            ),
            const SizedBox(height: 4),
            TextField(
              controller: _articleExcerptCtrl,
              decoration: const InputDecoration(
                hintText: 'Key quote / excerpt (optional)',
                isDense: true,
              ),
            ),
            if (_draftArticles.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (int i = 0; i < _draftArticles.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _draftArticles[i].title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove irrelevant article',
                          icon: const Icon(Icons.close, size: 14),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () =>
                              _rebuild(() => _draftArticles.removeAt(i)),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 6),
            _buildDraftLinkedRunsSection(),
            const SizedBox(height: 6),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 6),
              title: const Text(
                'Sizing & Exit Rules (Optional)',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
              ),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _positionSizeCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Size (%)',
                          isDense: true,
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _expectedExcessCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Exp. Excess (%)',
                          isDense: true,
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                            signed: true, decimal: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _stopRuleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Stop / Exit Rule',
                    hintText: 'e.g. Exit at -10% rel drawdown',
                    isDense: true,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _saveHypothesis,
              icon: const Icon(Icons.lock_outline, size: 16),
              label: const Text('Save Immutable Thesis'),
            ),
          ],
        );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 900) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: leftFields),
                  const SizedBox(width: 24),
                  Expanded(child: rightContext),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                leftFields,
                const SizedBox(height: 16),
                rightContext,
              ],
            );
          },
        ),
      ),
    );
  }

}

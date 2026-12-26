import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../models/market_hypothesis.dart';
import '../../../../widgets/quick_log_hypothesis_dialog.dart';
import '../../data/market_db.dart';
import '../../data/spike_attribution_service.dart';
import 'window_research_sheet.dart';

class SpikeAttributionScreen extends StatefulWidget {
  final MarketDb db;
  final String? initialSymbol;

  const SpikeAttributionScreen({
    super.key,
    required this.db,
    this.initialSymbol,
  });

  @override
  State<SpikeAttributionScreen> createState() => _SpikeAttributionScreenState();
}

class _SpikeAttributionScreenState extends State<SpikeAttributionScreen> {
  static const _ranges = ['3M', '6M', '1Y', '3Y', 'MAX'];
  static const _zOptions = [2.0, 2.5, 3.0, 3.5];

  List<String> _tickers = [];
  String _symbol = 'SPY';
  String _range = '1Y';
  double _minZ = 2.5;
  bool _loading = true;
  SpikeSummary? _summary;
  List<SeriesPoint> _fullSeries = [];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final catalog = await widget.db.getTickersFast();
    final tickers = catalog
        .map((c) => c.id)
        .toList()
      ..sort();
    var chosen = widget.initialSymbol ?? 'SPY';
    if (!tickers.contains(chosen) && tickers.isNotEmpty) {
      chosen = tickers.first;
    }
    if (!mounted) return;
    setState(() {
      _tickers = tickers;
      _symbol = chosen;
    });
    await _run();
  }

  String? _startDateForRange(List<SeriesPoint> series) {
    if (_range == 'MAX') return null;
    final anchor = series.isNotEmpty
        ? (DateTime.tryParse(series.last.date) ?? DateTime.now().toUtc())
        : DateTime.now().toUtc();
    final days = switch (_range) {
      '3M' => 92,
      '6M' => 183,
      '1Y' => 365,
      '3Y' => 1095,
      _ => 365,
    };
    final d = anchor.subtract(Duration(days: days));
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  Future<void> _run() async {
    setState(() => _loading = true);
    final series = await widget.db.getSeries(_symbol, 'ticker');
    final summary = await SpikeAttributionService.detectSpikes(
      db: widget.db,
      symbol: _symbol,
      minZScore: _minZ,
      startDate: _startDateForRange(series),
    );
    if (!mounted) return;
    setState(() {
      _fullSeries = series;
      _summary = summary;
      _loading = false;
    });
  }

  Future<void> _openWindowResearch(SpikeEvent event) async {
    final idx = _fullSeries.indexWhere((p) => p.date == event.date);
    if (idx < 0) return;
    final from = (idx - 5).clamp(0, _fullSeries.length - 1);
    final to = (idx + 5).clamp(0, _fullSeries.length - 1);
    final windowPts = _fullSeries.sublist(from, to + 1);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF161B22),
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.85,
        child: WindowResearchSheet(
          db: widget.db,
          symbol: _symbol,
          windowPoints: windowPts,
        ),
      ),
    );
  }

  Future<void> _editNote(SpikeEvent event) async {
    var selectedTag =
        event.note?.tag ?? SpikeAttributionService.catalystTags.first;
    final ctrl = TextEditingController(text: event.note?.note ?? '');

    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF161B22),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final isUp = event.isUp;
          final color = isUp ? const Color(0xFF3FB950) : const Color(0xFFF85149);
          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              MediaQuery.viewInsetsOf(ctx).bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '${event.symbol}  •  ${event.date}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${isUp ? '+' : ''}${event.returnPct.toStringAsFixed(2)}% (${event.zScore.toStringAsFixed(1)}σ)',
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'Catalyst Tag',
                  style: TextStyle(fontSize: 12, color: Colors.white70),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: SpikeAttributionService.catalystTags.map((tag) {
                    final active = selectedTag == tag;
                    return ChoiceChip(
                      label: Text(tag, style: const TextStyle(fontSize: 12)),
                      selected: active,
                      onSelected: (_) => setSheetState(() => selectedTag = tag),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'What caused this move?',
                    hintText: 'e.g. CPI beat by 0.2%, guidance cut, earnings miss...',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    if (event.note != null)
                      TextButton.icon(
                        onPressed: () => Navigator.pop(ctx, 'delete'),
                        icon: const Icon(Icons.delete_outline,
                            size: 18, color: Color(0xFFF85149)),
                        label: const Text('Remove',
                            style: TextStyle(color: Color(0xFFF85149))),
                      ),
                    const Spacer(),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.pop(ctx, 'research'),
                      icon: const Icon(Icons.travel_explore, size: 17),
                      label: const Text('Window Research'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, 'save'),
                      child: const Text('Save'),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );

    if (action == 'save') {
      await widget.db.upsertSpikeNote(
        symbol: event.symbol,
        date: event.date,
        tag: selectedTag,
        note: ctrl.text,
      );
      await _run();
    } else if (action == 'delete') {
      await widget.db.deleteSpikeNote(event.symbol, event.date);
      await _run();
    } else if (action == 'research') {
      await _openWindowResearch(event);
    }
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    return Scaffold(
      body: Column(
        children: [
          _buildControls(),
          if (_loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (s == null || s.events.isEmpty)
            const Expanded(
              child: Center(
                child: Text(
                  'No spikes found for this threshold and date range.',
                  style: TextStyle(color: Colors.white60),
                ),
              ),
            )
          else ...[
            _buildKpiStrip(s),
            const Divider(height: 1, color: Colors.white12),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: s.events.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, i) => _buildEventCard(s.events[i]),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _pickTicker() async {
    final chosen = await showDialog<String>(
      context: context,
      builder: (_) => _TickerPickerDialog(
        tickers: _tickers,
        selected: _symbol,
      ),
    );
    if (chosen != null && chosen != _symbol) {
      setState(() => _symbol = chosen);
      await _run();
    }
  }

  Widget _buildControls() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: const BoxDecoration(
        color: Color(0xFF161B22),
        border: Border(bottom: BorderSide(color: Colors.white12)),
      ),
      child: Row(
        children: [
          const Text('Ticker:',
              style: TextStyle(fontSize: 12, color: Colors.white70)),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: _tickers.isEmpty ? null : _pickTicker,
            icon: const Icon(Icons.search, size: 16),
            label: Text(
              _symbol,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 6,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _ranges.map((r) {
                  final active = _range == r;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(r, style: const TextStyle(fontSize: 12)),
                      selected: active,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) {
                        setState(() => _range = r);
                        _run();
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          const SizedBox(width: 12),
          const Text('Min |z|:',
              style: TextStyle(fontSize: 12, color: Colors.white70)),
          const SizedBox(width: 6),
          DropdownButton<double>(
            value: _minZ,
            isDense: true,
            items: _zOptions
                .map((z) => DropdownMenuItem(
                    value: z, child: Text('${z.toStringAsFixed(1)}σ')))
                .toList(),
            onChanged: (v) {
              if (v == null) return;
              setState(() => _minZ = v);
              _run();
            },
          ),
          IconButton(
            tooltip: 'Log thesis to Hypothesis Journal',
            onPressed: () => showQuickLogHypothesisDialog(
              context,
              initialTickers: [_symbol],
              initialBenchmark: 'SPY',
              initialCategory: HypothesisCategory.macro,
              initialSummary: '$_symbol spike event hypothesis',
            ),
            icon: const Icon(Icons.menu_book_outlined, size: 18),
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _run,
            icon: const Icon(Icons.refresh, size: 18),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _buildKpiStrip(SpikeSummary s) {
    String fmtPct(double? v) =>
        v == null ? '—' : '${v >= 0 ? '+' : ''}${v.toStringAsFixed(1)}%';
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          _kpiTile('Spikes', '${s.events.length}',
              '${s.upCount}↑ / ${s.downCount}↓'),
          const SizedBox(width: 8),
          _kpiTile('Avg |Move|', '${s.avgAbsMovePct.toStringAsFixed(2)}%',
              '≥ ${_minZ.toStringAsFixed(1)}σ'),
          const SizedBox(width: 8),
          _kpiTile('T+5 after ↑', fmtPct(s.avgFwd5dAfterUp),
              'T+20: ${fmtPct(s.avgFwd20dAfterUp)}'),
          const SizedBox(width: 8),
          _kpiTile('T+5 after ↓', fmtPct(s.avgFwd5dAfterDown),
              'T+20: ${fmtPct(s.avgFwd20dAfterDown)}'),
        ],
      ),
    );
  }

  Widget _kpiTile(String label, String value, String sub) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF161B22),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: const TextStyle(fontSize: 11, color: Colors.white60)),
            const SizedBox(height: 2),
            Text(value,
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700)),
            Text(sub,
                style: const TextStyle(fontSize: 10, color: Colors.white54),
                overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  Widget _buildEventCard(SpikeEvent e) {
    final isUp = e.isUp;
    final color = isUp ? const Color(0xFF3FB950) : const Color(0xFFF85149);
    String fmtPct(double? v) =>
        v == null ? '—' : '${v >= 0 ? '+' : ''}${v.toStringAsFixed(2)}%';

    return InkWell(
      onTap: () => _editNote(e),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF161B22),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: e.note != null
                ? const Color(0xFF58A6FF).withValues(alpha: 0.45)
                : Colors.white12,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  e.date,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, fontSize: 14),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '${isUp ? '+' : ''}${e.returnPct.toStringAsFixed(2)}%',
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '${e.zScore.toStringAsFixed(1)}σ',
                  style: const TextStyle(fontSize: 12, color: Colors.white60),
                ),
                const Spacer(),
                Text(
                  '\$${e.prevClose.toStringAsFixed(2)} → \$${e.close.toStringAsFixed(2)}',
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Text(
                  'T+5: ${fmtPct(e.fwd5dPct)}   T+20: ${fmtPct(e.fwd20dPct)}',
                  style: const TextStyle(fontSize: 11, color: Colors.white60),
                ),
                const Spacer(),
                if (e.note != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF58A6FF).withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      e.note!.tag,
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xFF58A6FF),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                else
                  const Text(
                    'Tap to annotate',
                    style: TextStyle(fontSize: 11, color: Colors.white38),
                  ),
              ],
            ),
            if (e.note != null && e.note!.note.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                e.note!.note,
                style: const TextStyle(fontSize: 12, color: Colors.white70),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TickerPickerDialog extends StatefulWidget {
  final List<String> tickers;
  final String selected;

  const _TickerPickerDialog({
    required this.tickers,
    required this.selected,
  });

  @override
  State<_TickerPickerDialog> createState() => _TickerPickerDialogState();
}

class _TickerPickerDialogState extends State<_TickerPickerDialog> {
  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  int _activeIndex = 0;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _ensureVisible(int index) {
    if (!_scrollCtrl.hasClients) return;
    const itemHeight = 40.0;
    final targetTop = index * itemHeight;
    final viewTop = _scrollCtrl.offset;
    final viewBottom = viewTop + _scrollCtrl.position.viewportDimension;
    if (targetTop < viewTop) {
      _scrollCtrl.jumpTo(targetTop);
    } else if (targetTop + itemHeight > viewBottom) {
      _scrollCtrl.jumpTo(targetTop + itemHeight - _scrollCtrl.position.viewportDimension);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toUpperCase();
    final matches = q.isEmpty
        ? widget.tickers
        : widget.tickers.where((t) => t.toUpperCase().contains(q)).toList();
    final safeIndex =
        matches.isEmpty ? 0 : _activeIndex.clamp(0, matches.length - 1);

    void moveSelection(int delta) {
      if (matches.isEmpty) return;
      final next = (safeIndex + delta).clamp(0, matches.length - 1);
      setState(() => _activeIndex = next);
      _ensureVisible(next);
    }

    return AlertDialog(
      backgroundColor: const Color(0xFF161B22),
      titlePadding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      title: const Text(
        'Select Ticker',
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
      content: SizedBox(
        width: 340,
        height: 400,
        child: Focus(
          onKeyEvent: (_, event) {
            if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
              return KeyEventResult.ignored;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
              moveSelection(1);
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
              moveSelection(-1);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Column(
            children: [
              TextField(
                controller: _searchCtrl,
                autofocus: true,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  hintText: 'Search ticker (e.g. SPY, AAPL, SMH)...',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  suffixIcon: q.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear, size: 16),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _activeIndex = 0);
                          },
                        ),
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() => _activeIndex = 0),
                onSubmitted: (_) {
                  if (matches.isNotEmpty) {
                    Navigator.pop(context, matches[safeIndex]);
                  }
                },
              ),
              const SizedBox(height: 8),
              Expanded(
                child: matches.isEmpty
                    ? const Center(
                        child: Text(
                          'No matching tickers',
                          style: TextStyle(color: Colors.white54),
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollCtrl,
                        itemExtent: 40.0,
                        itemCount: matches.length,
                        itemBuilder: (_, i) {
                          final t = matches[i];
                          final isCurrent = t == widget.selected;
                          final isActive = i == safeIndex;
                          return ListTile(
                            dense: true,
                            selected: isActive || isCurrent,
                            selectedTileColor: isActive
                                ? const Color(0xFF58A6FF)
                                    .withValues(alpha: 0.24)
                                : const Color(0xFF58A6FF)
                                    .withValues(alpha: 0.10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6),
                            ),
                            title: Text(
                              t,
                              style: TextStyle(
                                fontWeight: (isActive || isCurrent)
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                            trailing: isCurrent
                                ? const Icon(Icons.check,
                                    size: 16, color: Color(0xFF58A6FF))
                                : null,
                            onTap: () => Navigator.pop(context, t),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

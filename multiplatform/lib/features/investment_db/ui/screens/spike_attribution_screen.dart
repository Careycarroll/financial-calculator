import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../models/market_hypothesis.dart';
import '../../../../services/hypothesis_store.dart';
import '../../../../widgets/quick_log_hypothesis_dialog.dart';
import '../../data/event_attribution_service.dart';
import '../../data/event_sync_service.dart';
import '../../data/market_db.dart';
import '../../data/spike_attribution_service.dart';
import 'window_research_sheet.dart';
import '../../../../theme/app_theme.dart';

enum _TimelineFilter {
  all('All'),
  spikes('Spikes'),
  volBursts('Vol Bursts'),
  drawdowns('Drawdowns'),
  earnings('Earnings / 8-K'),
  macro('Macro / FOMC'),
  notes('Notes / Theses');

  final String label;
  const _TimelineFilter(this.label);

  bool matches(TimelineEvent e) {
    switch (this) {
      case _TimelineFilter.all:
        return true;
      case _TimelineFilter.spikes:
        return e.kind == TimelineEventKind.spikeUp ||
            e.kind == TimelineEventKind.spikeDown;
      case _TimelineFilter.volBursts:
        return e.kind == TimelineEventKind.volBurst;
      case _TimelineFilter.drawdowns:
        return e.kind == TimelineEventKind.drawdownTrough;
      case _TimelineFilter.earnings:
        return e.kind == TimelineEventKind.earningsFiling ||
            e.kind == TimelineEventKind.secFiling;
      case _TimelineFilter.macro:
        return e.kind == TimelineEventKind.fomc ||
            e.kind == TimelineEventKind.macroRelease;
      case _TimelineFilter.notes:
        return e.kind == TimelineEventKind.userNote ||
            e.kind == TimelineEventKind.thesis;
    }
  }
}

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
  _TimelineFilter _filter = _TimelineFilter.all;
  bool _loading = true;
  bool _syncingEvents = false;
  SpikeSummary? _summary;
  List<SeriesPoint> _fullSeries = [];
  List<TimelineEvent> _timeline = const [];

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
    final startDate = _startDateForRange(series);
    final summary = await SpikeAttributionService.detectSpikes(
      db: widget.db,
      symbol: _symbol,
      minZScore: _minZ,
      startDate: startDate,
    );
    List<StoredMarketEvent> stored = const [];
    List<SpikeNote> notes = const [];
    try {
      stored = await widget.db.getMarketEvents(_symbol, includeMacro: true);
    } catch (_) {}
    try {
      notes = await widget.db.getSpikeNotes(_symbol);
    } catch (_) {}
    await HypothesisStore.instance.ensureLoaded();
    final symUpper = _symbol.toUpperCase();
    final theses = [
      for (final h in HypothesisStore.instance.hypotheses)
        if (h.affectedTickers.any((t) => t.toUpperCase() == symUpper))
          TimelineEvent(
            symbol: _symbol,
            date: h.asOfDate,
            kind: TimelineEventKind.thesis,
            title: '${h.decision.label}: ${h.eventSummary}',
            detail: h.invalidationNote,
            source: 'hypothesis_journal',
          ),
    ];
    final timeline = EventAttributionService.buildTimelineAndMatch(
      symbol: _symbol,
      series: series,
      storedEvents: stored,
      spikeNotes: notes,
      thesisEvents: theses,
      minSpikeZ: _minZ,
      startDate: startDate,
    );
    if (!mounted) return;
    setState(() {
      _fullSeries = series;
      _summary = summary;
      _timeline = timeline;
      _loading = false;
    });
  }

  Future<void> _syncEvents() async {
    if (_syncingEvents) return;
    setState(() => _syncingEvents = true);
    try {
      final res = await EventSyncService.syncForSymbol(
        db: widget.db,
        symbol: _symbol,
        force: true,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$_symbol: ${res.message}')),
      );
      setState(() => _syncingEvents = false);
      await _run();
    } catch (e) {
      if (!mounted) return;
      setState(() => _syncingEvents = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Event sync failed: $e')),
      );
    }
  }

  Future<void> _openWindowResearchForDate(String isoDate) async {
    final idx = _fullSeries.indexWhere((p) => p.date == isoDate);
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
                Text(
                  'Catalyst Tag',
                  style: TextStyle(fontSize: 12, color: AppColors.ink(0.72)),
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
    final visible = [
      for (final ev in _timeline)
        if (_filter.matches(ev)) ev,
    ];
    final spikeByDate = {
      if (s != null)
        for (final sp in s.events) sp.date: sp,
    };
    return Scaffold(
      body: Column(
        children: [
          _buildControls(),
          _buildFilterBar(),
          if (_loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (visible.isEmpty)
            Expanded(
              child: Center(
                child: Text(
                  _filter == _TimelineFilter.all
                      ? 'No spikes or events found for this range. Try Sync Events.'
                      : 'No ${_filter.label.toLowerCase()} events in this range.',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
            )
          else ...[
            if (s != null && s.events.isNotEmpty) _buildKpiStrip(s),
            Divider(height: 1, color: AppColors.borderSubtle),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: visible.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final ev = visible[i];
                  final spike = spikeByDate[ev.date];
                  if (spike != null &&
                      (ev.kind == TimelineEventKind.spikeUp ||
                          ev.kind == TimelineEventKind.spikeDown)) {
                    return _buildEventCard(
                      spike,
                      matchedCatalysts: ev.matchedCatalysts,
                    );
                  }
                  return _buildTimelineCard(ev);
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.bg,
        border: Border(bottom: BorderSide(color: AppColors.borderSubtle)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final f in _TimelineFilter.values)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(f.label, style: const TextStyle(fontSize: 11)),
                  selected: _filter == f,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() => _filter = f),
                ),
              ),
          ],
        ),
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
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.borderSubtle)),
      ),
      child: Row(
        children: [
          Text('Ticker:',
              style: TextStyle(fontSize: 12, color: AppColors.ink(0.72))),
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
          Text('Min |z|:',
              style: TextStyle(fontSize: 12, color: AppColors.ink(0.72))),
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
            tooltip: 'Sync SEC filings (8-K/10-Q/10-K) & FRED macro releases',
            onPressed: _syncingEvents ? null : _syncEvents,
            icon: _syncingEvents
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 1.8),
                  )
                : const Icon(Icons.sync, size: 18),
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
          border: Border.all(color: AppColors.borderSubtle),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
            const SizedBox(height: 2),
            Text(value,
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700)),
            Text(sub,
                style: TextStyle(fontSize: 10, color: AppColors.textSecondary),
                overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  Color _colorForKind(TimelineEventKind k) => switch (k) {
        TimelineEventKind.spikeUp => const Color(0xFF3FB950),
        TimelineEventKind.spikeDown => const Color(0xFFF85149),
        TimelineEventKind.volBurst => const Color(0xFFF59E0B),
        TimelineEventKind.drawdownTrough => const Color(0xFFFB7185),
        TimelineEventKind.earningsFiling => const Color(0xFFA855F7),
        TimelineEventKind.secFiling => const Color(0xFF8B949E),
        TimelineEventKind.fomc => const Color(0xFF58A6FF),
        TimelineEventKind.macroRelease => const Color(0xFF38BDF8),
        TimelineEventKind.userNote => const Color(0xFF79C0FF),
        TimelineEventKind.thesis => const Color(0xFFFBBF24),
      };

  Widget _buildTimelineCard(TimelineEvent ev) {
    final color = _colorForKind(ev.kind);
    String fmtPct(double? v) =>
        v == null ? '—' : '${v >= 0 ? '+' : ''}${v.toStringAsFixed(2)}%';
    return InkWell(
      onTap: () => _openWindowResearchForDate(ev.date),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF161B22),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  ev.date,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    ev.kind.label,
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                    ),
                  ),
                ),
                Text(
                  ev.source,
                  style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              ev.title,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            if (ev.detail.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                ev.detail,
                style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            if (ev.fwd5dPct != null || ev.fwd20dPct != null) ...[
              const SizedBox(height: 6),
              Text(
                'T+5: ${fmtPct(ev.fwd5dPct)}   T+20: ${fmtPct(ev.fwd20dPct)}',
                style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
              ),
            ],
            if (ev.matchedCatalysts.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final c in ev.matchedCatalysts.take(4))
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: _colorForKind(c.kind).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '±2d · ${c.kind.label}: ${c.title}',
                        style: TextStyle(
                          fontSize: 10,
                          color: _colorForKind(c.kind),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEventCard(
    SpikeEvent e, {
    List<TimelineEvent> matchedCatalysts = const [],
  }) {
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
                : AppColors.borderSubtle,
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
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                const Spacer(),
                Text(
                  '\$${e.prevClose.toStringAsFixed(2)} → \$${e.close.toStringAsFixed(2)}',
                  style: TextStyle(fontSize: 12, color: AppColors.ink(0.72)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Text(
                  'T+5: ${fmtPct(e.fwd5dPct)}   T+20: ${fmtPct(e.fwd20dPct)}',
                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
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
                  Text(
                    'Tap to annotate',
                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
              ],
            ),
            if (e.note != null && e.note!.note.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                e.note!.note,
                style: TextStyle(fontSize: 12, color: AppColors.ink(0.72)),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            if (matchedCatalysts.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final c in matchedCatalysts.take(4))
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: _colorForKind(c.kind).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '±2d · ${c.kind.label}: ${c.title}',
                        style: TextStyle(
                          fontSize: 10,
                          color: _colorForKind(c.kind),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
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
                    ? Center(
                        child: Text(
                          'No matching tickers',
                          style: TextStyle(color: AppColors.textSecondary),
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

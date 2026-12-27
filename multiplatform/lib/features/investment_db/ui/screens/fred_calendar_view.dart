import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/api_keys.dart';
import '../../data/fred_calendar_service.dart';
import '../../data/fred_release_categories.dart';
import '../../data/market_db.dart';
import '../../../../theme/app_theme.dart';

class FredCalendarView extends StatefulWidget {
  final MarketDb db;
  const FredCalendarView({super.key, required this.db});

  @override
  State<FredCalendarView> createState() => _FredCalendarViewState();
}

class _FredCalendarViewState extends State<FredCalendarView> {
  List<FredReleaseEvent> _events = [];
  String _query = '';
  String _categoryFilter = 'All';
  bool _loading = false;
  String? _error;
  bool _monthView = true;
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month, 1);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      var key = await ApiKeys.getFredKey();
      if (key.isEmpty) {
        key = await widget.db.loadFredKey();
      }
      final events = await FredCalendarService.fetchUpcoming(apiKey: key, daysAhead: 180);
      if (!mounted) return;
      setState(() {
        _events = events;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _openRelease(FredReleaseEvent e) async {
    final uri = Uri.parse('https://fred.stlouisfed.org/release?rid=${e.releaseId}');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  String _fmtDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final categories = <String>{'All'};
    for (final e in _events) {
      final c = fredReleaseCategories[e.releaseId];
      if (c != null && c.isNotEmpty) categories.add(c);
    }
    final catList = categories.toList()..sort();
    catList.remove('All');
    catList.insert(0, 'All');

    final filtered = _events.where((e) {
      final cat = fredReleaseCategories[e.releaseId] ?? 'Other';
      if (_categoryFilter != 'All' && cat != _categoryFilter) return false;
      return q.isEmpty ||
          e.releaseName.toLowerCase().contains(q) ||
          e.date.contains(q) ||
          cat.toLowerCase().contains(q);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('Month'),
                selected: _monthView,
                onSelected: (_) => setState(() => _monthView = true),
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('List'),
                selected: !_monthView,
                onSelected: (_) => setState(() => _monthView = false),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Filter releases...',
                    isDense: true,
                    prefixIcon: const Icon(Icons.search, size: 18),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Refresh Calendar',
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh, size: 20),
              ),
            ],
          ),
        ),
        if (catList.length > 1)
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final c in catList)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(c, style: const TextStyle(fontSize: 11)),
                      selected: _categoryFilter == c,
                      onSelected: (_) => setState(() => _categoryFilter = c),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 4),
        Expanded(
          child: _loading
              ? const Center(child: LinearProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                        ),
                      ),
                    )
                  : _monthView
                      ? _buildMonthGrid(filtered)
                      : _buildList(filtered),
        ),
      ],
    );
  }

  Widget _buildList(List<FredReleaseEvent> filtered) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Color(0xFF21262D))),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 96,
                child: Text(
                  'DATE',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                ),
              ),
              Expanded(
                child: Text(
                  'RELEASE',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                ),
              ),
              SizedBox(
                width: 96,
                child: Text(
                  'CATEGORY',
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Text('No upcoming releases found', style: TextStyle(color: AppColors.textSecondary)),
                )
              : ListView.builder(
                  itemCount: filtered.length,
                  itemBuilder: (_, i) {
                    final e = filtered[i];
                    return InkWell(
                      onTap: () => _openRelease(e),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: const BoxDecoration(
                          border: Border(bottom: BorderSide(color: Color(0xFF1A1F26))),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 96,
                              child: Text(
                                e.date,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF56D4DD),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                e.releaseName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                            SizedBox(
                              width: 96,
                              child: Text(
                                fredReleaseCategories[e.releaseId] ?? '#${e.releaseId}',
                                textAlign: TextAlign.right,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 10.5, color: AppColors.textSecondary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildMonthGrid(List<FredReleaseEvent> filtered) {
    final byDate = <String, List<FredReleaseEvent>>{};
    for (final e in filtered) {
      byDate.putIfAbsent(e.date, () => []).add(e);
    }
    const monthNames = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    final first = DateTime(_month.year, _month.month, 1);
    final last = DateTime(_month.year, _month.month + 1, 0);
    // Start on Monday of the week containing the 1st
    final start = first.subtract(Duration(days: first.weekday - 1));
    final weeks = <List<DateTime>>[];
    var cursor = start;
    while (cursor.isBefore(last) || cursor.isAtSameMomentAs(last) || weeks.isEmpty) {
      final week = List.generate(7, (i) => cursor.add(Duration(days: i)));
      weeks.add(week);
      cursor = cursor.add(const Duration(days: 7));
    }
    final todayStr = _fmtDate(DateTime.now());

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1, 1)),
              ),
              Expanded(
                child: Text(
                  '${monthNames[_month.month - 1]} ${_month.year}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                onPressed: () => setState(() => _month = DateTime(_month.year, _month.month + 1, 1)),
              ),
            ],
          ),
        ),
        // Header: Mon..Fri + grouped Sat/Sun
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Color(0xFF21262D))),
          ),
          child: Row(
            children: [
              Expanded(flex: 2, child: Text('MON', textAlign: TextAlign.center, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary))),
              Expanded(flex: 2, child: Text('TUE', textAlign: TextAlign.center, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary))),
              Expanded(flex: 2, child: Text('WED', textAlign: TextAlign.center, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary))),
              Expanded(flex: 2, child: Text('THU', textAlign: TextAlign.center, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary))),
              Expanded(flex: 2, child: Text('FRI', textAlign: TextAlign.center, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary))),
              Expanded(flex: 2, child: Text('SAT / SUN', textAlign: TextAlign.center, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textMuted))),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: weeks.length,
            itemBuilder: (_, wi) {
              final w = weeks[wi];
              final sat = w[5];
              final sun = w[6];
              final weekendEvents = <FredReleaseEvent>[
                ...(byDate[_fmtDate(sat)] ?? <FredReleaseEvent>[]),
                ...(byDate[_fmtDate(sun)] ?? <FredReleaseEvent>[]),
              ];
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (int di = 0; di < 5; di++)
                      Expanded(
                        flex: 2,
                        child: _dayCell(
                          date: w[di],
                          inMonth: w[di].month == _month.month,
                          isToday: _fmtDate(w[di]) == todayStr,
                          events: byDate[_fmtDate(w[di])] ?? const [],
                          isWeekend: false,
                        ),
                      ),
                    Expanded(
                      flex: 2,
                      child: _weekendCell(
                        sat: sat,
                        sun: sun,
                        inMonth: sat.month == _month.month || sun.month == _month.month,
                        events: weekendEvents,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _dayCell({
    required DateTime date,
    required bool inMonth,
    required bool isToday,
    required List<FredReleaseEvent> events,
    required bool isWeekend,
  }) {
    return Container(
      constraints: const BoxConstraints(minHeight: 72),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isToday
            ? const Color(0xFF1F6FEB).withValues(alpha: 0.12)
            : (isWeekend ? const Color(0xFF1B2028) : const Color(0xFF0F1117)),
        border: Border.all(
          color: isToday ? const Color(0xFF58A6FF) : const Color(0xFF1A1F26),
          width: isToday ? 1.0 : 0.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${date.day}',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: inMonth ? (isToday ? const Color(0xFF58A6FF) : AppColors.ink(0.72)) : AppColors.hairline,
            ),
          ),
          const SizedBox(height: 2),
          for (final e in events.take(3))
            GestureDetector(
              onTap: () => _openRelease(e),
              child: Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 2),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF56D4DD).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(
                  e.releaseName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 9.5, color: Color(0xFF56D4DD)),
                ),
              ),
            ),
          if (events.length > 3)
            Text(
              '+${events.length - 3} more',
              style: TextStyle(fontSize: 9, color: AppColors.textSecondary),
            ),
        ],
      ),
    );
  }

  Widget _weekendCell({
    required DateTime sat,
    required DateTime sun,
    required bool inMonth,
    required List<FredReleaseEvent> events,
  }) {
    return Container(
      constraints: const BoxConstraints(minHeight: 72),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF1A2029),
        border: Border.all(color: const Color(0xFF21262D), width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${sat.day} / ${sun.day}',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: inMonth ? AppColors.textMuted : AppColors.hairline,
            ),
          ),
          const SizedBox(height: 2),
          for (final e in events.take(2))
            GestureDetector(
              onTap: () => _openRelease(e),
              child: Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 2),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF56D4DD).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(
                  e.releaseName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 9.5, color: Color(0xFF56D4DD)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

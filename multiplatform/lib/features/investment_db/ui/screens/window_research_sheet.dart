import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/market_db.dart';
import '../../../../theme/app_theme.dart';

class WindowResearchSheet extends StatefulWidget {
  final MarketDb db;
  final String symbol;
  final List<SeriesPoint> windowPoints;

  const WindowResearchSheet({
    super.key,
    required this.db,
    required this.symbol,
    required this.windowPoints,
  });

  @override
  State<WindowResearchSheet> createState() => _WindowResearchSheetState();
}

class _MacroShift {
  final String id;
  final String label;
  final double startVal;
  final double endVal;
  double get delta => endVal - startVal;

  const _MacroShift({
    required this.id,
    required this.label,
    required this.startVal,
    required this.endVal,
  });
}

class _WindowResearchSheetState extends State<WindowResearchSheet> {
  bool _loading = true;
  double? _spyRetPct;
  List<_MacroShift> _macro = [];
  List<({String title, String pubDate, String link})> _headlines = [];

  String get _startDate => widget.windowPoints.first.date;
  String get _endDate => widget.windowPoints.last.date;

  static const _etfQueryHints = <String, String>{
    'DXJ': 'Japan stocks Nikkei yen',
    'EFA': 'international stocks Europe Japan',
    'GLDM': 'gold price',
    'GLD': 'gold price',
    'COPX': 'copper mining',
    'CPER': 'copper price',
    'SMH': 'semiconductor stocks Nvidia',
    'SHLD': 'defense aerospace stocks',
    'XLE': 'oil energy stocks',
    'XLU': 'utility stocks interest rates',
    'XLI': 'industrial stocks manufacturing',
    'IGV': 'software stocks tech',
    'QUAL': 'US quality stocks',
    'DBMF': 'managed futures CTA',
    'SGOV': 'Treasury yields Fed',
    'BIL': 'Treasury bills Fed',
    'SPY': 'S&P 500 stock market',
  };

  String get _searchTopic => _etfQueryHints[widget.symbol] ?? widget.symbol;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = widget.db.rawDb;
    double? spyRet;
    if (widget.symbol != 'SPY') {
      final sRows = await db.rawQuery(
        '''
        SELECT date, adj_close FROM daily_prices
        WHERE symbol = 'SPY' AND date >= ? AND date <= ? AND adj_close IS NOT NULL
        ORDER BY date ASC
        ''',
        [_startDate, _endDate],
      );
      if (sRows.length >= 2) {
        final v1 = (sRows.first['adj_close'] as num).toDouble();
        final v2 = (sRows.last['adj_close'] as num).toDouble();
        if (v1 > 0) spyRet = ((v2 / v1) - 1.0) * 100.0;
      }
    }

    const seriesMeta = [
      ('DGS10', '10Y Treasury Yield'),
      ('DFII10', '10Y Real Yield'),
      ('T10Y2Y', '10Y-2Y Curve'),
      ('BAMLH0A0HYM2', 'HY Credit Spread'),
      ('DTWEXBGS', 'US Dollar Index'),
      ('NFCI', 'Financial Cond.'),
      ('FEDFUNDS', 'Fed Funds Rate'),
    ];
    final shifts = <_MacroShift>[];
    for (final (sid, label) in seriesMeta) {
      final a = await db.rawQuery(
        'SELECT value FROM fred_observations WHERE series_id = ? AND date <= ? ORDER BY date DESC LIMIT 1',
        [sid, _startDate],
      );
      final b = await db.rawQuery(
        'SELECT value FROM fred_observations WHERE series_id = ? AND date <= ? ORDER BY date DESC LIMIT 1',
        [sid, _endDate],
      );
      if (a.isNotEmpty && b.isNotEmpty) {
        shifts.add(_MacroShift(
          id: sid,
          label: label,
          startVal: (a.first['value'] as num).toDouble(),
          endVal: (b.first['value'] as num).toDouble(),
        ));
      }
    }
    final headlines = <({String title, String pubDate, String link})>[];
    try {
      final q = Uri.encodeComponent('$_searchTopic after:$_startDate before:$_endDate');
      final rssUri = Uri.parse('https://news.google.com/rss/search?q=$q&hl=en-US&gl=US&ceid=US:en');
      final resp = await http.get(rssUri).timeout(const Duration(seconds: 12));
      if (resp.statusCode == 200) {
        final itemReg = RegExp(r'<item>(.*?)</item>', dotAll: true);
        final titleReg = RegExp(r'<title>(.*?)</title>', dotAll: true);
        final linkReg = RegExp(r'<link>(.*?)</link>', dotAll: true);
        final dateReg = RegExp(r'<pubDate>(.*?)</pubDate>', dotAll: true);
        for (final m in itemReg.allMatches(resp.body).take(12)) {
          final block = m.group(1) ?? '';
          final t = titleReg.firstMatch(block)?.group(1)?.replaceAll('&amp;', '&').replaceAll('&#39;', "'").replaceAll('&quot;', '"') ?? '';
          final l = linkReg.firstMatch(block)?.group(1) ?? '';
          final d = dateReg.firstMatch(block)?.group(1) ?? '';
          if (t.isNotEmpty && l.isNotEmpty) {
            headlines.add((title: t, pubDate: d, link: l));
          }
        }
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _spyRetPct = spyRet;
      _macro = shifts;
      _headlines = headlines;
      _loading = false;
    });
  }

  double? _annualizedVol() {
    final pts = widget.windowPoints;
    if (pts.length < 10) return null;
    final rets = <double>[];
    for (int i = 1; i < pts.length; i++) {
      final p = pts[i - 1].value;
      if (p > 0) rets.add((pts[i].value / p) - 1.0);
    }
    if (rets.length < 5) return null;
    final mean = rets.reduce((a, b) => a + b) / rets.length;
    double sumSq = 0;
    for (final r in rets) {
      final d = r - mean;
      sumSq += d * d;
    }
    return math.sqrt(sumSq / (rets.length - 1)) * math.sqrt(252) * 100.0;
  }

  double _maxDrawdown() {
    double peak = widget.windowPoints.first.value;
    double maxDd = 0;
    for (final pt in widget.windowPoints) {
      if (pt.value > peak) peak = pt.value;
      if (peak > 0) {
        final dd = ((pt.value / peak) - 1.0) * 100.0;
        if (dd < maxDd) maxDd = dd;
      }
    }
    return maxDd;
  }

  @override
  Widget build(BuildContext context) {
    final pts = widget.windowPoints;
    final startV = pts.first.value;
    final endV = pts.last.value;
    final retPct = startV > 0 ? ((endV / startV) - 1.0) * 100.0 : 0.0;
    final vol = _annualizedVol();
    final maxDd = _maxDrawdown();
    final retColor = retPct >= 0 ? const Color(0xFF3FB950) : const Color(0xFFF85149);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): () =>
            Navigator.of(context).maybePop(),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
      appBar: AppBar(
        title: Text('${widget.symbol} • Window Research'),
        actions: [
          TextButton.icon(
            onPressed: () {
              String toUsDate(String iso) {
                final parts = iso.split('-');
                return parts.length == 3 ? '${parts[1]}/${parts[2]}/${parts[0]}' : iso;
              }
              final q = Uri.encodeComponent(_searchTopic);
              final tbs = 'cdr:1,cd_min:${toUsDate(_startDate)},cd_max:${toUsDate(_endDate)}';
              launchUrl(
                Uri.parse('https://www.google.com/search?q=$q&tbs=$tbs'),
                mode: LaunchMode.externalApplication,
              );
            },
            icon: const Icon(Icons.newspaper, size: 16),
            label: const Text('News in Window'),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: LinearProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.98),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(
                      '$_startDate  →  $_endDate  (${pts.length} trading days)',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFFE3B341)),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        _box('Window Return', '${retPct >= 0 ? "+" : ""}${retPct.toStringAsFixed(2)}%', color: retColor),
                        if (_spyRetPct != null) ...[
                          _box(
                            'SPY Return',
                            '${_spyRetPct! >= 0 ? "+" : ""}${_spyRetPct!.toStringAsFixed(2)}%',
                            color: _spyRetPct! >= 0 ? const Color(0xFF3FB950) : const Color(0xFFF85149),
                          ),
                          _box(
                            'Alpha vs SPY',
                            '${(retPct - _spyRetPct!) >= 0 ? "+" : ""}${(retPct - _spyRetPct!).toStringAsFixed(2)}%',
                            color: (retPct - _spyRetPct!) >= 0 ? const Color(0xFF3FB950) : const Color(0xFFF85149),
                          ),
                        ],
                        _box('Ann. Vol', vol != null ? '${vol.toStringAsFixed(1)}%' : '—'),
                        _box('Max Drawdown', '${maxDd.toStringAsFixed(2)}%', color: const Color(0xFFF85149)),
                      ],
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'Macro Regime Shift (FRED Local DB)',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF58A6FF)),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: const BoxDecoration(
                        border: Border(bottom: BorderSide(color: Color(0xFF21262D))),
                      ),
                      child: Row(
                        children: [
                          Expanded(flex: 3, child: Text('INDICATOR', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary))),
                          Expanded(child: Text('START', textAlign: TextAlign.right, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary))),
                          Expanded(child: Text('END', textAlign: TextAlign.right, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary))),
                          SizedBox(width: 84, child: Text('CHANGE', textAlign: TextAlign.right, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary))),
                        ],
                      ),
                    ),
                    for (final m in _macro)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: const BoxDecoration(
                          border: Border(bottom: BorderSide(color: Color(0xFF1A1F26))),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(m.label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                                  Text(m.id, style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
                                ],
                              ),
                            ),
                            Expanded(child: Text(m.startVal.toStringAsFixed(2), textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: AppColors.ink(0.72)))),
                            Expanded(child: Text(m.endVal.toStringAsFixed(2), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                            SizedBox(
                              width: 84,
                              child: Text(
                                '${m.delta >= 0 ? "+" : ""}${m.delta.toStringAsFixed(2)}',
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: m.delta > 0 ? const Color(0xFFE3B341) : (m.delta < 0 ? const Color(0xFF56D4DD) : AppColors.textSecondary),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 20),
                    const Text(
                      'Headlines in Window (Google News RSS)',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF58A6FF)),
                    ),
                    const SizedBox(height: 8),
                    if (_headlines.isEmpty)
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Text(
                          'No archived RSS headlines returned for this window. Try "News in Window" above.',
                          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      )
                    else
                      for (final h in _headlines)
                        InkWell(
                          onTap: () => launchUrl(Uri.parse(h.link), mode: LaunchMode.externalApplication),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: const BoxDecoration(
                              border: Border(bottom: BorderSide(color: Color(0xFF1A1F26))),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(h.title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500)),
                                      if (h.pubDate.isNotEmpty)
                                        Text(h.pubDate, style: TextStyle(fontSize: 10.5, color: AppColors.textMuted)),
                                    ],
                                  ),
                                ),
                                Icon(Icons.open_in_new, size: 15, color: AppColors.textMuted),
                              ],
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ),
        ),
      ),
    );
  }

  Widget _box(String label, String val, {Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        border: Border.all(color: const Color(0xFF21262D)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 10.5, color: AppColors.textSecondary)),
          const SizedBox(height: 2),
          Text(val, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color ?? AppColors.textPrimary)),
        ],
      ),
    );
  }
}

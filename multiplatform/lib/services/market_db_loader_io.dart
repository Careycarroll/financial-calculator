import '../engine/factor_engine.dart';
import '../engine/hypothesis_evaluation_engine.dart';
import '../engine/monthly_return_aggregator.dart';
import '../features/investment_db/data/market_db.dart';
import '../models/market_hypothesis.dart';
import '../models/series_provenance.dart';
import 'diagnostics_log.dart';

MarketDb? _sharedDb;
List<String>? _cachedSymbols;

/// Clears cached Market DB ticker lists and optionally closes the shared DB
/// handle so newly created databases or synced tickers appear immediately.
Future<void> invalidateMarketDbCache({bool closeDb = false}) async {
  _cachedSymbols = null;
  if (closeDb && _sharedDb != null) {
    final old = _sharedDb!;
    _sharedDb = null;
    try {
      await old.rawDb.close();
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'MarketDbLoader',
        'Failed to close cached Market DB handle',
        e,
        isError: false,
      );
    }
  }
}

Future<MarketDb?> _getDb() async {
  if (_sharedDb != null && _sharedDb!.isOpen) return _sharedDb;
  final db = MarketDb();
  final ok = await db.openAuto();
  if (ok) {
    _sharedDb = db;
    return db;
  }
  return null;
}

Future<List<String>> listMarketDbTickers() async {
  if (_cachedSymbols != null) return _cachedSymbols!;
  final db = await _getDb();
  if (db == null) return const [];
  final rows = await db.getTickersFast();
  _cachedSymbols = rows.map((r) => r.id.toUpperCase()).toList()..sort();
  return _cachedSymbols!;
}

Future<FactorFund?> loadMarketDbTicker(
  String symbol, {
  String? asOfDate,
  bool includePartialTrailingMonth = false,
  DateTime? referenceNowUtc,
}) async {
  final db = await _getDb();
  if (db == null) return null;
  return loadMarketDbTickerFromDb(
    db,
    symbol,
    asOfDate: asOfDate,
    includePartialTrailingMonth: includePartialTrailingMonth,
    referenceNowUtc: referenceNowUtc,
  );
}

/// Loads a monthly [FactorFund] directly from an open [MarketDb] instance using
/// the shared partial-month guard and provenance note formatter.
Future<FactorFund?> loadMarketDbTickerFromDb(
  MarketDb db,
  String symbol, {
  String? asOfDate,
  bool includePartialTrailingMonth = false,
  DateTime? referenceNowUtc,
}) async {
  final sym = symbol.trim().toUpperCase();
  final cutoff = normalizeAsOfDailyCutoff(asOfDate);
  final meta = await db.getSeriesWithMeta(sym, 'ticker', asOfDate: cutoff);
  final pts = meta.points;
  if (pts.length < 2) return null;

  final agg = aggregateDailyToMonthlyReturns(
    pts.map((p) => (date: p.date, value: p.value)),
    asOfDate: asOfDate,
    includePartialTrailingMonth: includePartialTrailingMonth,
    referenceNowUtc: referenceNowUtc,
  );
  final returns = agg.returns;
  if (returns.isEmpty) return null;

  final note = buildMarketDbProvenanceNote(
    source: meta.source,
    adjFallbackCount: meta.adjFallbackCount,
    aggregation: agg,
  );

  return FactorFund(
    ticker: sym,
    name: '$sym (Market DB)',
    returns: returns,
    provenance: SeriesProvenance(
      source: meta.source,
      adjustmentType: PriceAdjustmentType.totalReturnAdj,
      asOfDate: normalizeAsOfYm(asOfDate),
      firstDate: returns.first.date,
      lastDate: returns.last.date,
      fetchedAt: meta.maxUpdatedAt,
      observationCount: returns.length,
      hasAdjustmentFallback: meta.hasAdjFallback,
      vintageStatus: DataVintageStatus.latestRevised,
      note: note,
    ),
  );
}

Future<List<DailyPricePoint>> loadMarketDbDailySeries(
  String symbol, {
  String? asOfDate,
}) async {
  final db = await _getDb();
  if (db == null) return const [];
  final sym = symbol.trim().toUpperCase();
  final cutoff = normalizeAsOfDailyCutoff(asOfDate);
  final pts = await db.getSeries(sym, 'ticker', asOfDate: cutoff);
  if (pts.isEmpty) return const [];
  final out = <DailyPricePoint>[
    for (final p in pts)
      if (p.date.length >= 10 && p.value > 0)
        DailyPricePoint(date: p.date.substring(0, 10), adjClose: p.value),
  ]..sort((a, b) => a.date.compareTo(b.date));
  return out;
}

double? _latestOnOrBefore(List<SeriesPoint> pts, String asOfDate) {
  double? val;
  for (final p in pts) {
    final d = p.date.length >= 10 ? p.date.substring(0, 10) : p.date;
    if (d.compareTo(asOfDate) <= 0) {
      val = p.value;
    } else {
      break;
    }
  }
  return val;
}

Future<HypothesisMacroContext?> loadMarketDbMacroSnapshot(
  String asOfDate,
) async {
  final db = await _getDb();
  if (db == null) return null;
  final anchor = asOfDate.length >= 10 ? asOfDate.substring(0, 10) : asOfDate;

  final vixPts = await db.getSeries('^VIX', 'ticker');
  final vix = _latestOnOrBefore(vixPts, anchor) ??
      _latestOnOrBefore(await db.getSeries('VIXCLS', 'fred'), anchor);

  final dgs10 = _latestOnOrBefore(await db.getSeries('DGS10', 'fred'), anchor);

  double? spy1m;
  double? spy3m;
  final spyPts = await db.getSeries('SPY', 'ticker');
  if (spyPts.isNotEmpty) {
    final filtered = [
      for (final p in spyPts)
        if (p.value > 0 &&
            (p.date.length >= 10 ? p.date.substring(0, 10) : p.date)
                    .compareTo(anchor) <=
                0)
          p.value,
    ];
    if (filtered.length > 21) {
      final last = filtered.last;
      final prev = filtered[filtered.length - 22];
      if (prev > 0) spy1m = (last / prev) - 1.0;
    }
    if (filtered.length > 63) {
      final last = filtered.last;
      final prev = filtered[filtered.length - 64];
      if (prev > 0) spy3m = (last / prev) - 1.0;
    }
  }

  if (vix == null && dgs10 == null && spy1m == null && spy3m == null) {
    return null;
  }
  return HypothesisMacroContext(
    vix: vix,
    spy1mPct: spy1m,
    spy3mPct: spy3m,
    treasury10yPct: dgs10 != null ? dgs10 / 100.0 : null,
  );
}

import '../engine/factor_engine.dart';
import '../engine/hypothesis_evaluation_engine.dart';
import '../models/market_data_snapshot.dart';
import '../models/series_provenance.dart';
import 'diagnostics_log.dart';
import 'market_db_loader_stub.dart'
    if (dart.library.io) 'market_db_loader_io.dart'
    as market_db;

/// Outcome of comparing a thesis's pinned `dataSnapshotId` against the current
/// Market DB daily price series trimmed to `<= asOfDate`.
enum SnapshotStatus {
  unpinned,
  match,
  mismatch,
}

/// Verification result returned by [MarketSnapshotService.verifyDailySnapshot].
class SnapshotVerification {
  final SnapshotStatus status;
  final String asOfDate;
  final String? pinnedId;
  final String? currentId;

  const SnapshotVerification({
    required this.status,
    required this.asOfDate,
    this.pinnedId,
    this.currentId,
  });

  bool get isMismatch => status == SnapshotStatus.mismatch;

  String shortId(String? id) {
    if (id == null || id.isEmpty) return 'none';
    if (id.length <= 13) return id;
    return id.substring(0, 13);
  }
}

/// Shared helpers for computing deterministic [MarketDataSnapshot] IDs from
/// [FactorFund], [FactorObservation], and [DailyPricePoint] series without
/// introducing engine imports into `models/`.
abstract final class MarketSnapshotService {
  /// Returns a deterministic `snap_<hex>` ID covering [funds] (and optional
  /// [factorSeries]), or `null` when no observations are available.
  ///
  /// When [asOfDate] is omitted, uses the latest observation date across the
  /// provided series so the resulting snapshot freezes the full loaded history.
  static String? idForFactorFunds(
    List<FactorFund> funds, {
    List<FactorObservation>? factorSeries,
    String? asOfDate,
  }) {
    final series = <String, List<({String date, double value})>>{};
    String latestDate = '';

    for (final fund in funds) {
      if (fund.returns.isEmpty) continue;
      final key = fund.ticker.trim().toUpperCase();
      final pts = <({String date, double value})>[
        for (final p in fund.returns) (date: p.date, value: p.ret),
      ];
      series[key] = pts;
      for (final p in fund.returns) {
        if (p.date.compareTo(latestDate) > 0) latestDate = p.date;
      }
    }

    if (factorSeries != null && factorSeries.isNotEmpty) {
      series['__FF_MKT_RF__'] = [
        for (final o in factorSeries) (date: o.date, value: o.mktRf),
      ];
      series['__FF_SMB__'] = [
        for (final o in factorSeries) (date: o.date, value: o.smb),
      ];
      series['__FF_HML__'] = [
        for (final o in factorSeries) (date: o.date, value: o.hml),
      ];
      series['__FF_RMW__'] = [
        for (final o in factorSeries) (date: o.date, value: o.rmw),
      ];
      series['__FF_CMA__'] = [
        for (final o in factorSeries) (date: o.date, value: o.cma),
      ];
      series['__FF_MOM__'] = [
        for (final o in factorSeries) (date: o.date, value: o.mom),
      ];
      series['__FF_RF__'] = [
        for (final o in factorSeries) (date: o.date, value: o.rf),
      ];
      for (final o in factorSeries) {
        if (o.date.compareTo(latestDate) > 0) latestDate = o.date;
      }
    }

    if (series.isEmpty) return null;
    final effectiveAsOf = normalizeAsOfYm(asOfDate);
    final anchor = (effectiveAsOf != null && effectiveAsOf.isNotEmpty)
        ? effectiveAsOf
        : latestDate;
    if (anchor.isEmpty) return null;

    final prov = <String, SeriesProvenance>{};
    for (final fund in funds) {
      if (fund.returns.isEmpty) continue;
      final key = fund.ticker.trim().toUpperCase();
      if (fund.provenance != null) {
        prov[key] = fund.provenance!;
      }
    }
    final snap = MarketDataSnapshot.freeze(
      asOfDate: anchor,
      series: series,
      provenance: prov.isNotEmpty ? prov : null,
    );
    return snap.series.values.any((pts) => pts.isNotEmpty)
        ? snap.snapshotId
        : null;
  }

  /// Freezes [seriesByTicker] as of [asOfDate] (uppercasing ticker keys and
  /// trimming observations strictly after [asOfDate]).
  static MarketDataSnapshot freezeDailySeries(
    Map<String, List<DailyPricePoint>> seriesByTicker, {
    required String asOfDate,
  }) {
    final anchor =
        asOfDate.length >= 10 ? asOfDate.substring(0, 10) : asOfDate.trim();
    final converted = <String, List<({String date, double value})>>{};
    for (final entry in seriesByTicker.entries) {
      final sym = entry.key.trim().toUpperCase();
      if (sym.isEmpty) continue;
      converted[sym] = [
        for (final p in entry.value) (date: p.date, value: p.adjClose),
      ];
    }
    return MarketDataSnapshot.freeze(asOfDate: anchor, series: converted);
  }

  /// Returns a `snap_<hex>` ID for [seriesByTicker] trimmed to `<= asOfDate`,
  /// or `null` if no observations exist on or before [asOfDate].
  static String? idForDailySeries(
    Map<String, List<DailyPricePoint>> seriesByTicker, {
    required String asOfDate,
  }) {
    if (seriesByTicker.isEmpty || asOfDate.trim().isEmpty) return null;
    final snap = freezeDailySeries(seriesByTicker, asOfDate: asOfDate);
    return snap.series.values.any((pts) => pts.isNotEmpty)
        ? snap.snapshotId
        : null;
  }

  /// Compares [pinnedSnapshotId] against [seriesByTicker] trimmed strictly to
  /// `<= asOfDate` so newer trading days appended after thesis creation never
  /// trigger false restatement warnings.
  static SnapshotVerification verifyDailySnapshot({
    required String? pinnedSnapshotId,
    required String asOfDate,
    required Map<String, List<DailyPricePoint>> seriesByTicker,
  }) {
    final pinned = pinnedSnapshotId?.trim();
    final currentId = idForDailySeries(seriesByTicker, asOfDate: asOfDate);
    if (pinned == null || pinned.isEmpty) {
      return SnapshotVerification(
        status: SnapshotStatus.unpinned,
        asOfDate: asOfDate,
        currentId: currentId,
      );
    }
    return SnapshotVerification(
      status: currentId == pinned
          ? SnapshotStatus.match
          : SnapshotStatus.mismatch,
      asOfDate: asOfDate,
      pinnedId: pinned,
      currentId: currentId,
    );
  }

  /// Best-effort lookup of Market DB daily series to compute a thesis-time
  /// `dataSnapshotId` trimmed to `<= asOfDate`. Returns `null` offline, on web,
  /// or when no observations exist on or before [asOfDate].
  static Future<String?> tryPinDailySnapshotFromDb({
    required List<String> tickers,
    required String asOfDate,
    String benchmarkTicker = 'SPY',
    String? counterfactualTicker,
  }) async {
    try {
      final symbols = <String>{
        for (final t in tickers)
          if (t.trim().isNotEmpty) t.trim().toUpperCase(),
        if (benchmarkTicker.trim().isNotEmpty)
          benchmarkTicker.trim().toUpperCase(),
        if (counterfactualTicker != null &&
            counterfactualTicker.trim().isNotEmpty)
          counterfactualTicker.trim().toUpperCase(),
      };
      if (symbols.isEmpty) return null;
      final map = <String, List<DailyPricePoint>>{};
      for (final sym in symbols) {
        final pts = await market_db.loadMarketDbDailySeries(sym);
        if (pts.isNotEmpty) map[sym] = pts;
      }
      return idForDailySeries(map, asOfDate: asOfDate);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'MarketSnapshot',
        'Failed to load daily series for snapshot ($asOfDate)',
        e,
        isError: false,
      );
      return null;
    }
  }
}

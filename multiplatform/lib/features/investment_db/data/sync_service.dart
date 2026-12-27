import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart' as sqflite;

import 'fred_seed_data.dart';

class _SyncCancelledException implements Exception {
  const _SyncCancelledException();
}

typedef _YahooRow = ({
  String date,
  dynamic open,
  dynamic high,
  dynamic low,
  dynamic close,
  dynamic adjClose,
  dynamic volume,
  int adjFallback,
});

class SyncProgress {
  final String phase;
  final int done;
  final int total;
  final String current;
  final int rowsUpserted;
  final int errors;
  final int skipped;
  final int yahooDone;
  final int yahooTotal;
  final String yahooCurrent;
  final int fredDone;
  final int fredTotal;
  final String fredCurrent;
  final int restatedBackfills;
  final Map<String, String> failedYahoo;
  final Map<String, String> failedFred;

  const SyncProgress({
    required this.phase,
    required this.done,
    required this.total,
    required this.current,
    required this.rowsUpserted,
    required this.errors,
    this.skipped = 0,
    this.yahooDone = 0,
    this.yahooTotal = 0,
    this.yahooCurrent = '',
    this.fredDone = 0,
    this.fredTotal = 0,
    this.fredCurrent = '',
    this.restatedBackfills = 0,
    this.failedYahoo = const {},
    this.failedFred = const {},
  });
}

class SyncService {
  static const double _restatementTolerance = 1e-4;
  static const Duration _maxBackoff = Duration(seconds: 30);
  static const Duration _cancelPollStep = Duration(milliseconds: 100);
  static final math.Random _rng = math.Random();

  /// Parses an HTTP `Retry-After` header (integer seconds or HTTP-date).
  static Duration? parseRetryAfter(String? raw, {DateTime? nowUtc}) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final seconds = int.tryParse(trimmed);
    if (seconds != null) {
      if (seconds <= 0) return Duration.zero;
      final d = Duration(seconds: seconds);
      return d > _maxBackoff ? _maxBackoff : d;
    }
    try {
      final target = HttpDate.parse(trimmed).toUtc();
      final now = (nowUtc ?? DateTime.now()).toUtc();
      final diff = target.difference(now);
      if (diff.isNegative) return Duration.zero;
      return diff > _maxBackoff ? _maxBackoff : diff;
    } catch (_) {
      return null;
    }
  }

  static Duration _defaultRetryDelay(int attempt, Duration? retryAfter) {
    if (retryAfter != null) return retryAfter;
    final baseMs = 500 * (1 << attempt.clamp(0, 5));
    final jitterMs = _rng.nextInt(250);
    final d = Duration(milliseconds: baseMs + jitterMs);
    return d > _maxBackoff ? _maxBackoff : d;
  }

  static Future<void> _cancellableDelay(
    Duration delay,
    bool Function()? isCancelled,
  ) async {
    if (delay <= Duration.zero) {
      if (isCancelled?.call() == true) throw const _SyncCancelledException();
      return;
    }
    var remaining = delay;
    while (remaining > Duration.zero) {
      if (isCancelled?.call() == true) throw const _SyncCancelledException();
      final step = remaining > _cancelPollStep ? _cancelPollStep : remaining;
      await Future<void>.delayed(step);
      remaining -= step;
    }
    if (isCancelled?.call() == true) throw const _SyncCancelledException();
  }

  static Future<http.Response> _getWithRetry({
    required http.Client client,
    required Uri uri,
    Map<String, String>? headers,
    required int maxRetries,
    Duration Function(int attempt, Duration? retryAfter)? retryDelayBuilder,
    bool Function()? isCancelled,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final delayFn = retryDelayBuilder ?? _defaultRetryDelay;
    for (var attempt = 0; ; attempt++) {
      if (isCancelled?.call() == true) throw const _SyncCancelledException();
      try {
        final resp = await client.get(uri, headers: headers).timeout(timeout);
        if (resp.statusCode == 200) return resp;
        final retryable = resp.statusCode == 429 ||
            (resp.statusCode >= 500 && resp.statusCode <= 599);
        if (!retryable || attempt >= maxRetries) {
          throw Exception('HTTP ${resp.statusCode}');
        }
        final retryAfter = parseRetryAfter(resp.headers['retry-after']);
        await _cancellableDelay(delayFn(attempt, retryAfter), isCancelled);
      } on _SyncCancelledException {
        rethrow;
      } on TimeoutException {
        if (attempt >= maxRetries) rethrow;
        await _cancellableDelay(delayFn(attempt, null), isCancelled);
      } on SocketException {
        if (attempt >= maxRetries) rethrow;
        await _cancellableDelay(delayFn(attempt, null), isCancelled);
      } on http.ClientException {
        if (attempt >= maxRetries) rethrow;
        await _cancellableDelay(delayFn(attempt, null), isCancelled);
      }
    }
  }

  static Future<List<_YahooRow>> _fetchYahooRows({
    required http.Client client,
    required String symbol,
    required String rangeParam,
    required int maxRetries,
    Duration Function(int attempt, Duration? retryAfter)? retryDelayBuilder,
    bool Function()? isCancelled,
  }) async {
    final uri = Uri.parse(
      'https://query1.finance.yahoo.com/v8/finance/chart/${Uri.encodeComponent(symbol)}?range=$rangeParam&interval=1d',
    );
    final resp = await _getWithRetry(
      client: client,
      uri: uri,
      headers: const {'User-Agent': 'Mozilla/5.0'},
      maxRetries: maxRetries,
      retryDelayBuilder: retryDelayBuilder,
      isCancelled: isCancelled,
    );
    final jsonMap = jsonDecode(resp.body) as Map<String, dynamic>;
    final chart = jsonMap['chart'] as Map<String, dynamic>?;
    final results = chart?['result'] as List<dynamic>?;
    if (results == null || results.isEmpty) {
      throw Exception('No chart result');
    }
    final res0 = results.first as Map<String, dynamic>;
    final meta = res0['meta'] as Map<String, dynamic>?;
    final gran = meta?['dataGranularity'] as String?;
    if (gran != null && gran != '1d') {
      throw Exception('Non-daily granularity: $gran');
    }
    final timestamps = (res0['timestamp'] as List<dynamic>?) ?? [];
    final indicators = res0['indicators'] as Map<String, dynamic>? ?? {};
    final quoteList = indicators['quote'] as List<dynamic>? ?? [];
    final adjList = indicators['adjclose'] as List<dynamic>? ?? [];
    if (timestamps.isEmpty || quoteList.isEmpty) {
      throw Exception('Empty price series');
    }
    final quote = quoteList.first as Map<String, dynamic>;
    final opens = (quote['open'] as List<dynamic>?) ?? [];
    final highs = (quote['high'] as List<dynamic>?) ?? [];
    final lows = (quote['low'] as List<dynamic>?) ?? [];
    final closes = (quote['close'] as List<dynamic>?) ?? [];
    final volumes = (quote['volume'] as List<dynamic>?) ?? [];
    final adjCloses = adjList.isNotEmpty
        ? ((adjList.first as Map<String, dynamic>)['adjclose'] as List<dynamic>?) ?? []
        : <dynamic>[];

    final rows = <_YahooRow>[];
    for (int k = 0; k < timestamps.length; k++) {
      final ts = timestamps[k];
      if (ts is! num) continue;
      final dt = DateTime.fromMillisecondsSinceEpoch(
        ts.toInt() * 1000,
        isUtc: true,
      );
      final dateStr =
          '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      final closeVal = k < closes.length ? closes[k] : null;
      final adjRaw = k < adjCloses.length ? adjCloses[k] : null;
      final adjFallback = adjRaw == null && closeVal != null;
      final adjVal = adjRaw ?? closeVal;
      if (closeVal == null && adjVal == null) continue;
      rows.add((
        date: dateStr,
        open: k < opens.length ? opens[k] : null,
        high: k < highs.length ? highs[k] : null,
        low: k < lows.length ? lows[k] : null,
        close: closeVal,
        adjClose: adjVal ?? closeVal,
        volume: k < volumes.length ? volumes[k] : null,
        adjFallback: adjFallback ? 1 : 0,
      ));
    }
    if (rows.isEmpty) {
      throw Exception('Empty price series');
    }
    return rows;
  }

  /// Compares overlapping stored vs. freshly fetched daily rows and returns a
  /// restatement reason if historical `adj_close` or `adj_close/close` shifted
  /// beyond [_restatementTolerance] (splits/dividends) or upgraded off fallback.
  static Future<String?> _detectRestatement({
    required sqflite.Database db,
    required String symbol,
    required List<_YahooRow> fetchedRows,
    required String? lastStoredDate,
    required bool hasFallbackCol,
  }) async {
    if (fetchedRows.isEmpty) return null;
    final byDate = <String, _YahooRow>{for (final r in fetchedRows) r.date: r};
    final dates = byDate.keys.toList()..sort();
    final selectFallback =
        hasFallbackCol ? 'adj_fallback' : '0 AS adj_fallback';
    final stored = await db.rawQuery(
      'SELECT date, close, adj_close, $selectFallback FROM daily_prices WHERE symbol = ? AND date >= ? AND date <= ? ORDER BY date',
      [symbol, dates.first, dates.last],
    );
    if (stored.isEmpty) return null;

    // Prefer historical dates strictly before the latest stored bar so final
    // intraday bar settling does not trigger unnecessary full backfills.
    final priorRows = (lastStoredDate != null)
        ? stored.where((r) => (r['date'] as String).compareTo(lastStoredDate) < 0).toList()
        : const <Map<String, Object?>>[];
    final candidates = priorRows.isNotEmpty ? priorRows : stored;

    for (final s in candidates) {
      final date = s['date'] as String;
      final incoming = byDate[date];
      if (incoming == null || incoming.adjFallback != 0) continue;

      final storedFallback = ((s['adj_fallback'] as num?)?.toInt() ?? 0) != 0;
      if (storedFallback) {
        return 'adj_fallback_upgraded@$date';
      }

      final oldAdj = (s['adj_close'] as num?)?.toDouble();
      final newAdj = (incoming.adjClose as num?)?.toDouble();
      if (oldAdj != null && oldAdj > 0 && newAdj != null && newAdj > 0) {
        final adjRel = ((newAdj - oldAdj) / oldAdj).abs();
        if (adjRel > _restatementTolerance) {
          return 'adj_close_shift(${(adjRel * 100).toStringAsFixed(3)}%)@$date';
        }
        final oldClose = (s['close'] as num?)?.toDouble();
        final newClose = (incoming.close as num?)?.toDouble();
        if (oldClose != null && oldClose > 0 && newClose != null && newClose > 0) {
          final oldRatio = oldAdj / oldClose;
          final newRatio = newAdj / newClose;
          if (oldRatio > 0) {
            final ratioRel = ((newRatio - oldRatio) / oldRatio).abs();
            if (ratioRel > _restatementTolerance) {
              return 'adj_ratio_shift(${(ratioRel * 100).toStringAsFixed(3)}%)@$date';
            }
          }
        }
      }
    }
    return null;
  }

  static String _shortError(Object e) {
    final msg = e.toString();
    return msg.startsWith('Exception: ') ? msg.substring(11) : msg;
  }

  static Future<void> syncAll({
    required sqflite.Database db,
    String fredApiKey = '',
    int concurrency = 20,
    bool skipRecent = false,
    Duration recentThreshold = const Duration(hours: 18),
    String backfillRange = 'max',
    int maxRetries = 3,
    http.Client? client,
    Duration Function(int attempt, Duration? retryAfter)? retryDelayBuilder,
    Set<String>? onlySymbols,
    Set<String>? onlyFredIds,
    void Function(String symbol, String reason)? onAutoBackfill,
    bool Function()? isCancelled,
    required void Function(SyncProgress) onProgress,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final tickerRows = await db.rawQuery('''
      SELECT symbol, last_synced_at FROM tickers
      WHERE active = 1
         OR NOT EXISTS (
           SELECT 1 FROM daily_prices dp WHERE dp.symbol = tickers.symbol
         )
      ORDER BY symbol
    ''');
    final allowedSymbols = onlySymbols == null
        ? null
        : {for (final s in onlySymbols) s.trim().toUpperCase()};
    final symbols = [
      for (final r in tickerRows)
        if (allowedSymbols == null ||
            allowedSymbols.contains((r['symbol'] as String).toUpperCase()))
          r['symbol'] as String,
    ];
    final lastSyncedAt = <String, String>{};
    for (final r in tickerRows) {
      final ts = r['last_synced_at'] as String?;
      if (ts != null) lastSyncedAt[r['symbol'] as String] = ts;
    }

    final lastDateRows = await db.rawQuery(
      'SELECT symbol, MAX(date) AS max_date FROM daily_prices GROUP BY symbol',
    );
    final lastDates = <String, String>{};
    for (final r in lastDateRows) {
      final d = r['max_date'] as String?;
      if (d != null) lastDates[r['symbol'] as String] = d;
    }

    bool hasFallbackCol = false;
    try {
      final cols = await db.rawQuery('PRAGMA table_info(daily_prices)');
      hasFallbackCol = cols.any((r) => r['name']?.toString() == 'adj_fallback');
    } catch (_) {}

    int rowsUpserted = 0;
    int skipped = 0;
    int yahooDone = 0;
    int fredDone = 0;
    int fredTotal = 0;
    String yahooCurrent = '';
    String fredCurrent = '';
    final failedYahoo = <String, String>{};
    final failedFred = <String, String>{};
    final restatedSymbols = <String>[];
    var lastEmitMs = 0;

    void emit(String phase, {bool force = false}) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      if (!force && nowMs - lastEmitMs < 50) return;
      lastEmitMs = nowMs;
      onProgress(SyncProgress(
        phase: phase,
        done: yahooDone,
        total: symbols.length,
        current: yahooCurrent,
        rowsUpserted: rowsUpserted,
        errors: failedYahoo.length + failedFred.length,
        skipped: skipped,
        yahooDone: yahooDone,
        yahooTotal: symbols.length,
        yahooCurrent: yahooCurrent,
        fredDone: fredDone,
        fredTotal: fredTotal,
        fredCurrent: fredCurrent,
        restatedBackfills: restatedSymbols.length,
        failedYahoo: Map.unmodifiable(failedYahoo),
        failedFred: Map.unmodifiable(failedFred),
      ));
    }

    final ownsClient = client == null;
    final httpClient = client ?? http.Client();
    try {
      final nowUtc = DateTime.now().toUtc();
      Future<void> runYahoo() async {
        int nextIdx = 0;
        var pendingBatch = db.batch();
        int pendingTickers = 0;
        int pendingRows = 0;
        bool flushing = false;

        Future<void> flushBatch({bool force = false}) async {
          if (pendingTickers == 0) return;
          if (!force && (flushing || pendingTickers < 25)) return;
          flushing = true;
          try {
            final toCommit = pendingBatch;
            final rows = pendingRows;
            pendingBatch = db.batch();
            pendingTickers = 0;
            pendingRows = 0;
            await toCommit.commit(noResult: true);
            rowsUpserted += rows;
          } finally {
            flushing = false;
          }
        }

        Future<void> worker() async {
          while (true) {
            if (isCancelled?.call() == true) break;
            final i = nextIdx;
            if (i >= symbols.length) break;
            nextIdx++;
            final sym = symbols[i];
            if (skipRecent) {
              final prevIso = lastSyncedAt[sym];
              if (prevIso != null && lastDates.containsKey(sym)) {
                final prevDt = DateTime.tryParse(prevIso);
                if (prevDt != null &&
                    nowUtc.difference(prevDt.toUtc()) < recentThreshold) {
                  skipped++;
                  yahooDone++;
                  yahooCurrent = sym;
                  emit('Syncing');
                  continue;
                }
              }
            }
            var hadError = false;
            try {
              final lastDateStr = lastDates[sym];
              final parsedLastDate =
                  lastDateStr != null ? DateTime.tryParse(lastDateStr) : null;
              final isBackfill = parsedLastDate == null ||
                  nowUtc.difference(parsedLastDate.toUtc()).inDays > 25;
              var rows = await _fetchYahooRows(
                client: httpClient,
                symbol: sym,
                rangeParam: isBackfill ? backfillRange : '1mo',
                maxRetries: maxRetries,
                retryDelayBuilder: retryDelayBuilder,
                isCancelled: isCancelled,
              );
              var replaceHistory = isBackfill && backfillRange == 'max';

              if (!isBackfill) {
                final restatementReason = await _detectRestatement(
                  db: db,
                  symbol: sym,
                  fetchedRows: rows,
                  lastStoredDate: lastDateStr,
                  hasFallbackCol: hasFallbackCol,
                );
                if (restatementReason != null) {
                  restatedSymbols.add(sym);
                  onAutoBackfill?.call(sym, restatementReason);
                  emit('Syncing', force: true);
                  rows = await _fetchYahooRows(
                    client: httpClient,
                    symbol: sym,
                    rangeParam: backfillRange,
                    maxRetries: maxRetries,
                    retryDelayBuilder: retryDelayBuilder,
                    isCancelled: isCancelled,
                  );
                  replaceHistory = backfillRange == 'max';
                }
              }

              if (replaceHistory) {
                pendingBatch.delete(
                  'daily_prices',
                  where: 'symbol = ?',
                  whereArgs: [sym],
                );
              }
              for (final r in rows) {
                pendingBatch.insert(
                  'daily_prices',
                  {
                    'symbol': sym,
                    'date': r.date,
                    'open': r.open,
                    'high': r.high,
                    'low': r.low,
                    'close': r.close,
                    'adj_close': r.adjClose,
                    'volume': r.volume,
                    'source': 'yahoo_chart_v8',
                    if (hasFallbackCol) 'adj_fallback': r.adjFallback,
                    'updated_at': nowIso,
                  },
                  conflictAlgorithm: sqflite.ConflictAlgorithm.replace,
                );
              }
              pendingBatch.update(
                'tickers',
                {'last_synced_at': nowIso, 'last_error': null},
                where: 'symbol = ?',
                whereArgs: [sym],
              );
              pendingTickers++;
              pendingRows += rows.length;
              await flushBatch();
            } on _SyncCancelledException {
              break;
            } catch (e) {
              hadError = true;
              final msg = _shortError(e);
              failedYahoo[sym] = msg;
              pendingBatch.update(
                'tickers',
                {'last_error': msg},
                where: 'symbol = ?',
                whereArgs: [sym],
              );
              pendingTickers++;
              await flushBatch();
            } finally {
              if (isCancelled?.call() != true || hadError) {
                yahooDone++;
                yahooCurrent = sym;
                emit('Syncing', force: hadError);
              }
            }
          }
        }

        final workers = List.generate(
          concurrency.clamp(1, symbols.isEmpty ? 1 : symbols.length),
          (_) => worker(),
        );
        await Future.wait(workers);
        await flushBatch(force: true);
      }

      Future<void> runFred() async {
        if (fredApiKey.trim().isEmpty) return;
        if (onlyFredIds != null && onlyFredIds.isEmpty) return;
        final seedBatch = db.batch();
        for (final s in fredCoreSeed) {
          seedBatch.insert(
            'fred_series',
            {
              'series_id': s.id,
              'description': s.title,
              'active': 1,
              'added_at': nowIso,
            },
            conflictAlgorithm: sqflite.ConflictAlgorithm.ignore,
          );
        }
        await seedBatch.commit(noResult: true);
        final fredRows = await db.rawQuery(
          'SELECT series_id FROM fred_series WHERE active = 1 ORDER BY series_id',
        );
        final allowedFred = onlyFredIds == null
            ? null
            : {for (final id in onlyFredIds) id.trim().toUpperCase()};
        final fredIds = [
          for (final r in fredRows)
            if (allowedFred == null ||
                allowedFred.contains((r['series_id'] as String).toUpperCase()))
              r['series_id'] as String,
        ];
        fredTotal = fredIds.length;
        emit('Syncing', force: true);
        int fredIdx = 0;
        var fredBatch = db.batch();
        int pendingFred = 0;
        int pendingFredRows = 0;
        bool fredFlushing = false;

        Future<void> flushFred({bool force = false}) async {
          if (pendingFred == 0) return;
          if (!force && (fredFlushing || pendingFred < 20)) return;
          fredFlushing = true;
          try {
            final toCommit = fredBatch;
            final rows = pendingFredRows;
            fredBatch = db.batch();
            pendingFred = 0;
            pendingFredRows = 0;
            await toCommit.commit(noResult: true);
            rowsUpserted += rows;
          } finally {
            fredFlushing = false;
          }
        }

        Future<void> fredWorker() async {
          while (true) {
            if (isCancelled?.call() == true) break;
            final i = fredIdx;
            if (i >= fredIds.length) break;
            fredIdx++;
            final sid = fredIds[i];
            fredCurrent = sid;
            var hadError = false;
            try {
              final maxRow = await db.rawQuery(
                'SELECT MAX(date) AS max_date FROM fred_observations WHERE series_id = ?',
                [sid],
              );
              final maxDate = maxRow.isNotEmpty ? maxRow.first['max_date'] as String? : null;
              final params = <String, String>{
                'series_id': sid,
                'api_key': fredApiKey.trim(),
                'file_type': 'json',
                'sort_order': 'asc',
              };
              if (maxDate != null) {
                final parsed = DateTime.tryParse(maxDate);
                if (parsed != null) {
                  final d = parsed.subtract(const Duration(days: 14));
                  params['observation_start'] =
                      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
                }
              }
              final uri = Uri.https('api.stlouisfed.org', '/fred/series/observations', params);
              final resp = await _getWithRetry(
                client: httpClient,
                uri: uri,
                maxRetries: maxRetries,
                retryDelayBuilder: retryDelayBuilder,
                isCancelled: isCancelled,
              );
              final obs = ((jsonDecode(resp.body) as Map<String, dynamic>)['observations'] as List<dynamic>?) ?? [];
              int fRows = 0;
              for (final o in obs) {
                final m = o as Map<String, dynamic>;
                final rawVal = m['value']?.toString() ?? '';
                if (rawVal.isEmpty || rawVal == '.') continue;
                final val = double.tryParse(rawVal);
                if (val == null) continue;
                fredBatch.insert(
                  'fred_observations',
                  {
                    'series_id': sid,
                    'date': m['date'] as String,
                    'value': val,
                    'updated_at': nowIso,
                  },
                  conflictAlgorithm: sqflite.ConflictAlgorithm.replace,
                );
                fRows++;
              }
              fredBatch.update(
                'fred_series',
                {'last_synced_at': nowIso, 'last_error': null},
                where: 'series_id = ?',
                whereArgs: [sid],
              );
              pendingFred++;
              pendingFredRows += fRows;
              await flushFred();
            } on _SyncCancelledException {
              break;
            } catch (e) {
              hadError = true;
              final msg = _shortError(e);
              failedFred[sid] = msg;
              fredBatch.update(
                'fred_series',
                {'last_error': msg},
                where: 'series_id = ?',
                whereArgs: [sid],
              );
              pendingFred++;
              await flushFred();
            } finally {
              if (isCancelled?.call() != true || hadError) {
                fredDone++;
                emit('Syncing', force: hadError);
              }
            }
          }
        }

        final fredWorkers = List.generate(
          fredIds.isEmpty ? 1 : (fredIds.length < 3 ? fredIds.length : 3),
          (_) => fredWorker(),
        );
        await Future.wait(fredWorkers);
        await flushFred(force: true);
      }

      // Run Yahoo worker pool and FRED sync concurrently
      await Future.wait([runYahoo(), runFred()]);

      final notesParts = <String>[
        'concurrency=$concurrency',
        'range=$backfillRange',
        fredApiKey.trim().isNotEmpty ? 'yahoo+fred' : 'yahoo_only',
      ];
      if (restatedSymbols.isNotEmpty) {
        final sorted = List<String>.from(restatedSymbols)..sort();
        final sample = sorted.take(20).join(',');
        notesParts.add('restated_backfills=${sorted.length}:$sample');
      }
      await db.insert('fetch_log', {
        'run_utc': nowIso,
        'kind': 'flutter_sync',
        'symbols_attempted': symbols.length,
        'rows_upserted': rowsUpserted,
        'errors': failedYahoo.length + failedFred.length,
        'notes': notesParts.join(';'),
      });
    } finally {
      if (ownsClient) {
        httpClient.close();
      }
    }

    emit('Complete', force: true);
  }

  /// Promotes/demotes non-core tickers based on 20-day avg daily dollar volume.
  /// Historical rows are always preserved; demoted tickers simply have active=0
  /// and will automatically true-up via range=max if they later re-enter range.
  static Future<({int promoted, int demoted, int unchanged})> applyLiquidityThresholds({
    required sqflite.Database db,
    required double minEquityDollarVolM,
    required double minEtfDollarVolM,
  }) async {
    final rows = await db.rawQuery('''
      WITH recent AS (
        SELECT
          symbol,
          (close * volume) / 1000000.0 AS dvol_m,
          ROW_NUMBER() OVER (PARTITION BY symbol ORDER BY date DESC) AS rn
        FROM daily_prices
        WHERE close IS NOT NULL AND volume IS NOT NULL
      ),
      avg_vol AS (
        SELECT symbol, AVG(dvol_m) AS avg_dvol_m
        FROM recent
        WHERE rn <= 20
        GROUP BY symbol
      )
      SELECT t.symbol, t.sleeve_eligible, t.asset_class, t.active, a.avg_dvol_m
      FROM tickers t
      LEFT JOIN avg_vol a ON a.symbol = t.symbol
      WHERE t.sleeve_eligible NOT IN ('tier1_core', 'tier2_tactical', 'benchmark_only')
    ''');

    final batch = db.batch();
    int promoted = 0;
    int demoted = 0;
    int unchanged = 0;

    for (final r in rows) {
      final sym = r['symbol'] as String;
      final assetClass = (r['asset_class'] as String?) ?? 'etf';
      final currentActive = (r['active'] as int?) ?? 1;
      final avgDvol = (r['avg_dvol_m'] as num?)?.toDouble();
      if (avgDvol == null) {
        unchanged++;
        continue;
      }
      final threshold = assetClass == 'equity' ? minEquityDollarVolM : minEtfDollarVolM;
      final qualifies = avgDvol >= threshold;
      final targetActive = qualifies ? 1 : 0;
      final targetTier = qualifies ? 'tier1_challenger' : 'tier2_watchlist';

      if (targetActive != currentActive) {
        batch.update(
          'tickers',
          {'active': targetActive, 'sleeve_eligible': targetTier},
          where: 'symbol = ?',
          whereArgs: [sym],
        );
        if (qualifies) {
          promoted++;
        } else {
          demoted++;
        }
      } else {
        unchanged++;
      }
    }

    await batch.commit(noResult: true);
    return (promoted: promoted, demoted: demoted, unchanged: unchanged);
  }

  /// Downloads Nasdaq Trader's symdir files and inserts any new equities/ETFs
  /// into `tickers` as inactive (`tier2_watchlist`) without overwriting existing rows.
  static Future<({int added, int totalParsed})> importNasdaqUniverse({
    required sqflite.Database db,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final client = http.Client();
    final parsed = <String, String>{}; // symbol -> asset_class ('etf' | 'equity')

    try {
      final urls = [
        'https://www.nasdaqtrader.com/dynamic/SymDir/nasdaqlisted.txt',
        'https://www.nasdaqtrader.com/dynamic/SymDir/otherlisted.txt',
      ];
      final responses = await Future.wait(
        urls.map((u) => client.get(Uri.parse(u)).timeout(const Duration(seconds: 30))),
      );

      for (int idx = 0; idx < responses.length; idx++) {
        final resp = responses[idx];
        if (resp.statusCode != 200) {
          throw Exception('HTTP ${resp.statusCode} fetching ${urls[idx]}');
        }
        final lines = const LineSplitter().convert(resp.body);
        if (lines.isEmpty) continue;
        final header = lines.first.split('|');
        final symIdx = header.indexOf(idx == 0 ? 'Symbol' : 'ACT Symbol');
        final etfIdx = header.indexOf('ETF');
        final testIdx = header.indexOf('Test Issue');
        if (symIdx < 0 || etfIdx < 0) continue;

        for (int i = 1; i < lines.length; i++) {
          final line = lines[i].trim();
          if (line.isEmpty || line.startsWith('File Creation Time')) continue;
          final parts = line.split('|');
          if (parts.length <= symIdx || parts.length <= etfIdx) continue;
          if (testIdx >= 0 && parts.length > testIdx && parts[testIdx] == 'Y') continue;
          final sym = parts[symIdx].trim().toUpperCase();
          if (sym.isEmpty || sym.contains(r'$') || sym.contains('.') || sym.contains(' ')) continue;
          final assetClass = parts[etfIdx].trim().toUpperCase() == 'Y' ? 'etf' : 'equity';
          parsed.putIfAbsent(sym, () => assetClass);
        }
      }
    } finally {
      client.close();
    }

    final existingRows = await db.rawQuery('SELECT symbol FROM tickers');
    final existing = existingRows.map((r) => r['symbol'] as String).toSet();

    final batch = db.batch();
    int added = 0;
    for (final entry in parsed.entries) {
      if (existing.contains(entry.key)) continue;
      batch.insert(
        'tickers',
        {
          'symbol': entry.key,
          'asset_class': entry.value,
          'sleeve_eligible': 'tier2_watchlist',
          'source': 'nasdaq_trader',
          'active': 0,
          'added_at': nowIso,
        },
        conflictAlgorithm: sqflite.ConflictAlgorithm.ignore,
      );
      added++;
    }
    if (added > 0) {
      await batch.commit(noResult: true);
    }
    return (added: added, totalParsed: parsed.length);
  }
}

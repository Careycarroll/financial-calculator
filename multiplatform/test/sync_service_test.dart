import 'dart:convert';
import 'dart:io';

import 'package:financial_calculator/features/investment_db/data/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Database> _createTestDb() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  await db.execute('''
    CREATE TABLE tickers (
      symbol TEXT PRIMARY KEY,
      asset_class TEXT NOT NULL DEFAULT 'equity',
      sleeve_eligible TEXT NOT NULL DEFAULT 'tier1_core',
      source TEXT NOT NULL DEFAULT 'yfinance',
      active INTEGER NOT NULL DEFAULT 1,
      added_at TEXT NOT NULL,
      last_synced_at TEXT,
      last_error TEXT
    )
  ''');
  await db.execute('''
    CREATE TABLE daily_prices (
      symbol TEXT NOT NULL,
      date TEXT NOT NULL,
      open REAL,
      high REAL,
      low REAL,
      close REAL,
      adj_close REAL,
      volume REAL,
      source TEXT NOT NULL DEFAULT 'yahoo_chart_v8',
      adj_fallback INTEGER NOT NULL DEFAULT 0,
      updated_at TEXT NOT NULL,
      PRIMARY KEY (symbol, date)
    )
  ''');
  await db.execute('''
    CREATE TABLE fred_series (
      series_id TEXT PRIMARY KEY,
      description TEXT,
      active INTEGER NOT NULL DEFAULT 1,
      added_at TEXT NOT NULL,
      last_synced_at TEXT,
      last_error TEXT
    )
  ''');
  await db.execute('''
    CREATE TABLE fred_observations (
      series_id TEXT NOT NULL,
      date TEXT NOT NULL,
      value REAL NOT NULL,
      updated_at TEXT NOT NULL,
      PRIMARY KEY (series_id, date)
    )
  ''');
  await db.execute('''
    CREATE TABLE fetch_log (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      run_utc TEXT NOT NULL,
      kind TEXT NOT NULL,
      symbols_attempted INTEGER NOT NULL,
      rows_upserted INTEGER NOT NULL,
      errors INTEGER NOT NULL,
      notes TEXT
    )
  ''');
  return db;
}

String _yahooPayload(List<({DateTime date, double close, double? adjClose})> rows) {
  return jsonEncode({
    'chart': {
      'result': [
        {
          'meta': {'dataGranularity': '1d'},
          'timestamp': [
            for (final r in rows) r.date.toUtc().millisecondsSinceEpoch ~/ 1000,
          ],
          'indicators': {
            'quote': [
              {
                'open': [for (final r in rows) r.close],
                'high': [for (final r in rows) r.close],
                'low': [for (final r in rows) r.close],
                'close': [for (final r in rows) r.close],
                'volume': [for (final _ in rows) 1000000],
              }
            ],
            'adjclose': [
              {
                'adjclose': [for (final r in rows) r.adjClose],
              }
            ],
          },
        }
      ],
    },
  });
}

String _isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

void main() {
  group('SyncService retry, backoff & 429 (#289)', () {
    test('parseRetryAfter parses integer seconds, HTTP-date, and clamps at 30s', () {
      expect(SyncService.parseRetryAfter('5'), const Duration(seconds: 5));
      expect(SyncService.parseRetryAfter('120'), const Duration(seconds: 30));
      expect(SyncService.parseRetryAfter('-2'), Duration.zero);
      final now = DateTime.utc(2026, 12, 26, 12, 0, 0);
      final header = HttpDate.format(now.add(const Duration(seconds: 7)));
      expect(
        SyncService.parseRetryAfter(header, nowUtc: now),
        const Duration(seconds: 7),
      );
      expect(SyncService.parseRetryAfter('invalid'), isNull);
    });

    test('retries 500, 429 with Retry-After, and SocketException before succeeding', () async {
      final db = await _createTestDb();
      addTearDown(db.close);
      await db.insert('tickers', {
        'symbol': 'AAPL',
        'added_at': '2026-01-01T00:00:00Z',
      });

      final now = DateTime.now().toUtc();
      final d1 = DateTime.utc(now.year, now.month, now.day).subtract(const Duration(days: 2));
      var attempts = 0;
      final seenRetryAfter = <Duration?>[];

      final mockClient = MockClient((req) async {
        attempts++;
        if (attempts == 1) return http.Response('err', 500);
        if (attempts == 2) {
          return http.Response('slow down', 429, headers: {'retry-after': '4'});
        }
        if (attempts == 3) {
          throw const SocketException('transient drop');
        }
        return http.Response(
          _yahooPayload([(date: d1, close: 150.0, adjClose: 150.0)]),
          200,
        );
      });

      SyncProgress? last;
      await SyncService.syncAll(
        db: db,
        client: mockClient,
        maxRetries: 3,
        retryDelayBuilder: (attempt, retryAfter) {
          seenRetryAfter.add(retryAfter);
          return Duration.zero;
        },
        onProgress: (p) => last = p,
      );

      expect(attempts, 4);
      expect(seenRetryAfter, [null, const Duration(seconds: 4), null]);
      expect(last?.errors, 0);
      expect(last?.failedYahoo, isEmpty);
      expect(last?.rowsUpserted, 1);
    });

    test('does not retry 404 and records failedYahoo for Retry Failed', () async {
      final db = await _createTestDb();
      addTearDown(db.close);
      await db.insert('tickers', {
        'symbol': 'BAD',
        'added_at': '2026-01-01T00:00:00Z',
      });
      await db.insert('tickers', {
        'symbol': 'GOOD',
        'added_at': '2026-01-01T00:00:00Z',
      });

      final now = DateTime.now().toUtc();
      final d1 = DateTime.utc(now.year, now.month, now.day).subtract(const Duration(days: 1));
      final calls = <String>[];
      var badRecovers = false;

      final mockClient = MockClient((req) async {
        final sym = req.url.pathSegments.last;
        calls.add(sym);
        if (sym == 'BAD' && !badRecovers) {
          return http.Response('not found', 404);
        }
        return http.Response(
          _yahooPayload([(date: d1, close: 100.0, adjClose: 100.0)]),
          200,
        );
      });

      SyncProgress? firstRun;
      await SyncService.syncAll(
        db: db,
        client: mockClient,
        concurrency: 1,
        maxRetries: 3,
        retryDelayBuilder: (_, _) => Duration.zero,
        onProgress: (p) => firstRun = p,
      );

      expect(calls.where((c) => c == 'BAD').length, 1);
      expect(firstRun?.failedYahoo.keys.toList(), ['BAD']);
      expect(firstRun?.failedYahoo['BAD'], contains('HTTP 404'));

      // Retry Failed only hits BAD, not GOOD.
      calls.clear();
      badRecovers = true;
      SyncProgress? retryRun;
      await SyncService.syncAll(
        db: db,
        client: mockClient,
        onlySymbols: firstRun!.failedYahoo.keys.toSet(),
        retryDelayBuilder: (_, _) => Duration.zero,
        onProgress: (p) => retryRun = p,
      );

      expect(calls, ['BAD']);
      expect(retryRun?.errors, 0);
      expect(retryRun?.failedYahoo, isEmpty);
    });

    test('isCancelled stops retries promptly without flagging errors', () async {
      final db = await _createTestDb();
      addTearDown(db.close);
      await db.insert('tickers', {
        'symbol': 'SLOW',
        'added_at': '2026-01-01T00:00:00Z',
      });

      var cancelled = false;
      var attempts = 0;
      final mockClient = MockClient((req) async {
        attempts++;
        cancelled = true;
        return http.Response('rate limit', 429, headers: {'retry-after': '30'});
      });

      SyncProgress? last;
      await SyncService.syncAll(
        db: db,
        client: mockClient,
        maxRetries: 3,
        isCancelled: () => cancelled,
        onProgress: (p) => last = p,
      );

      expect(attempts, 1);
      expect(last?.errors, 0);
      expect(last?.failedYahoo, isEmpty);
    });
  });

  group('SyncService split & dividend restatement detection (#303)', () {
    Future<void> seedRecentHistory(
      Database db, {
      required String symbol,
      required List<({DateTime date, double close, double adjClose, int fallback})> rows,
    }) async {
      await db.insert('tickers', {
        'symbol': symbol,
        'added_at': '2026-01-01T00:00:00Z',
        'last_synced_at': '2026-12-01T00:00:00Z',
      });
      for (final r in rows) {
        await db.insert('daily_prices', {
          'symbol': symbol,
          'date': _isoDate(r.date),
          'open': r.close,
          'high': r.close,
          'low': r.close,
          'close': r.close,
          'adj_close': r.adjClose,
          'volume': 1000000,
          'source': 'yahoo_chart_v8',
          'adj_fallback': r.fallback,
          'updated_at': '2026-12-01T00:00:00Z',
        });
      }
    }

    test('2-for-1 split restatement triggers range=max backfill and replaces old rows', () async {
      final db = await _createTestDb();
      addTearDown(db.close);
      final today = DateTime.now().toUtc();
      final dOld = DateTime.utc(today.year, today.month, today.day).subtract(const Duration(days: 60));
      final dOverlap1 = DateTime.utc(today.year, today.month, today.day).subtract(const Duration(days: 5));
      final dOverlap2 = DateTime.utc(today.year, today.month, today.day).subtract(const Duration(days: 3));
      final dNew = DateTime.utc(today.year, today.month, today.day).subtract(const Duration(days: 1));

      await seedRecentHistory(
        db,
        symbol: 'SPLT',
        rows: [
          (date: dOld, close: 200.0, adjClose: 200.0, fallback: 0),
          (date: dOverlap1, close: 200.0, adjClose: 200.0, fallback: 0),
          (date: dOverlap2, close: 200.0, adjClose: 200.0, fallback: 0),
        ],
      );

      final rangesRequested = <String>[];
      final callbacks = <(String, String)>[];
      final mockClient = MockClient((req) async {
        final range = req.url.queryParameters['range']!;
        rangesRequested.add(range);
        if (range == '1mo') {
          return http.Response(
            _yahooPayload([
              (date: dOverlap1, close: 100.0, adjClose: 100.0),
              (date: dOverlap2, close: 100.0, adjClose: 100.0),
              (date: dNew, close: 102.0, adjClose: 102.0),
            ]),
            200,
          );
        }
        return http.Response(
          _yahooPayload([
            (date: dOld, close: 100.0, adjClose: 100.0),
            (date: dOverlap1, close: 100.0, adjClose: 100.0),
            (date: dOverlap2, close: 100.0, adjClose: 100.0),
            (date: dNew, close: 102.0, adjClose: 102.0),
          ]),
          200,
        );
      });

      SyncProgress? last;
      await SyncService.syncAll(
        db: db,
        client: mockClient,
        onAutoBackfill: (sym, reason) => callbacks.add((sym, reason)),
        onProgress: (p) => last = p,
      );

      expect(rangesRequested, ['1mo', 'max']);
      expect(last?.restatedBackfills, 1);
      expect(callbacks, hasLength(1));
      expect(callbacks.first.$1, 'SPLT');
      expect(callbacks.first.$2, contains('adj_close_shift'));

      final storedOld = await db.query(
        'daily_prices',
        where: 'symbol = ? AND date = ?',
        whereArgs: ['SPLT', _isoDate(dOld)],
      );
      expect((storedOld.single['adj_close'] as num).toDouble(), 100.0);

      final logs = await db.query('fetch_log');
      expect(logs.single['notes'], contains('restated_backfills=1:SPLT'));
    });

    test('ex-dividend adj_close shift > 1e-4 triggers range=max backfill', () async {
      final db = await _createTestDb();
      addTearDown(db.close);
      final today = DateTime.now().toUtc();
      final dOld = DateTime.utc(today.year, today.month, today.day).subtract(const Duration(days: 50));
      final dOverlap = DateTime.utc(today.year, today.month, today.day).subtract(const Duration(days: 5));
      final dLast = DateTime.utc(today.year, today.month, today.day).subtract(const Duration(days: 2));

      await seedRecentHistory(
        db,
        symbol: 'DIVD',
        rows: [
          (date: dOld, close: 100.0, adjClose: 100.0, fallback: 0),
          (date: dOverlap, close: 100.0, adjClose: 100.0, fallback: 0),
          (date: dLast, close: 100.0, adjClose: 100.0, fallback: 0),
        ],
      );

      final ranges = <String>[];
      final mockClient = MockClient((req) async {
        final range = req.url.queryParameters['range']!;
        ranges.add(range);
        if (range == '1mo') {
          return http.Response(
            _yahooPayload([
              (date: dOverlap, close: 100.0, adjClose: 99.5), // -0.5% ex-div restatement
              (date: dLast, close: 100.0, adjClose: 99.5),
            ]),
            200,
          );
        }
        return http.Response(
          _yahooPayload([
            (date: dOld, close: 100.0, adjClose: 99.5),
            (date: dOverlap, close: 100.0, adjClose: 99.5),
            (date: dLast, close: 100.0, adjClose: 99.5),
          ]),
          200,
        );
      });

      await SyncService.syncAll(
        db: db,
        client: mockClient,
        onProgress: (_) {},
      );

      expect(ranges, ['1mo', 'max']);
      final storedOld = await db.query(
        'daily_prices',
        where: 'symbol = ? AND date = ?',
        whereArgs: ['DIVD', _isoDate(dOld)],
      );
      expect((storedOld.single['adj_close'] as num).toDouble(), closeTo(99.5, 1e-9));
    });

    test('unchanged overlap within 1e-4 performs only 1 incremental request', () async {
      final db = await _createTestDb();
      addTearDown(db.close);
      final today = DateTime.now().toUtc();
      final dOverlap = DateTime.utc(today.year, today.month, today.day).subtract(const Duration(days: 5));
      final dLast = DateTime.utc(today.year, today.month, today.day).subtract(const Duration(days: 2));
      final dNew = DateTime.utc(today.year, today.month, today.day).subtract(const Duration(days: 1));

      await seedRecentHistory(
        db,
        symbol: 'FLAT',
        rows: [
          (date: dOverlap, close: 100.0, adjClose: 100.0, fallback: 0),
          (date: dLast, close: 101.0, adjClose: 101.0, fallback: 0),
        ],
      );

      final ranges = <String>[];
      final mockClient = MockClient((req) async {
        ranges.add(req.url.queryParameters['range']!);
        return http.Response(
          _yahooPayload([
            (date: dOverlap, close: 100.0, adjClose: 100.005), // 5e-5 < 1e-4
            (date: dLast, close: 101.0, adjClose: 101.005),
            (date: dNew, close: 102.0, adjClose: 102.0),
          ]),
          200,
        );
      });

      SyncProgress? last;
      await SyncService.syncAll(
        db: db,
        client: mockClient,
        onProgress: (p) => last = p,
      );

      expect(ranges, ['1mo']);
      expect(last?.restatedBackfills, 0);
    });
  });
}

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:financial_calculator/cli/tool_runner.dart';
import 'package:financial_calculator/features/investment_db/data/market_db.dart';
import 'package:financial_calculator/features/investment_db/data/sync_service.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:financial_calculator/services/market_db_loader_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String _isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime _lastWeekdayOf(int year, int month) {
  var d = DateTime.utc(year, month + 1, 0);
  while (d.weekday == DateTime.saturday || d.weekday == DateTime.sunday) {
    d = d.subtract(const Duration(days: 1));
  }
  return d;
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

Future<void> _initSchema(Database db) async {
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
}

void main() {
  sqfliteFfiInit();

  test('MarketDb enables WAL/busy_timeout and tolerates concurrent read/write (#311)', () async {
    final tmp = await Directory.systemTemp.createTemp('fc_wal_test_');
    addTearDown(() async {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    final dbPath = p.join(tmp.path, 'market_data.db');

    final writer = MarketDb();
    await writer.openAtPath(dbPath);
    addTearDown(() => writer.rawDb.close());
    await _initSchema(writer.rawDb);

    final modeRows = await writer.rawDb.rawQuery('PRAGMA journal_mode');
    final timeoutRows = await writer.rawDb.rawQuery('PRAGMA busy_timeout');
    expect(modeRows.first.values.first.toString().toLowerCase(), 'wal');
    expect((timeoutRows.first.values.first as num).toInt(), 5000);

    final reader = MarketDb();
    await reader.openAtPath(dbPath, readOnly: true);
    addTearDown(() => reader.rawDb.close());

    await writer.rawDb.insert('tickers', {
      'symbol': 'AAA',
      'added_at': '2026-01-01T00:00:00Z',
    });
    final batch = writer.rawDb.batch();
    for (var i = 1; i <= 50; i++) {
      batch.insert('daily_prices', {
        'symbol': 'AAA',
        'date': '2025-01-${(i % 28 + 1).toString().padLeft(2, '0')}',
        'close': 100.0 + i,
        'adj_close': 100.0 + i,
        'source': 'yahoo_chart_v8',
        'adj_fallback': 0,
        'updated_at': '2026-01-01T00:00:00Z',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    final writeFuture = batch.commit(noResult: true);
    final readFuture = reader.rawDb.rawQuery('SELECT COUNT(*) AS c FROM daily_prices');
    await Future.wait([writeFuture, readFuture]);

    final count = (await reader.rawDb.rawQuery('SELECT COUNT(*) AS c FROM daily_prices'))
        .first['c'] as int;
    expect(count, greaterThan(0));

    // Cache invalidation hook is safe to invoke cleanly.
    await invalidateMarketDbCache(closeDb: false);
  });

  test('synthetic E2E pipeline: restatement sync -> identical loaders -> ground-truth backtest & factor (#307)', () async {
    final tmp = await Directory.systemTemp.createTemp('fc_e2e_pipeline_');
    addTearDown(() async {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    final dbPath = p.join(tmp.path, 'market_data.db');

    final marketDb = MarketDb();
    await marketDb.openAtPath(dbPath);
    addTearDown(() => marketDb.rawDb.close());
    await _initSchema(marketDb.rawDb);

    // 1. Seed HIST: 2024-12..2025-12 exact +2%/mo, 1 adj_fallback row, plus
    //    a mid-month 2026-01-15 (+25% spike) bar that must be dropped on cutoff.
    await marketDb.rawDb.insert('tickers', {
      'symbol': 'HIST',
      'active': 0, // Exclude from live SyncService run below
      'added_at': '2026-01-01T00:00:00Z',
      'last_synced_at': '2026-01-15T00:00:00Z',
    });
    var px = 100.0;
    final histDates = <DateTime>[
      _lastWeekdayOf(2024, 12),
      for (var m = 1; m <= 12; m++) _lastWeekdayOf(2025, m),
    ];
    for (var i = 0; i < histDates.length; i++) {
      if (i > 0) px *= 1.02;
      await marketDb.rawDb.insert('daily_prices', {
        'symbol': 'HIST',
        'date': _isoDate(histDates[i]),
        'close': px,
        'adj_close': px,
        'volume': 1000000,
        'source': 'yahoo_chart_v8',
        'adj_fallback': i == 3 ? 1 : 0,
        'updated_at': '2026-01-15T00:00:00Z',
      });
    }
    await marketDb.rawDb.insert('daily_prices', {
      'symbol': 'HIST',
      'date': '2026-01-15',
      'close': px * 1.25,
      'adj_close': px * 1.25,
      'volume': 1000000,
      'source': 'yahoo_chart_v8',
      'adj_fallback': 0,
      'updated_at': '2026-01-15T00:00:00Z',
    });

    // 2. Seed LIVE: recent ticker experiencing both a 2-for-1 split and a
    //    0.5% ex-dividend restatement across historical bars.
    final now = DateTime.now().toUtc();
    final todayUtc = DateTime.utc(now.year, now.month, now.day);
    final liveOldDates = <DateTime>[];
    for (var offset = 3; offset >= 1; offset--) {
      final monthDt = DateTime.utc(todayUtc.year, todayUtc.month - offset, 1);
      liveOldDates.add(_lastWeekdayOf(monthDt.year, monthDt.month));
    }
    final liveOverlap = todayUtc.subtract(const Duration(days: 5));
    final liveLast = todayUtc.subtract(const Duration(days: 2));

    await marketDb.rawDb.insert('tickers', {
      'symbol': 'LIVE',
      'active': 1,
      'added_at': '2026-01-01T00:00:00Z',
      'last_synced_at': _isoDate(liveLast),
    });
    // Old DB stored pre-split (2x) and pre-dividend-adj prices.
    for (var i = 0; i < liveOldDates.length; i++) {
      final preSplit = 200.0 * math.pow(1.03, i);
      await marketDb.rawDb.insert('daily_prices', {
        'symbol': 'LIVE',
        'date': _isoDate(liveOldDates[i]),
        'close': preSplit,
        'adj_close': preSplit,
        'volume': 1000000,
        'source': 'yahoo_chart_v8',
        'adj_fallback': 0,
        'updated_at': _isoDate(liveLast),
      });
    }
    final preSplitEnd = 200.0 * math.pow(1.03, liveOldDates.length - 1);
    for (final d in [liveOverlap, liveLast]) {
      await marketDb.rawDb.insert('daily_prices', {
        'symbol': 'LIVE',
        'date': _isoDate(d),
        'close': preSplitEnd,
        'adj_close': preSplitEnd,
        'volume': 1000000,
        'source': 'yahoo_chart_v8',
        'adj_fallback': 0,
        'updated_at': _isoDate(liveLast),
      });
    }

    // Restated Yahoo series: 2-for-1 split (/2) + 0.5% dividend restatement (*0.995)
    // => constant exact +3%/mo across completed months with ZERO fake cliff!
    const restateFactor = 0.5 * 0.995;
    final restatedHistory = <({DateTime date, double close, double? adjClose})>[
      for (var i = 0; i < liveOldDates.length; i++)
        (
          date: liveOldDates[i],
          close: 100.0 * math.pow(1.03, i),
          adjClose: 200.0 * math.pow(1.03, i) * restateFactor,
        ),
      (
        date: liveOverlap,
        close: preSplitEnd * 0.5,
        adjClose: preSplitEnd * restateFactor,
      ),
      (
        date: liveLast,
        close: preSplitEnd * 0.5,
        adjClose: preSplitEnd * restateFactor,
      ),
    ];

    final requestedRanges = <String>[];
    final mockClient = MockClient((req) async {
      final range = req.url.queryParameters['range']!;
      requestedRanges.add(range);
      if (range == '1mo') {
        return http.Response(
          _yahooPayload(restatedHistory.sublist(restatedHistory.length - 2)),
          200,
        );
      }
      return http.Response(_yahooPayload(restatedHistory), 200);
    });

    await SyncService.syncAll(
      db: marketDb.rawDb,
      client: mockClient,
      onProgress: (_) {},
    );
    expect(requestedRanges, ['1mo', 'max']);

    // Verify LIVE returns are smooth (+3%/mo) with zero -50% split cliff!
    final liveFund = await loadMarketDbTickerFromDb(
      marketDb,
      'LIVE',
      asOfDate: _isoDate(liveOldDates.last),
      referenceNowUtc: DateTime.utc(todayUtc.year + 1, 1, 1),
    );
    expect(liveFund, isNotNull);
    for (final pt in liveFund!.returns) {
      expect(pt.ret, closeTo(0.03, 1e-9));
    }

    // 3. Verify UI loader and headless CLI loader match identically on HIST
    //    with mid-month cutoff 2026-01-15 (dropping partial 2026-01).
    final uiHist = await loadMarketDbTickerFromDb(
      marketDb,
      'HIST',
      asOfDate: '2026-01-15',
      referenceNowUtc: DateTime.utc(2026, 2, 1),
    );
    expect(uiHist, isNotNull);
    expect(uiHist!.returns, hasLength(12));
    expect(uiHist.returns.last.date, '2025-12');
    expect(uiHist.provenance?.hasAdjustmentFallback, isTrue);
    expect(uiHist.provenance?.note, contains('Dropped incomplete trailing month 2026-01'));
    expect(uiHist.provenance?.note, contains('1 daily row(s) fell back'));

    final runner = HeadlessToolRunner(
      config: HeadlessDataConfig(dbPath: dbPath),
      referenceNowUtc: DateTime.utc(2026, 2, 1),
    );
    addTearDown(runner.close);

    // 4. Verify downstream portfolio_backtest matches exact ground truth!
    final bt = await runner.run(
      'portfolio_backtest',
      inputs: {
        'tickers': ['HIST'],
        'weightsPct': {'HIST': 100.0},
        'initialBalance': 10000.0,
        'benchmarkTicker': 'MKT',
        'asOfDate': '2026-01-15',
      },
    );
    final portfolio = bt.envelope.outputs!['portfolio'] as Map<String, dynamic>;
    final expectedFinal = 10000.0 * math.pow(1.02, 12);
    final expectedCagr = math.pow(1.02, 12).toDouble() - 1.0;
    expect(bt.envelope.outputs!['months'], 12);
    expect((portfolio['finalBalance'] as num).toDouble(), closeTo(expectedFinal, 1e-6));
    expect((portfolio['cagr'] as num).toDouble(), closeTo(expectedCagr, 1e-9));
    expect((portfolio['maxDrawdown'] as num).toDouble(), closeTo(0.0, 1e-12));
    expect(
      bt.envelope.warnings.any((w) => w.code == ToolWarningCodes.partialMonthDropped),
      isTrue,
    );

    // 5. Verify downstream factor_regression uses exact 12 completed months,
    //    excludes the +25% partial Jan 2026 spike, and matches exact OLS math!
    final fac = await runner.run(
      'factor_regression',
      inputs: {
        'ticker': 'HIST',
        'factorKeys': ['mkt_rf'],
        'asOfDate': '2026-01-15',
      },
    );
    expect(fac.envelope.outputs!['sampleSize'], 12);
    final rawFactors = jsonDecode(
      File('assets/data/factor_data.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final ff2025 = (rawFactors['FAMA_FRENCH_FACTORS'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .where((r) => (r['date'] as String).startsWith('2025-'))
        .toList();
    final xs = [for (final r in ff2025) (r['mkt_rf'] as num).toDouble()];
    final ys = [for (final r in ff2025) 0.02 - (r['rf'] as num).toDouble()];
    final meanX = xs.reduce((a, b) => a + b) / xs.length;
    final meanY = ys.reduce((a, b) => a + b) / ys.length;
    var cov = 0.0;
    var varX = 0.0;
    for (var i = 0; i < xs.length; i++) {
      final dx = xs[i] - meanX;
      cov += dx * (ys[i] - meanY);
      varX += dx * dx;
    }
    final expectedBeta = cov / varX;
    final expectedAlpha = meanY - expectedBeta * meanX;
    final loadings = fac.envelope.outputs!['loadings'] as List<dynamic>;
    final mktBeta = ((loadings.first as Map)['beta'] as num).toDouble();
    final alphaMonthly = (fac.envelope.outputs!['alphaMonthly'] as num).toDouble();
    expect(mktBeta, closeTo(expectedBeta, 1e-9));
    expect(alphaMonthly, closeTo(expectedAlpha, 1e-9));
    expect(
      fac.envelope.warnings.any((w) => w.code == ToolWarningCodes.partialMonthDropped),
      isTrue,
    );

    // Confirm UI loader series strictly matches CLI/headless provenance note & count.
    expect(fac.envelope.provenance?['hasAdjustmentFallback'], isTrue);
    final seriesProv = (fac.envelope.provenance?['series'] as Map?)?['HIST'] as Map?;
    expect(seriesProv?['observationCount'], uiHist.returns.length);
    expect(seriesProv?['note'], uiHist.provenance?.note);
  });
}

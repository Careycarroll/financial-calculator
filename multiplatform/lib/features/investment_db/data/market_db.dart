import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../services/diagnostics_log.dart';
import 'event_attribution_service.dart';
import 'spike_attribution_service.dart';

class CatalogItem {
  final String id;
  final String group;
  final String kind; // 'ticker' | 'fred'
  final String label;
  final double? lastPrice;
  final double? chg1dPct;
  final double? dollarVolM;
  final String? lastDate;

  const CatalogItem({
    required this.id,
    required this.group,
    required this.kind,
    required this.label,
    this.lastPrice,
    this.chg1dPct,
    this.dollarVolM,
    this.lastDate,
  });
}

class SeriesPoint {
  final String date;
  final double value;

  const SeriesPoint({required this.date, required this.value});
}

/// Series observations plus DB provenance metadata returned by
/// [MarketDb.getSeriesWithMeta].
class SeriesWithMeta {
  final List<SeriesPoint> points;
  final String source;
  final String? firstDate;
  final String? lastDate;
  final String? maxUpdatedAt;
  final int adjFallbackCount;

  const SeriesWithMeta({
    required this.points,
    required this.source,
    this.firstDate,
    this.lastDate,
    this.maxUpdatedAt,
    this.adjFallbackCount = 0,
  });

  bool get hasAdjFallback => adjFallbackCount > 0;
}

class OhlcvPoint {
  final String date;
  final double open;
  final double high;
  final double low;
  final double close;
  final double adjClose;
  final double volume;

  const OhlcvPoint({
    required this.date,
    required this.open,
    required this.high,
    required this.low,
    required this.close,
    required this.adjClose,
    required this.volume,
  });

  /// Effective split/dividend-adjusted series value used for indicators and lines.
  double get value => adjClose;
}

class CorrRow {
  final String symbolA;
  final String symbolB;
  final double latest;
  final double? prev;

  const CorrRow({
    required this.symbolA,
    required this.symbolB,
    required this.latest,
    this.prev,
  });

  double? get delta => prev == null ? null : latest - prev!;
}

class DbSummary {
  final String dbPath;
  final int tickers;
  final int fredSeries;
  final String? latestDate;

  const DbSummary({
    required this.dbPath,
    required this.tickers,
    required this.fredSeries,
    this.latestDate,
  });
}

class MarketDb {
  Database? _db;
  String? dbPath;
  bool? _hasAdjFallbackCol;

  bool get isOpen => _db != null;
  sqflite.Database get rawDb => _db!;

  /// Configures concurrency-safe SQLite pragmas using `rawQuery` so pragma
  /// result rows never fail under `sqflite_common_ffi`.
  static Future<void> configurePragmas(
    sqflite.Database db, {
    required bool writable,
  }) async {
    try {
      await db.rawQuery('PRAGMA busy_timeout = 5000');
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'MarketDb',
        'PRAGMA busy_timeout failed',
        e,
        isError: false,
      );
    }
    if (!writable) return;
    try {
      await db.rawQuery('PRAGMA journal_mode = WAL');
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'MarketDb',
        'PRAGMA journal_mode=WAL unavailable',
        e,
        isError: false,
      );
    }
  }

  Future<String> loadFredKey() async {
    if (dbPath == null) return '';
    try {
      final envFile = File(p.join(p.dirname(dbPath!), '.env'));
      if (!envFile.existsSync()) return '';
      for (final raw in await envFile.readAsLines()) {
        final line = raw.trim();
        if (line.startsWith('FRED_API_KEY=')) {
          return line.substring('FRED_API_KEY='.length).trim();
        }
      }
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'MarketDb',
        'Failed to read FRED_API_KEY from .env',
        e,
        isError: false,
      );
    }
    return '';
  }

  static Future<String?> findDatabasePath() async {
    final candidates = <String>[];
    try {
      final docs = await getApplicationDocumentsDirectory();
      candidates.add(p.join(docs.path, 'market_data.db'));
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'MarketDb',
        'Documents directory lookup failed',
        e,
        isError: false,
      );
    }

    if (Platform.isAndroid) {
      try {
        final ext = await getExternalStorageDirectory();
        if (ext != null) candidates.add(p.join(ext.path, 'market_data.db'));
      } catch (e) {
        DiagnosticsLog.reportRecoverable(
          'MarketDb',
          'External storage lookup failed',
          e,
          isError: false,
        );
      }
    }

    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    return null;
  }

  Future<bool> openAuto() async {
    if (Platform.isMacOS || Platform.isLinux || Platform.isWindows) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    final found = await findDatabasePath();
    if (found == null) return false;
    dbPath = found;
    _hasAdjFallbackCol = null;
    bool writable = true;
    if (Platform.isMacOS || Platform.isLinux || Platform.isWindows) {
      _db = await databaseFactory.openDatabase(
        found,
        options: OpenDatabaseOptions(readOnly: false),
      );
    } else {
      try {
        _db = await sqflite.openDatabase(found, readOnly: false);
      } catch (e) {
        DiagnosticsLog.reportRecoverable(
          'MarketDb',
          'Writable DB open failed; falling back to read-only',
          e,
          isError: false,
        );
        writable = false;
        _db = await sqflite.openDatabase(found, readOnly: true);
      }
    }
    await configurePragmas(_db!, writable: writable);
    await ensureProvenanceColumns();
    return true;
  }

  /// Opens an explicit SQLite file [path] with standard concurrency pragmas
  /// and additive provenance column migration. Useful for tests and CLI tools.
  Future<void> openAtPath(String path, {bool readOnly = false}) async {
    if (Platform.isMacOS || Platform.isLinux || Platform.isWindows) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    dbPath = path;
    _hasAdjFallbackCol = null;
    if (Platform.isMacOS || Platform.isLinux || Platform.isWindows) {
      _db = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(readOnly: readOnly),
      );
    } else {
      _db = await sqflite.openDatabase(path, readOnly: readOnly);
    }
    await configurePragmas(_db!, writable: !readOnly);
    if (!readOnly) {
      await ensureProvenanceColumns();
    }
  }

  /// Ensures additive provenance columns exist on pre-existing `market_data.db`
  /// files (safe no-op on read-only DBs or already-migrated schemas).
  Future<void> ensureProvenanceColumns() async {
    final db = _db;
    if (db == null) return;
    try {
      final cols = await db.rawQuery('PRAGMA table_info(daily_prices)');
      final names = {for (final r in cols) r['name']?.toString()};
      if (names.isEmpty) {
        // Table may be created later on this connection (e.g. openAtPath on new file).
        _hasAdjFallbackCol = null;
        return;
      }
      if (!names.contains('adj_fallback')) {
        await db.execute(
          'ALTER TABLE daily_prices ADD COLUMN adj_fallback INTEGER NOT NULL DEFAULT 0',
        );
      }
      _hasAdjFallbackCol = true;
    } catch (e) {
      // Read-only DB or older SQLite: leave schema untouched.
      DiagnosticsLog.reportRecoverable(
        'MarketDb',
        'Provenance column check skipped',
        e,
        isError: false,
      );
      _hasAdjFallbackCol ??= false;
    }
  }

  /// Creates a brand-new, app-owned market_data.db inside the app's documents directory
  /// and seeds the default core/tactical/benchmark tickers and 21 FRED series.
  Future<void> createNewDb() async {
    if (Platform.isMacOS || Platform.isLinux || Platform.isWindows) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    final docs = await getApplicationDocumentsDirectory();
    final target = p.join(docs.path, 'market_data.db');
    dbPath = target;
    _hasAdjFallbackCol = null;
    if (Platform.isMacOS || Platform.isLinux || Platform.isWindows) {
      _db = await databaseFactory.openDatabase(
        target,
        options: OpenDatabaseOptions(version: 1),
      );
    } else {
      _db = await sqflite.openDatabase(target, version: 1);
    }
    final db = _db!;
    await configurePragmas(db, writable: true);
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tickers (
        symbol          TEXT PRIMARY KEY,
        asset_class     TEXT NOT NULL DEFAULT 'equity',
        sleeve_eligible TEXT NOT NULL DEFAULT 'tier2_tactical',
        source          TEXT NOT NULL DEFAULT 'yfinance',
        active          INTEGER NOT NULL DEFAULT 1,
        added_at        TEXT NOT NULL,
        last_synced_at  TEXT,
        last_error      TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS daily_prices (
        symbol       TEXT NOT NULL,
        date         TEXT NOT NULL,
        open         REAL,
        high         REAL,
        low          REAL,
        close        REAL,
        adj_close    REAL,
        volume       REAL,
        source       TEXT NOT NULL DEFAULT 'yahoo_chart_v8',
        adj_fallback INTEGER NOT NULL DEFAULT 0,
        updated_at   TEXT NOT NULL,
        PRIMARY KEY (symbol, date)
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_daily_prices_date ON daily_prices(date)');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS fred_series (
        series_id       TEXT PRIMARY KEY,
        description     TEXT,
        active          INTEGER NOT NULL DEFAULT 1,
        added_at        TEXT NOT NULL,
        last_synced_at  TEXT,
        last_error      TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS fred_observations (
        series_id   TEXT NOT NULL,
        date        TEXT NOT NULL,
        value       REAL NOT NULL,
        updated_at  TEXT NOT NULL,
        PRIMARY KEY (series_id, date)
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_fred_obs_date ON fred_observations(date)');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS correlation_snapshots (
        as_of_date   TEXT NOT NULL,
        window_days  INTEGER NOT NULL,
        symbol_a     TEXT NOT NULL,
        symbol_b     TEXT NOT NULL,
        corr         REAL NOT NULL,
        updated_at   TEXT NOT NULL,
        PRIMARY KEY (as_of_date, window_days, symbol_a, symbol_b)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS fetch_log (
        id                 INTEGER PRIMARY KEY AUTOINCREMENT,
        run_utc            TEXT NOT NULL,
        kind               TEXT NOT NULL,
        symbols_attempted  INTEGER NOT NULL,
        rows_upserted      INTEGER NOT NULL,
        errors             INTEGER NOT NULL,
        notes              TEXT
      )
    ''');

    final now = DateTime.now().toUtc().toIso8601String();
    final seedTickers = [
      ('SMH', 'etf', 'tier1_core'),
      ('SHLD', 'etf', 'tier1_core'),
      ('DBMF', 'etf', 'tier1_core'),
      ('DXJ', 'etf', 'tier1_core'),
      ('GLDM', 'etf', 'tier1_core'),
      ('XLE', 'etf', 'tier1_core'),
      ('SGOV', 'etf', 'tier1_core'),
      ('BIL', 'etf', 'tier1_core'),
      ('COPX', 'etf', 'tier1_core'),
      ('XLU', 'etf', 'tier1_core'),
      ('XLI', 'etf', 'tier1_core'),
      ('QUAL', 'etf', 'tier1_core'),
      ('IGV', 'etf', 'tier1_core'),
      ('SPY', 'etf', 'tier1_core'),
      ('EFA', 'etf', 'tier1_core'),
      ('VXX', 'etf', 'tier2_tactical'),
      ('SVXY', 'etf', 'tier2_tactical'),
      ('SSO', 'etf', 'tier2_tactical'),
      ('TQQQ', 'etf', 'tier2_tactical'),
      ('HG=F', 'futures', 'benchmark_only'),
      ('GC=F', 'futures', 'benchmark_only'),
      ('PL=F', 'futures', 'benchmark_only'),
      ('CPER', 'etf', 'benchmark_only'),
      ('GLD', 'etf', 'benchmark_only'),
      ('^VIX', 'index_vol', 'benchmark_only'),
      ('^VIX3M', 'index_vol', 'benchmark_only'),
      ('^SKEW', 'index_vol', 'benchmark_only'),
      ('VOO', 'etf', 'benchmark_only'),
      ('QQQ', 'etf', 'benchmark_only'),
      ('IWM', 'etf', 'benchmark_only'),
      ('DIA', 'etf', 'benchmark_only'),
      ('VT', 'etf', 'benchmark_only'),
      ('VXUS', 'etf', 'benchmark_only'),
      ('AGG', 'etf', 'benchmark_only'),
      ('TLT', 'etf', 'benchmark_only'),
      ('SHY', 'etf', 'benchmark_only'),
    ];
    final seedFred = [
      ('DFII10', '10-Year Treasury Inflation-Indexed Security, Constant Maturity'),
      ('DGS2', '2-Year Treasury Constant Maturity Yield'),
      ('DGS10', '10-Year Treasury Constant Maturity Yield'),
      ('T10Y2Y', '10-Year minus 2-Year Treasury Spread'),
      ('FEDFUNDS', 'Effective Federal Funds Rate'),
      ('RRPONTSYD', 'Overnight Reverse Repurchase Agreements'),
      ('WTREGEN', 'U.S. Treasury General Account'),
      ('T10YIE', '10-Year Breakeven Inflation Rate'),
      ('T5YIFR', '5-Year, 5-Year Forward Inflation Expectation Rate'),
      ('CPIAUCSL', 'Consumer Price Index: All Items'),
      ('PCEPILFE', 'Core PCE Price Index'),
      ('ICSA', 'Initial Claims'),
      ('UNRATE', 'Unemployment Rate'),
      ('SAHMREALTIME', 'Real-time Sahm Rule Recession Indicator'),
      ('MANEMP', 'All Employees, Manufacturing'),
      ('INDPRO', 'Industrial Production Index'),
      ('BAMLH0A0HYM2', 'ICE BofA US High Yield Option-Adjusted Spread'),
      ('DTWEXBGS', 'Nominal Broad U.S. Dollar Index'),
      ('M2SL', 'M2 Money Supply'),
      ('WALCL', 'Federal Reserve Total Assets'),
      ('NFCI', 'Chicago Fed National Financial Conditions Index'),
      ('HOUST', 'Housing Starts: Total New Privately Owned'),
      ('PERMIT', 'Building Permits: New Private Housing Units'),
      ('CSUSHPINSA', 'S&P CoreLogic Case-Shiller U.S. National Home Price Index'),
      ('MORTGAGE30US', '30-Year Fixed Rate Mortgage Average in the US'),
      ('UMCSENT', 'University of Michigan: Consumer Sentiment'),
      ('RSAFS', 'Advance Retail Sales: Retail and Food Services'),
      ('PCE', 'Personal Consumption Expenditures'),
      ('PAYEMS', 'All Employees, Total Nonfarm Payrolls'),
      ('CIVPART', 'Labor Force Participation Rate'),
      ('CES0500000003', 'Average Hourly Earnings of All Employees, Total Private'),
      ('GDPC1', 'Real Gross Domestic Product'),
      ('T10Y3M', '10-Year minus 3-Month Treasury Spread'),
      ('SOFR', 'Secured Overnight Financing Rate'),
      ('STLFSI4', 'St. Louis Fed Financial Stress Index'),
    ];

    final batch = db.batch();
    for (final (sym, assetClass, sleeve) in seedTickers) {
      batch.insert(
        'tickers',
        {
          'symbol': sym,
          'asset_class': assetClass,
          'sleeve_eligible': sleeve,
          'source': 'yfinance',
          'active': 1,
          'added_at': now,
        },
        conflictAlgorithm: sqflite.ConflictAlgorithm.ignore,
      );
    }
    for (final (sid, desc) in seedFred) {
      batch.insert(
        'fred_series',
        {
          'series_id': sid,
          'description': desc,
          'active': 1,
          'added_at': now,
        },
        conflictAlgorithm: sqflite.ConflictAlgorithm.ignore,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<DbSummary> getSummary() async {
    final db = _db!;
    final t =
        sqflite.Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM tickers WHERE active = 1'),
        ) ??
        0;
    final f =
        sqflite.Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM fred_series WHERE active = 1',
          ),
        ) ??
        0;
    final maxRow = await db.rawQuery('SELECT MAX(date) AS d FROM daily_prices');
    final latest = maxRow.isNotEmpty ? maxRow.first['d'] as String? : null;
    return DbSummary(
      dbPath: dbPath ?? '',
      tickers: t,
      fredSeries: f,
      latestDate: latest,
    );
  }

  Future<void> ensureTickerLatestTable() async {
    final db = _db!;
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ticker_latest (
        symbol       TEXT PRIMARY KEY,
        last_date    TEXT,
        adj_close    REAL,
        chg_1d_pct   REAL,
        dollar_vol_m REAL
      )
    ''');
  }

  Future<void> rebuildTickerLatest() async {
    final db = _db!;
    await ensureTickerLatestTable();
    await db.execute('DELETE FROM ticker_latest');
    await db.execute('''
      INSERT INTO ticker_latest (symbol, last_date, adj_close, chg_1d_pct, dollar_vol_m)
      WITH ranked AS (
        SELECT
          symbol,
          date,
          adj_close,
          close,
          volume,
          ROW_NUMBER() OVER (PARTITION BY symbol ORDER BY date DESC) AS rn
        FROM daily_prices
        WHERE adj_close IS NOT NULL
      ),
      latest AS (SELECT * FROM ranked WHERE rn = 1),
      prev AS (SELECT symbol, adj_close AS prev_close FROM ranked WHERE rn = 2)
      SELECT
        l.symbol,
        l.date,
        l.adj_close,
        CASE
          WHEN p.prev_close IS NOT NULL AND p.prev_close != 0
          THEN ((l.adj_close / p.prev_close) - 1.0) * 100.0
          ELSE NULL
        END,
        (l.close * l.volume) / 1000000.0
      FROM latest l
      LEFT JOIN prev p ON p.symbol = l.symbol
    ''');
  }

  Future<List<CatalogItem>> getTickersFast() async {
    final db = _db!;
    final rows = await db.rawQuery('''
      SELECT symbol, asset_class, sleeve_eligible
      FROM tickers
      WHERE active = 1
      ORDER BY
        CASE sleeve_eligible
          WHEN 'tier1_core' THEN 1
          WHEN 'tier2_tactical' THEN 2
          WHEN 'benchmark_only' THEN 3
          WHEN 'tier1_challenger' THEN 4
          ELSE 5
        END,
        symbol
    ''');
    return rows
        .map(
          (r) => CatalogItem(
            id: r['symbol'] as String,
            group: r['sleeve_eligible'] as String,
            kind: 'ticker',
            label: r['asset_class'] as String? ?? '',
          ),
        )
        .toList();
  }

  Future<List<CatalogItem>> getTickers() async {
    final db = _db!;
    await ensureTickerLatestTable();
    final countRow = await db.rawQuery('SELECT COUNT(*) AS c FROM ticker_latest');
    final cacheCount = (countRow.first['c'] as num?)?.toInt() ?? 0;
    if (cacheCount == 0) {
      await rebuildTickerLatest();
    }
    final rows = await db.rawQuery('''
      SELECT
        t.symbol,
        t.asset_class,
        t.sleeve_eligible,
        l.adj_close,
        l.last_date,
        l.chg_1d_pct,
        l.dollar_vol_m
      FROM tickers t
      LEFT JOIN ticker_latest l ON l.symbol = t.symbol
      WHERE t.active = 1
      ORDER BY
        CASE t.sleeve_eligible
          WHEN 'tier1_core' THEN 1
          WHEN 'tier2_tactical' THEN 2
          WHEN 'benchmark_only' THEN 3
          WHEN 'tier1_challenger' THEN 4
          ELSE 5
        END,
        t.symbol
    ''');
    return rows
        .map(
          (r) => CatalogItem(
            id: r['symbol'] as String,
            group: r['sleeve_eligible'] as String,
            kind: 'ticker',
            label: r['asset_class'] as String? ?? '',
            lastPrice: (r['adj_close'] as num?)?.toDouble(),
            chg1dPct: (r['chg_1d_pct'] as num?)?.toDouble(),
            dollarVolM: (r['dollar_vol_m'] as num?)?.toDouble(),
            lastDate: r['last_date'] as String?,
          ),
        )
        .toList();
  }

  Future<List<CatalogItem>> getFredSeries() async {
    final db = _db!;
    final rows = await db.rawQuery('''
      SELECT series_id, description
      FROM fred_series
      WHERE active = 1
      ORDER BY series_id
    ''');
    return rows
        .map(
          (r) => CatalogItem(
            id: r['series_id'] as String,
            group: 'fred',
            kind: 'fred',
            label: r['description'] as String? ?? '',
          ),
        )
        .toList();
  }

  Future<List<SeriesPoint>> getSeries(
    String id,
    String kind, {
    String? asOfDate,
  }) async {
    final meta = await getSeriesWithMeta(id, kind, asOfDate: asOfDate);
    return meta.points;
  }

  /// Fetches a ticker or FRED series optionally trimmed to `date <= asOfDate`
  /// alongside source, ingest timestamp, and `adj_fallback` metadata.
  Future<SeriesWithMeta> getSeriesWithMeta(
    String id,
    String kind, {
    String? asOfDate,
  }) async {
    final db = _db!;
    final cutoff = (asOfDate != null && asOfDate.trim().isNotEmpty)
        ? asOfDate.trim()
        : null;
    if (kind == 'fred') {
      final rows = await db.rawQuery(
        cutoff == null
            ? 'SELECT date, value AS v, updated_at FROM fred_observations WHERE series_id = ? ORDER BY date'
            : 'SELECT date, value AS v, updated_at FROM fred_observations WHERE series_id = ? AND date <= ? ORDER BY date',
        cutoff == null ? [id] : [id, cutoff],
      );
      final pts = <SeriesPoint>[];
      String? maxUpdated;
      for (final r in rows) {
        pts.add(
          SeriesPoint(
            date: r['date'] as String,
            value: (r['v'] as num).toDouble(),
          ),
        );
        final u = r['updated_at'] as String?;
        if (u != null && (maxUpdated == null || u.compareTo(maxUpdated) > 0)) {
          maxUpdated = u;
        }
      }
      return SeriesWithMeta(
        points: pts,
        source: 'fred',
        firstDate: pts.isNotEmpty ? pts.first.date : null,
        lastDate: pts.isNotEmpty ? pts.last.date : null,
        maxUpdatedAt: maxUpdated,
      );
    }

    if (_hasAdjFallbackCol == null) {
      try {
        final cols = await db.rawQuery('PRAGMA table_info(daily_prices)');
        _hasAdjFallbackCol =
            cols.any((r) => r['name']?.toString() == 'adj_fallback');
      } catch (e) {
        DiagnosticsLog.reportRecoverable(
          'MarketDb',
          'table_info(daily_prices) failed',
          e,
          isError: false,
        );
        _hasAdjFallbackCol = false;
      }
    }
    final hasFallbackCol = _hasAdjFallbackCol!;

    final selectFallback =
        hasFallbackCol ? 'adj_fallback' : '0 AS adj_fallback';
    final rows = await db.rawQuery(
      cutoff == null
          ? 'SELECT date, adj_close AS v, source, updated_at, $selectFallback FROM daily_prices WHERE symbol = ? AND adj_close IS NOT NULL ORDER BY date'
          : 'SELECT date, adj_close AS v, source, updated_at, $selectFallback FROM daily_prices WHERE symbol = ? AND adj_close IS NOT NULL AND date <= ? ORDER BY date',
      cutoff == null ? [id] : [id, cutoff],
    );

    final pts = <SeriesPoint>[];
    final sources = <String>{};
    String? maxUpdated;
    int fallbackCount = 0;
    for (final r in rows) {
      pts.add(
        SeriesPoint(
          date: r['date'] as String,
          value: (r['v'] as num).toDouble(),
        ),
      );
      final s = r['source'] as String?;
      if (s != null && s.trim().isNotEmpty) sources.add(s.trim());
      final u = r['updated_at'] as String?;
      if (u != null && (maxUpdated == null || u.compareTo(maxUpdated) > 0)) {
        maxUpdated = u;
      }
      final fb = (r['adj_fallback'] as num?)?.toInt() ?? 0;
      if (fb != 0) fallbackCount++;
    }
    final resolvedSource = sources.isEmpty
        ? 'unknown'
        : (sources.length == 1
            ? sources.first
            : (sources.toList()..sort()).join('+'));
    return SeriesWithMeta(
      points: pts,
      source: resolvedSource,
      firstDate: pts.isNotEmpty ? pts.first.date : null,
      lastDate: pts.isNotEmpty ? pts.last.date : null,
      maxUpdatedAt: maxUpdated,
      adjFallbackCount: fallbackCount,
    );
  }

  /// Loads OHLCV history for [symbol], scaling open/high/low by `adj_close / close`
  /// when both are positive so candles stay consistent with adjusted indicators.
  Future<List<OhlcvPoint>> getOhlcvSeries(String symbol) async {
    final db = _db!;
    final rows = await db.rawQuery(
      '''
      SELECT date, open, high, low, close, adj_close, volume
      FROM daily_prices
      WHERE symbol = ? AND (adj_close IS NOT NULL OR close IS NOT NULL)
      ORDER BY date
      ''',
      [symbol],
    );
    return rows.map((r) {
      final rawClose = (r['close'] as num?)?.toDouble();
      final rawAdj = (r['adj_close'] as num?)?.toDouble();
      final close = rawClose ?? rawAdj ?? 0.0;
      final adjClose = rawAdj ?? rawClose ?? 0.0;
      final scale = (rawClose != null && rawClose > 0 && rawAdj != null && rawAdj > 0)
          ? rawAdj / rawClose
          : 1.0;
      final openRaw = (r['open'] as num?)?.toDouble() ?? close;
      final highRaw = (r['high'] as num?)?.toDouble() ?? mathMax3(openRaw, close, close);
      final lowRaw = (r['low'] as num?)?.toDouble() ?? mathMin3(openRaw, close, close);
      final scaledOpen = openRaw * scale;
      final scaledClose = adjClose;
      final scaledHigh = mathMax3(highRaw * scale, scaledOpen, scaledClose);
      final scaledLow = mathMin3(lowRaw * scale, scaledOpen, scaledClose);
      final vol = (r['volume'] as num?)?.toDouble() ?? 0.0;
      return OhlcvPoint(
        date: r['date'] as String,
        open: scaledOpen,
        high: scaledHigh,
        low: scaledLow,
        close: scaledClose,
        adjClose: adjClose,
        volume: vol.isFinite && vol > 0 ? vol : 0.0,
      );
    }).toList();
  }

  static double mathMax3(double a, double b, double c) =>
      a >= b ? (a >= c ? a : c) : (b >= c ? b : c);

  static double mathMin3(double a, double b, double c) =>
      a <= b ? (a <= c ? a : c) : (b <= c ? b : c);

  Future<(String, List<CorrRow>)> getCorrelations(int windowDays) async {
    final db = _db!;
    final dateRows = await db.rawQuery(
      'SELECT DISTINCT as_of_date FROM correlation_snapshots WHERE window_days = ? ORDER BY as_of_date DESC LIMIT 2',
      [windowDays],
    );
    if (dateRows.isEmpty) return ('No snapshots', <CorrRow>[]);
    final latestDt = dateRows[0]['as_of_date'] as String;
    final prevDt = dateRows.length > 1
        ? dateRows[1]['as_of_date'] as String
        : null;
    final prevMap = <String, double>{};
    if (prevDt != null) {
      final pr = await db.rawQuery(
        'SELECT symbol_a, symbol_b, corr FROM correlation_snapshots WHERE window_days = ? AND as_of_date = ?',
        [windowDays, prevDt],
      );
      for (final r in pr) {
        prevMap['${r['symbol_a']}|${r['symbol_b']}'] = (r['corr'] as num)
            .toDouble();
      }
    }
    final lr = await db.rawQuery(
      'SELECT symbol_a, symbol_b, corr FROM correlation_snapshots WHERE window_days = ? AND as_of_date = ? AND symbol_a != symbol_b ORDER BY corr DESC',
      [windowDays, latestDt],
    );
    final rows = lr.map((r) {
      final a = r['symbol_a'] as String;
      final b = r['symbol_b'] as String;
      return CorrRow(
        symbolA: a,
        symbolB: b,
        latest: (r['corr'] as num).toDouble(),
        prev: prevMap['$a|$b'],
      );
    }).toList();
    return ('$latestDt vs ${prevDt ?? '—'}', rows);
  }

  Future<void> _ensureSpikeNotesTable() async {
    final db = _db;
    if (db == null) return;
    await db.execute('''
      CREATE TABLE IF NOT EXISTS spike_notes (
        symbol     TEXT NOT NULL,
        date       TEXT NOT NULL,
        tag        TEXT NOT NULL,
        note       TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        PRIMARY KEY (symbol, date)
      )
    ''');
  }

  Future<List<SpikeNote>> getSpikeNotes(String symbol) async {
    final db = _db;
    if (db == null) return [];
    await _ensureSpikeNotesTable();
    final rows = await db.query(
      'spike_notes',
      where: 'symbol = ?',
      whereArgs: [symbol],
      orderBy: 'date DESC',
    );
    return rows
        .map(
          (r) => SpikeNote(
            symbol: r['symbol'] as String,
            date: r['date'] as String,
            tag: r['tag'] as String,
            note: r['note'] as String,
            updatedAt: r['updated_at'] as String,
          ),
        )
        .toList();
  }

  Future<void> upsertSpikeNote({
    required String symbol,
    required String date,
    required String tag,
    required String note,
  }) async {
    final db = _db;
    if (db == null) return;
    await _ensureSpikeNotesTable();
    await db.insert(
      'spike_notes',
      {
        'symbol': symbol,
        'date': date,
        'tag': tag,
        'note': note.trim(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: sqflite.ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteSpikeNote(String symbol, String date) async {
    final db = _db;
    if (db == null) return;
    await _ensureSpikeNotesTable();
    await db.delete(
      'spike_notes',
      where: 'symbol = ? AND date = ?',
      whereArgs: [symbol, date],
    );
  }

  Future<void> _ensureMarketEventsTable() async {
    final db = _db;
    if (db == null) return;
    await db.execute('''
      CREATE TABLE IF NOT EXISTS market_events (
        symbol     TEXT NOT NULL,
        date       TEXT NOT NULL,
        kind       TEXT NOT NULL,
        title      TEXT NOT NULL,
        detail     TEXT NOT NULL DEFAULT '',
        url        TEXT,
        source     TEXT NOT NULL,
        fetched_at TEXT NOT NULL,
        PRIMARY KEY (symbol, date, kind, title)
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_market_events_sym_date ON market_events(symbol, date)',
    );
  }

  Future<List<StoredMarketEvent>> getMarketEvents(
    String symbol, {
    String? startDate,
    String? endDate,
    bool includeMacro = false,
  }) async {
    final db = _db;
    if (db == null) return const [];
    await _ensureMarketEventsTable();
    final sym = symbol.trim().toUpperCase();
    final whereParts = <String>[
      includeMacro ? '(symbol = ? OR symbol = ?)' : 'symbol = ?',
    ];
    final args = <Object?>[
      sym,
      if (includeMacro) EventAttributionService.macroSymbol,
    ];
    if (startDate != null && startDate.isNotEmpty) {
      whereParts.add('date >= ?');
      args.add(startDate);
    }
    if (endDate != null && endDate.isNotEmpty) {
      whereParts.add('date <= ?');
      args.add(endDate);
    }
    final rows = await db.query(
      'market_events',
      where: whereParts.join(' AND '),
      whereArgs: args,
      orderBy: 'date DESC',
    );
    return [
      for (final r in rows)
        StoredMarketEvent(
          symbol: r['symbol'] as String,
          date: r['date'] as String,
          kind: TimelineEventKind.fromNameOrFallback(r['kind'] as String?),
          title: r['title'] as String,
          detail: (r['detail'] as String?) ?? '',
          url: r['url'] as String?,
          source: (r['source'] as String?) ?? 'unknown',
          fetchedAt: (r['fetched_at'] as String?) ?? '',
        ),
    ];
  }

  Future<void> upsertMarketEvents(List<StoredMarketEvent> events) async {
    final db = _db;
    if (db == null || events.isEmpty) return;
    await _ensureMarketEventsTable();
    final batch = db.batch();
    for (final e in events) {
      batch.insert(
        'market_events',
        {
          'symbol': e.symbol.trim().toUpperCase(),
          'date': e.date,
          'kind': e.kind.name,
          'title': e.title,
          'detail': e.detail,
          'url': e.url,
          'source': e.source,
          'fetched_at': e.fetchedAt,
        },
        conflictAlgorithm: sqflite.ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<DateTime?> lastEventSyncAt(String symbol) async {
    final db = _db;
    if (db == null) return null;
    await _ensureMarketEventsTable();
    final rows = await db.rawQuery(
      'SELECT MAX(fetched_at) AS ts FROM market_events WHERE symbol = ?',
      [symbol.trim().toUpperCase()],
    );
    final raw = rows.isNotEmpty ? rows.first['ts'] as String? : null;
    return raw == null ? null : DateTime.tryParse(raw);
  }
}

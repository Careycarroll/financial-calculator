import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../engine/adapters/balance_sheet_json_adapter.dart';
import '../engine/adapters/black_litterman_json_adapter.dart';
import '../engine/adapters/capm_json_adapter.dart';
import '../engine/adapters/dca_json_adapter.dart';
import '../engine/adapters/dynamic_withdrawal_json_adapter.dart';
import '../engine/adapters/factor_json_adapter.dart';
import '../engine/adapters/factor_xray_json_adapter.dart';
import '../engine/adapters/fixed_income_json_adapter.dart';
import '../engine/adapters/fx_decomposition_json_adapter.dart';
import '../engine/adapters/manager_performance_json_adapter.dart';
import '../engine/adapters/monte_carlo_json_adapter.dart';
import '../engine/adapters/options_stress_json_adapter.dart';
import '../engine/adapters/pca_json_adapter.dart';
import '../engine/adapters/portfolio_backtest_json_adapter.dart';
import '../engine/adapters/portfolio_optimizer_json_adapter.dart';
import '../engine/adapters/regime_switching_json_adapter.dart';
import '../engine/adapters/retirement_fire_json_adapter.dart';
import '../engine/adapters/roth_traditional_json_adapter.dart';
import '../engine/adapters/social_security_json_adapter.dart';
import '../engine/adapters/synthetic_benchmark_json_adapter.dart';
import '../engine/adapters/tactical_allocation_json_adapter.dart';
import '../engine/adapters/tail_risk_json_adapter.dart';
import '../engine/adapters/tax_location_json_adapter.dart';
import '../engine/adapters/tax_loss_harvesting_json_adapter.dart';
import '../engine/adapters/tax_phase2_json_adapter.dart';
import '../engine/adapters/tips_ladder_json_adapter.dart';
import '../engine/adapters/trading_friction_json_adapter.dart';
import '../engine/adapters/tvm_loan_json_adapter.dart';
import '../engine/adapters/valuation_json_adapter.dart';
import '../engine/capm_engine.dart';
import '../engine/csv_ticker_parser.dart';
import '../engine/factor_engine.dart';
import '../engine/monthly_return_aggregator.dart';
import '../models/assumption_auditor.dart';
import '../models/cross_engine_sanity.dart';
import '../models/market_data_snapshot.dart';
import '../models/run_diff.dart';
import '../models/run_memo_exporter.dart';
import '../models/series_provenance.dart';
import '../models/tool_io_envelope.dart';
import '../models/tool_schema_registry.dart';
import '../navigation/deep_link.dart';
import 'pipeline_runner.dart';
import 'workspace_reader.dart';
import 'workspace_writer.dart';

/// Configuration for pluggable headless market-data sources (#231).
class HeadlessDataConfig {
  final String? dbPath;
  final String? factorDataPath;
  final String? dataDir;
  final String? prefsJsonPath;
  final String? inboxPath;
  final String? openUrlBase;

  const HeadlessDataConfig({
    this.dbPath,
    this.factorDataPath,
    this.dataDir,
    this.prefsJsonPath,
    this.inboxPath,
    this.openUrlBase,
  });

  factory HeadlessDataConfig.fromEnv({
    String? dbPath,
    String? factorDataPath,
    String? dataDir,
    String? prefsJsonPath,
    String? inboxPath,
    String? openUrlBase,
  }) {
    final env = Platform.environment;
    return HeadlessDataConfig(
      dbPath: _nonEmpty(dbPath) ?? _nonEmpty(env['FC_MARKET_DB']),
      factorDataPath:
          _nonEmpty(factorDataPath) ?? _nonEmpty(env['FC_FACTOR_DATA']),
      dataDir: _nonEmpty(dataDir) ?? _nonEmpty(env['FC_DATA_DIR']),
      prefsJsonPath:
          _nonEmpty(prefsJsonPath) ?? _nonEmpty(env['FC_PREFS_JSON']),
      inboxPath: _nonEmpty(inboxPath) ?? _nonEmpty(env['FC_MCP_INBOX']),
      openUrlBase:
          _nonEmpty(openUrlBase) ?? _nonEmpty(env['FC_OPEN_URL_BASE']),
    );
  }

  static String? _nonEmpty(String? v) {
    if (v == null) return null;
    final t = v.trim();
    return t.isEmpty ? null : t;
  }
}

/// Structured result produced by [HeadlessToolRunner.run].
class HeadlessRunResult {
  final ToolIoEnvelope envelope;
  final AuditReport audit;
  final String? memoMarkdown;
  final List<String> loaderNotes;
  final String? openUrl;

  const HeadlessRunResult({
    required this.envelope,
    required this.audit,
    this.memoMarkdown,
    this.loaderNotes = const [],
    this.openUrl,
  });

  Map<String, dynamic> toJson() => {
        'envelope': envelope.toJson(),
        'audit': audit.toJson(),
        if (openUrl != null) 'openUrl': openUrl,
        if (loaderNotes.isNotEmpty) 'loaderNotes': loaderNotes,
        if (memoMarkdown != null) 'memoMarkdown': memoMarkdown,
      };
}

/// Pure-Dart calculation dispatcher shared by the headless CLI and stdio MCP
/// server (#231). Has zero Flutter or `path_provider` dependencies.
class HeadlessToolRunner {
  final HeadlessDataConfig config;
  final DateTime? referenceNowUtc;
  FactorDataset? _dataset;
  Database? _db;
  bool? _hasFallbackCol;
  bool _dbInitAttempted = false;
  String? _dbUnavailableReason;

  HeadlessToolRunner({
    this.config = const HeadlessDataConfig(),
    this.referenceNowUtc,
  });

  Future<void> close() async {
    try {
      await _db?.close();
    } catch (_) {}
    _db = null;
    _hasFallbackCol = null;
  }

  /// Resolves and parses the bundled `factor_data.json` dataset.
  /// Builds ordered candidate paths for `assets/data/factor_data.json`,
  /// including executable-relative locations for bundled desktop CLI installs.
  static List<String> datasetCandidatePaths({
    String? factorDataPath,
    String? currentDir,
    String? resolvedExecutable,
    Uri? scriptUri,
  }) {
    final cwd = currentDir ?? Directory.current.path;
    final candidates = <String>[
      if (factorDataPath != null && factorDataPath.isNotEmpty) factorDataPath,
      p.join(cwd, 'assets', 'data', 'factor_data.json'),
      p.join(cwd, 'multiplatform', 'assets', 'data', 'factor_data.json'),
    ];
    if (resolvedExecutable != null && resolvedExecutable.isNotEmpty) {
      final exeDir = p.dirname(resolvedExecutable);
      candidates.add(
        p.normalize(p.join(exeDir, '..', 'assets', 'data', 'factor_data.json')),
      );
      candidates.add(
        p.normalize(p.join(exeDir, 'assets', 'data', 'factor_data.json')),
      );
    }
    if (scriptUri != null) {
      try {
        final scriptDir = File.fromUri(scriptUri).parent.path;
        candidates.add(
          p.normalize(
            p.join(scriptDir, '..', 'assets', 'data', 'factor_data.json'),
          ),
        );
      } catch (_) {}
    }
    return candidates;
  }

  Future<FactorDataset> loadDataset() async {
    if (_dataset != null) return _dataset!;
    String? resolvedExe;
    try {
      resolvedExe = Platform.resolvedExecutable;
    } catch (_) {}
    Uri? scriptUri;
    try {
      scriptUri = Platform.script;
    } catch (_) {}

    final candidates = datasetCandidatePaths(
      factorDataPath: config.factorDataPath,
      currentDir: Directory.current.path,
      resolvedExecutable: resolvedExe,
      scriptUri: scriptUri,
    );

    for (final path in candidates) {
      final file = File(path);
      if (file.existsSync()) {
        final raw = await file.readAsString();
        _dataset = FactorDataset.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
        return _dataset!;
      }
    }
    throw StateError(
      'Could not locate assets/data/factor_data.json. Pass --factor-data <path> or set FC_FACTOR_DATA.',
    );
  }

  Future<Database?> _openDbIfConfigured(List<String> notes) async {
    if (_dbInitAttempted) {
      if (_dbUnavailableReason != null) notes.add(_dbUnavailableReason!);
      return _db;
    }
    _dbInitAttempted = true;
    final path = config.dbPath;
    if (path == null) return null;
    if (!File(path).existsSync()) {
      _dbUnavailableReason = 'Market DB not found at "$path"; falling back.';
      notes.add(_dbUnavailableReason!);
      return null;
    }
    try {
      sqfliteFfiInit();
      _db = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(readOnly: true),
      );
      _hasFallbackCol = null;
      try {
        await _db!.rawQuery('PRAGMA busy_timeout = 5000');
      } catch (_) {}
      return _db;
    } catch (e) {
      _dbUnavailableReason =
          'SQLite unavailable for "$path" ($e); falling back to bundled/CSV data.';
      notes.add(_dbUnavailableReason!);
      return null;
    }
  }

  Future<FactorFund?> _loadFundFromDb(
    String symbol, {
    String? asOfDate,
    bool includePartialTrailingMonth = false,
    required List<String> notes,
    required List<ToolWarning> loaderWarnings,
  }) async {
    final db = await _openDbIfConfigured(notes);
    if (db == null) return null;
    final sym = symbol.trim().toUpperCase();
    final cutoff = normalizeAsOfDailyCutoff(asOfDate);

    if (_hasFallbackCol == null) {
      try {
        final cols = await db.rawQuery('PRAGMA table_info(daily_prices)');
        _hasFallbackCol =
            cols.any((r) => r['name']?.toString() == 'adj_fallback');
      } catch (_) {
        _hasFallbackCol = false;
      }
    }
    final selectFallback =
        _hasFallbackCol! ? 'adj_fallback' : '0 AS adj_fallback';

    final rows = await db.rawQuery(
      cutoff == null
          ? 'SELECT date, adj_close AS v, source, updated_at, $selectFallback FROM daily_prices WHERE symbol = ? AND adj_close IS NOT NULL ORDER BY date'
          : 'SELECT date, adj_close AS v, source, updated_at, $selectFallback FROM daily_prices WHERE symbol = ? AND adj_close IS NOT NULL AND date <= ? ORDER BY date',
      cutoff == null ? [sym] : [sym, cutoff],
    );
    if (rows.length < 2) return null;

    final bars = <({String date, double value})>[];
    final sources = <String>{};
    String? maxUpdated;
    var fallbackCount = 0;
    for (final r in rows) {
      final d = r['date'] as String;
      final v = (r['v'] as num).toDouble();
      bars.add((date: d, value: v));
      final s = r['source'] as String?;
      if (s != null && s.trim().isNotEmpty) sources.add(s.trim());
      final u = r['updated_at'] as String?;
      if (u != null && (maxUpdated == null || u.compareTo(maxUpdated) > 0)) {
        maxUpdated = u;
      }
      if (((r['adj_fallback'] as num?)?.toInt() ?? 0) != 0) fallbackCount++;
    }

    final agg = aggregateDailyToMonthlyReturns(
      bars,
      asOfDate: asOfDate,
      includePartialTrailingMonth: includePartialTrailingMonth,
      referenceNowUtc: referenceNowUtc,
    );
    final returns = agg.returns;
    if (returns.isEmpty) return null;

    if (agg.droppedPartialMonth != null) {
      final msg =
          '$sym: dropped incomplete trailing month ${agg.droppedPartialMonth}.';
      notes.add(msg);
      loaderWarnings.add(
        ToolWarning(
          code: ToolWarningCodes.partialMonthDropped,
          message: msg,
          field: sym,
        ),
      );
    } else if (agg.usedPartialTrailingMonth &&
        agg.partialTrailingMonth != null) {
      final msg =
          '$sym: includes incomplete trailing month ${agg.partialTrailingMonth} (opt-in).';
      notes.add(msg);
      loaderWarnings.add(
        ToolWarning(
          code: ToolWarningCodes.partialMonthIncluded,
          message: msg,
          field: sym,
        ),
      );
    }

    final src = sources.isEmpty
        ? 'unknown'
        : (sources.length == 1
            ? sources.first
            : (sources.toList()..sort()).join('+'));
    final note = buildMarketDbProvenanceNote(
      source: src,
      adjFallbackCount: fallbackCount,
      aggregation: agg,
    );
    return FactorFund(
      ticker: sym,
      name: '$sym (Market DB)',
      returns: returns,
      provenance: SeriesProvenance(
        source: src,
        adjustmentType: PriceAdjustmentType.totalReturnAdj,
        asOfDate: normalizeAsOfYm(asOfDate),
        firstDate: returns.first.date,
        lastDate: returns.last.date,
        fetchedAt: maxUpdated,
        observationCount: returns.length,
        hasAdjustmentFallback: fallbackCount > 0,
        vintageStatus: DataVintageStatus.latestRevised,
        note: note,
      ),
    );
  }

  Future<FactorFund?> _loadFundFromCsvDir(String symbol) async {
    final dirPath = config.dataDir;
    if (dirPath == null) return null;
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return null;
    final sym = symbol.trim().toUpperCase();
    final lower = sym.toLowerCase();
    final candidates = [
      '$sym.csv',
      '$lower.csv',
      '$lower.us.txt',
      '$sym.txt',
      '$lower.txt',
    ];
    for (final name in candidates) {
      final file = File(p.join(dirPath, name));
      if (file.existsSync()) {
        final text = await file.readAsString();
        return parseCsvToFactorFund(
          text,
          filename: file.path,
          tickerOverride: sym,
          nameOverride: '$sym (Local Data)',
          source: 'local_folder',
        );
      }
    }
    return null;
  }

  Map<String, FactorFund> _parseInlineSeries(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, FactorFund>{};
    for (final entry in raw.entries) {
      final sym = entry.key.toString().trim().toUpperCase();
      final list = entry.value;
      if (sym.isEmpty || list is! List) continue;
      final returns = <MonthlyReturnPoint>[];
      for (final item in list) {
        if (item is Map && item['date'] != null && item['ret'] is num) {
          returns.add(
            MonthlyReturnPoint(
              date: item['date'].toString(),
              ret: (item['ret'] as num).toDouble(),
            ),
          );
        }
      }
      if (returns.isEmpty) continue;
      returns.sort((a, b) => a.date.compareTo(b.date));
      out[sym] = FactorFund(
        ticker: sym,
        name: '$sym (Inline JSON)',
        returns: returns,
        provenance: SeriesProvenance(
          source: 'inline_json',
          adjustmentType: PriceAdjustmentType.unknown,
          firstDate: returns.first.date,
          lastDate: returns.last.date,
          observationCount: returns.length,
          vintageStatus: DataVintageStatus.unknown,
        ),
      );
    }
    return out;
  }

  FactorFund _mktProxy(List<FactorObservation> series) {
    return FactorFund(
      ticker: 'MKT',
      name: 'Broad Market (FF Mkt-RF + RF)',
      returns: [
        for (final pt in series)
          MonthlyReturnPoint(date: pt.date, ret: pt.mktRf + pt.rf),
      ],
      provenance: SeriesProvenance(
        source: 'bundled_json',
        adjustmentType: PriceAdjustmentType.macroLevel,
        firstDate: series.isNotEmpty ? series.first.date : null,
        lastDate: series.isNotEmpty ? series.last.date : null,
        observationCount: series.length,
        vintageStatus: DataVintageStatus.frozenSnapshot,
        note: 'Derived from Fama-French MKT-RF + RF',
      ),
    );
  }

  Future<FactorFund?> _resolveOne(
    String rawSymbol, {
    required FactorDataset ds,
    required Map<String, FactorFund> inlineFunds,
    required String? asOfDateRaw,
    required String? asOfYm,
    required bool includePartialTrailingMonth,
    required List<String> notes,
    required List<ToolWarning> loaderWarnings,
  }) async {
    final sym = rawSymbol.trim().toUpperCase();
    if (sym.isEmpty) return null;
    if (inlineFunds.containsKey(sym)) {
      return trimFactorFundAsOf(inlineFunds[sym]!, asOfYm);
    }
    if (sym == 'MKT') {
      return trimFactorFundAsOf(_mktProxy(ds.factorSeries), asOfYm);
    }
    final dbFund = await _loadFundFromDb(
      sym,
      asOfDate: asOfDateRaw,
      includePartialTrailingMonth: includePartialTrailingMonth,
      notes: notes,
      loaderWarnings: loaderWarnings,
    );
    if (dbFund != null) return trimFactorFundAsOf(dbFund, asOfYm);

    for (final f in ds.preloadedFunds) {
      if (f.ticker.toUpperCase() == sym) {
        return trimFactorFundAsOf(f, asOfYm);
      }
    }
    final csvFund = await _loadFundFromCsvDir(sym);
    if (csvFund != null) return trimFactorFundAsOf(csvFund, asOfYm);
    return null;
  }

  String? _computeSnapshotId(
    List<FactorFund> funds, {
    List<FactorObservation>? factorSeries,
    String? asOfYm,
  }) {
    final series = <String, List<({String date, double value})>>{};
    var latest = '';
    for (final f in funds) {
      if (f.returns.isEmpty) continue;
      final key = f.ticker.trim().toUpperCase();
      series[key] = [
        for (final p in f.returns) (date: p.date, value: p.ret),
      ];
      for (final p in f.returns) {
        if (p.date.compareTo(latest) > 0) latest = p.date;
      }
    }
    if (factorSeries != null && factorSeries.isNotEmpty) {
      series['__FF_MKT_RF__'] = [
        for (final o in factorSeries) (date: o.date, value: o.mktRf),
      ];
      series['__FF_RF__'] = [
        for (final o in factorSeries) (date: o.date, value: o.rf),
      ];
      for (final o in factorSeries) {
        if (o.date.compareTo(latest) > 0) latest = o.date;
      }
    }
    if (series.isEmpty) return null;
    final anchor = asOfYm ?? latest;
    if (anchor.isEmpty) return null;
    final snap = MarketDataSnapshot.freeze(asOfDate: anchor, series: series);
    return snap.series.values.any((pts) => pts.isNotEmpty)
        ? snap.snapshotId
        : null;
  }

  /// Executes one of the 24 registered deterministic calculation adapters.
  Future<HeadlessRunResult> run(
    String toolId, {
    Map<String, dynamic>? inputs,
    ToolIoEnvelope? envelope,
    String? asOfDateOverride,
    bool includeMemo = false,
  }) async {
    final normalizedTool = toolId.trim();
    final notes = <String>[];
    final baseEnv = envelope ??
        ToolIoEnvelope.now(
          tool: normalizedTool,
          seed: (inputs?['seed'] as num?)?.toInt(),
          asOfDate: asOfDateOverride ?? (inputs?['asOfDate'] as String?),
          inputs: inputs ?? const {},
        );
    final effectiveInputs = Map<String, dynamic>.from(baseEnv.inputs);
    final asOfDateRaw = (asOfDateOverride ??
            baseEnv.asOfDate ??
            (effectiveInputs['asOfDate'] as String?))
        ?.trim();
    final asOfYm = normalizeAsOfYm(asOfDateRaw);
    final includePartialTrailingMonth =
        effectiveInputs['includePartialTrailingMonth'] == true;
    final loaderWarnings = <ToolWarning>[];

    // Strip verbose inlineSeries from echoed envelope inputs so runId/memos stay clean.
    final inlineFunds = _parseInlineSeries(effectiveInputs.remove('inlineSeries'));

    ToolIoEnvelope outputEnv;
    switch (normalizedTool) {
      case 'monte_carlo':
        final env = ToolIoEnvelope.now(
          tool: 'monte_carlo',
          seed: baseEnv.seed ?? (effectiveInputs['seed'] as num?)?.toInt() ?? 42,
          dataSnapshotId: baseEnv.dataSnapshotId,
          asOfDate: asOfYm,
          inputs: effectiveInputs,
        );
        outputEnv = runMonteCarloFromEnvelope(env);
        break;

      case 'balance_sheet':
      case 'dynamic_withdrawal':
      case 'fixed_income':
      case 'fx_decomposition':
      case 'options_stress':
      case 'regime_switching':
      case 'retirement_fire':
      case 'roth_traditional':
      case 'social_security':
      case 'tax_location':
      case 'tax_loss_harvesting':
      case 'tax_phase2':
      case 'tips_ladder':
      case 'trading_friction':
      case 'tvm_loan':
      case 'valuation':
        outputEnv = _runScalarAdapter(
          normalizedTool,
          ToolIoEnvelope.now(
            tool: normalizedTool,
            seed: (normalizedTool == 'dynamic_withdrawal' ||
                    normalizedTool == 'regime_switching')
                ? (baseEnv.seed ??
                    (effectiveInputs['seed'] as num?)?.toInt() ??
                    42)
                : baseEnv.seed,
            dataSnapshotId: baseEnv.dataSnapshotId,
            asOfDate: asOfYm,
            inputs: effectiveInputs,
          ),
        );
        break;

      case 'synthetic_benchmark':
        final kindStr = (effectiveInputs['kind'] as String?) ??
            ((effectiveInputs['spec'] is Map)
                ? ((effectiveInputs['spec'] as Map)['kind'] as String?)
                : null);
        final needsUniverse = kindStr != 'inflationPlusSpread' &&
            kindStr != 'riskFreePlusSpread';
        final ds = await loadDataset();
        final resolved = <FactorFund>[];
        if (needsUniverse ||
            (effectiveInputs['tickers'] is List &&
                (effectiveInputs['tickers'] as List).isNotEmpty)) {
          final requestedTickers = _extractTickers(effectiveInputs, ds);
          final missing = <String>[];
          for (final t in requestedTickers) {
            final f = await _resolveOne(
              t,
              ds: ds,
              inlineFunds: inlineFunds,
              asOfDateRaw: asOfDateRaw,
              asOfYm: asOfYm,
              includePartialTrailingMonth: includePartialTrailingMonth,
              notes: notes,
              loaderWarnings: loaderWarnings,
            );
            if (f != null) {
              resolved.add(f);
            } else {
              missing.add(t);
            }
          }
          if (missing.isNotEmpty) {
            notes.add('Unresolved tickers skipped: ${missing.join(', ')}');
          }
          if (needsUniverse && resolved.isEmpty) {
            throw FormatException(
              'No tickers could be resolved from requested list ${requestedTickers.join(', ')}.',
            );
          }
        }
        outputEnv = _runWave4cSeriesAdapter(
          normalizedTool,
          resolved: resolved,
          ds: ds,
          effectiveInputs: effectiveInputs,
          dataSnapshotId: baseEnv.dataSnapshotId,
          seed: baseEnv.seed,
          asOfYm: asOfYm,
        );
        break;

      case 'dca':
      case 'portfolio_backtest':
      case 'black_litterman':
      case 'portfolio_optimizer':
      case 'capm':
      case 'factor_regression':
      case 'pca':
      case 'tactical_allocation':
      case 'manager_performance':
      case 'tail_risk':
      case 'factor_xray':
        final ds = await loadDataset();
        final requestedTickers = _extractTickers(effectiveInputs, ds);
        final resolved = <FactorFund>[];
        final missing = <String>[];
        for (final t in requestedTickers) {
          final f = await _resolveOne(
            t,
            ds: ds,
            inlineFunds: inlineFunds,
            asOfDateRaw: asOfDateRaw,
            asOfYm: asOfYm,
            includePartialTrailingMonth: includePartialTrailingMonth,
            notes: notes,
            loaderWarnings: loaderWarnings,
          );
          if (f != null) {
            resolved.add(f);
          } else {
            missing.add(t);
          }
        }
        if (missing.isNotEmpty) {
          notes.add('Unresolved tickers skipped: ${missing.join(', ')}');
        }
        if (resolved.isEmpty) {
          throw FormatException(
            'No tickers could be resolved from requested list ${requestedTickers.join(', ')}.',
          );
        }

        if (normalizedTool == 'dca') {
          final snapId = baseEnv.dataSnapshotId ??
              _computeSnapshotId(resolved, asOfYm: asOfYm);
          final env = ToolIoEnvelope.now(
            tool: 'dca',
            dataSnapshotId: snapId,
            asOfDate: asOfYm,
            inputs: effectiveInputs,
          );
          outputEnv = runDcaFromEnvelope(env, funds: resolved);
        } else if (normalizedTool == 'portfolio_backtest') {
          final benchSym =
              (effectiveInputs['benchmarkTicker'] as String?) ?? 'MKT';
          final bench = await _resolveOne(
                benchSym,
                ds: ds,
                inlineFunds: inlineFunds,
                asOfDateRaw: asOfDateRaw,
                asOfYm: asOfYm,
                includePartialTrailingMonth: includePartialTrailingMonth,
                notes: notes,
                loaderWarnings: loaderWarnings,
              ) ??
              trimFactorFundAsOf(_mktProxy(ds.factorSeries), asOfYm);
          final snapId = baseEnv.dataSnapshotId ??
              _computeSnapshotId([...resolved, bench], asOfYm: asOfYm);
          final env = ToolIoEnvelope.now(
            tool: 'portfolio_backtest',
            dataSnapshotId: snapId,
            asOfDate: asOfYm,
            inputs: effectiveInputs,
          );
          outputEnv = runPortfolioBacktestFromEnvelope(
            env,
            holdings: resolved,
            benchmark: bench,
          );
        } else if (normalizedTool == 'black_litterman') {
          if (resolved.length < 2) {
            throw const FormatException(
              'black_litterman requires at least 2 resolved tickers.',
            );
          }
          final snapId = baseEnv.dataSnapshotId ??
              _computeSnapshotId(resolved, asOfYm: asOfYm);
          final env = ToolIoEnvelope.now(
            tool: 'black_litterman',
            dataSnapshotId: snapId,
            asOfDate: asOfYm,
            inputs: effectiveInputs,
          );
          outputEnv = runBlackLittermanFromEnvelope(env, funds: resolved);
        } else if (normalizedTool == 'portfolio_optimizer') {
          if (resolved.length < 2) {
            throw const FormatException(
              'portfolio_optimizer requires at least 2 resolved tickers.',
            );
          }
          final benchSym = effectiveInputs['benchmarkTicker'] as String?;
          final bench = benchSym == null
              ? null
              : await _resolveOne(
                  benchSym,
                  ds: ds,
                  inlineFunds: inlineFunds,
                  asOfDateRaw: asOfDateRaw,
                  asOfYm: asOfYm,
                  includePartialTrailingMonth: includePartialTrailingMonth,
                  notes: notes,
                  loaderWarnings: loaderWarnings,
                );
          final snapId = baseEnv.dataSnapshotId ??
              _computeSnapshotId(
                [...resolved, ?bench],
                asOfYm: asOfYm,
              );
          final env = ToolIoEnvelope.now(
            tool: 'portfolio_optimizer',
            dataSnapshotId: snapId,
            asOfDate: asOfYm,
            inputs: effectiveInputs,
          );
          outputEnv = runPortfolioOptimizerFromEnvelope(
            env,
            funds: resolved,
            benchmark: bench,
          );
        } else if (normalizedTool == 'capm') {
          final focus = resolved.first;
          final benchSym =
              (effectiveInputs['benchmarkTicker'] as String?) ?? 'MKT';
          final bench = await _resolveOne(
                benchSym,
                ds: ds,
                inlineFunds: inlineFunds,
                asOfDateRaw: asOfDateRaw,
                asOfYm: asOfYm,
                includePartialTrailingMonth: includePartialTrailingMonth,
                notes: notes,
                loaderWarnings: loaderWarnings,
              ) ??
              trimFactorFundAsOf(_mktProxy(ds.factorSeries), asOfYm);
          final pairs = alignFundAndBenchmark(
            focus.returns,
            bench.returns,
            maxMonths: (effectiveInputs['maxMonths'] as num?)?.toInt(),
          );
          final snapId = baseEnv.dataSnapshotId ??
              _computeSnapshotId([focus, bench], asOfYm: asOfYm);
          final prov = buildFundsProvenanceSummary(
            [focus, bench],
            asOfDate: asOfYm,
          );
          final env = ToolIoEnvelope.now(
            tool: 'capm',
            dataSnapshotId: snapId,
            asOfDate: asOfYm,
            inputs: effectiveInputs,
          );
          final rawOut = runCapmFromEnvelope(env, pairs: pairs);
          outputEnv = ToolIoEnvelope.now(
            tool: rawOut.tool,
            dataSnapshotId: rawOut.dataSnapshotId,
            asOfDate: rawOut.asOfDate,
            provenance: prov,
            inputs: rawOut.inputs,
            outputs: rawOut.outputs,
            warnings: rawOut.warnings,
            errors: rawOut.errors,
          );
        } else if (normalizedTool == 'pca' ||
            normalizedTool == 'tactical_allocation' ||
            normalizedTool == 'manager_performance') {
          outputEnv = await _runWave4bSeriesAdapter(
            normalizedTool,
            resolved: resolved,
            ds: ds,
            inlineFunds: inlineFunds,
            effectiveInputs: effectiveInputs,
            dataSnapshotId: baseEnv.dataSnapshotId,
            asOfDateRaw: asOfDateRaw,
            asOfYm: asOfYm,
            includePartialTrailingMonth: includePartialTrailingMonth,
            notes: notes,
            loaderWarnings: loaderWarnings,
          );
        } else if (normalizedTool == 'tail_risk' ||
            normalizedTool == 'factor_xray') {
          outputEnv = _runWave4cSeriesAdapter(
            normalizedTool,
            resolved: resolved,
            ds: ds,
            effectiveInputs: effectiveInputs,
            dataSnapshotId: baseEnv.dataSnapshotId,
            seed: baseEnv.seed,
            asOfYm: asOfYm,
          );
        } else {
          // factor_regression
          final focus = resolved.first;
          final effFactors = trimFactorSeriesAsOf(ds.factorSeries, asOfYm);
          var aligned = alignFundWithFactors(focus.returns, effFactors);
          final maxMonths = (effectiveInputs['maxMonths'] as num?)?.toInt();
          if (maxMonths != null && aligned.length > maxMonths) {
            aligned = aligned.sublist(aligned.length - maxMonths);
          }
          final factorKeys = (effectiveInputs['factorKeys'] as List?) ??
              const ['mkt_rf', 'smb', 'hml', 'rmw', 'cma'];
          effectiveInputs['factorKeys'] = factorKeys;
          final snapId = baseEnv.dataSnapshotId ??
              _computeSnapshotId(
                [focus],
                factorSeries: effFactors,
                asOfYm: asOfYm,
              );
          final prov = buildFundsProvenanceSummary(
            [focus],
            factorSeries: effFactors,
            asOfDate: asOfYm,
          );
          final env = ToolIoEnvelope.now(
            tool: 'factor_regression',
            dataSnapshotId: snapId,
            asOfDate: asOfYm,
            inputs: effectiveInputs,
          );
          final rawOut = runFactorRegressionFromEnvelope(
            env,
            alignedData: aligned,
            definitions: ds.definitions,
          );
          outputEnv = ToolIoEnvelope.now(
            tool: rawOut.tool,
            dataSnapshotId: rawOut.dataSnapshotId,
            asOfDate: rawOut.asOfDate,
            provenance: prov,
            inputs: rawOut.inputs,
            outputs: rawOut.outputs,
            warnings: rawOut.warnings,
            errors: rawOut.errors,
          );
        }
        break;

      default:
        throw FormatException(
          'Unsupported headless tool "$normalizedTool". Supported: ${kHeadlessToolSpecs.map((s) => s.toolId).join(', ')}.',
        );
    }

    if (loaderWarnings.isNotEmpty) {
      outputEnv = ToolIoEnvelope.now(
        tool: outputEnv.tool,
        dataSnapshotId: outputEnv.dataSnapshotId,
        asOfDate: outputEnv.asOfDate,
        provenance: outputEnv.provenance,
        seed: outputEnv.seed,
        inputs: outputEnv.inputs,
        outputs: outputEnv.outputs,
        warnings: [...outputEnv.warnings, ...loaderWarnings],
        errors: outputEnv.errors,
      );
    }

    final audit = AssumptionAuditor.audit(outputEnv);
    final memo = includeMemo
        ? RunMemoExporter.toMarkdown(outputEnv, auditReport: audit)
        : null;
    final openUrl = buildOpenUrl(
      tool: outputEnv.tool,
      runToken: outputEnv.encodeCompactToken(),
      baseUrl: config.openUrlBase,
    );
    return HeadlessRunResult(
      envelope: outputEnv,
      audit: audit,
      memoMarkdown: memo,
      loaderNotes: notes,
      openUrl: openUrl,
    );
  }

  ToolIoEnvelope _runScalarAdapter(String toolId, ToolIoEnvelope env) =>
      switch (toolId) {
        'balance_sheet' => runBalanceSheetFromEnvelope(env),
        'dynamic_withdrawal' => runDynamicWithdrawalFromEnvelope(env),
        'fixed_income' => runFixedIncomeFromEnvelope(env),
        'fx_decomposition' => runFxDecompositionFromEnvelope(env),
        'options_stress' => runOptionsStressFromEnvelope(env),
        'regime_switching' => runRegimeSwitchingFromEnvelope(env),
        'retirement_fire' => runRetirementFireFromEnvelope(env),
        'roth_traditional' => runRothTraditionalFromEnvelope(env),
        'social_security' => runSocialSecurityFromEnvelope(env),
        'tax_location' => runTaxLocationFromEnvelope(env),
        'tax_loss_harvesting' => runTaxLossHarvestingFromEnvelope(env),
        'tax_phase2' => runTaxPhase2FromEnvelope(env),
        'tips_ladder' => runTipsLadderFromEnvelope(env),
        'trading_friction' => runTradingFrictionFromEnvelope(env),
        'tvm_loan' => runTvmLoanFromEnvelope(env),
        'valuation' => runValuationFromEnvelope(env),
        _ => throw FormatException('Unknown scalar tool "$toolId".'),
      };

  ToolIoEnvelope _runWave4cSeriesAdapter(
    String toolId, {
    required List<FactorFund> resolved,
    required FactorDataset ds,
    required Map<String, dynamic> effectiveInputs,
    required String? dataSnapshotId,
    required int? seed,
    required String? asOfYm,
  }) {
    final effFactors = trimFactorSeriesAsOf(ds.factorSeries, asOfYm);
    if (toolId == 'tail_risk') {
      final snapId = dataSnapshotId ??
          _computeSnapshotId(resolved, asOfYm: asOfYm);
      final env = ToolIoEnvelope.now(
        tool: 'tail_risk',
        seed: seed ?? (effectiveInputs['seed'] as num?)?.toInt() ?? 42,
        dataSnapshotId: snapId,
        asOfDate: asOfYm,
        inputs: effectiveInputs,
      );
      return runTailRiskFromEnvelope(env, funds: resolved);
    }

    if (toolId == 'synthetic_benchmark') {
      final snapId = dataSnapshotId ??
          _computeSnapshotId(
            resolved,
            factorSeries: effFactors,
            asOfYm: asOfYm,
          );
      final env = ToolIoEnvelope.now(
        tool: 'synthetic_benchmark',
        dataSnapshotId: snapId,
        asOfDate: asOfYm,
        inputs: effectiveInputs,
      );
      return runSyntheticBenchmarkFromEnvelope(
        env,
        universeFunds: resolved,
        factorSeries: effFactors,
      );
    }

    // factor_xray
    final snapId = dataSnapshotId ??
        _computeSnapshotId(
          resolved,
          factorSeries: effFactors,
          asOfYm: asOfYm,
        );
    final env = ToolIoEnvelope.now(
      tool: 'factor_xray',
      dataSnapshotId: snapId,
      asOfDate: asOfYm,
      inputs: effectiveInputs,
    );
    return runFactorXrayFromEnvelope(
      env,
      funds: resolved,
      factorSeries: effFactors,
      definitions: ds.definitions,
    );
  }

  Future<ToolIoEnvelope> _runWave4bSeriesAdapter(
    String toolId, {
    required List<FactorFund> resolved,
    required FactorDataset ds,
    required Map<String, FactorFund> inlineFunds,
    required Map<String, dynamic> effectiveInputs,
    required String? dataSnapshotId,
    required String? asOfDateRaw,
    required String? asOfYm,
    required bool includePartialTrailingMonth,
    required List<String> notes,
    required List<ToolWarning> loaderWarnings,
  }) async {
    Future<FactorFund?> resolveOpt(String? sym) async {
      final cleaned = sym?.trim();
      if (cleaned == null || cleaned.isEmpty) return null;
      return _resolveOne(
        cleaned,
        ds: ds,
        inlineFunds: inlineFunds,
        asOfDateRaw: asOfDateRaw,
        asOfYm: asOfYm,
        includePartialTrailingMonth: includePartialTrailingMonth,
        notes: notes,
        loaderWarnings: loaderWarnings,
      );
    }

    if (toolId == 'pca') {
      if (resolved.length < 2) {
        throw const FormatException(
          'pca requires at least 2 resolved tickers.',
        );
      }
      final snapId = dataSnapshotId ??
          _computeSnapshotId(resolved, asOfYm: asOfYm);
      final env = ToolIoEnvelope.now(
        tool: 'pca',
        dataSnapshotId: snapId,
        asOfDate: asOfYm,
        inputs: effectiveInputs,
      );
      return runPcaFromEnvelope(env, funds: resolved);
    }

    if (toolId == 'tactical_allocation') {
      final safeHaven =
          await resolveOpt(effectiveInputs['safeHavenTicker'] as String?);
      final bench =
          await resolveOpt(effectiveInputs['benchmarkTicker'] as String?);
      final snapId = dataSnapshotId ??
          _computeSnapshotId(
            [...resolved, ?safeHaven, ?bench],
            asOfYm: asOfYm,
          );
      final env = ToolIoEnvelope.now(
        tool: 'tactical_allocation',
        dataSnapshotId: snapId,
        asOfDate: asOfYm,
        inputs: effectiveInputs,
      );
      return runTacticalAllocationFromEnvelope(
        env,
        riskFunds: resolved,
        safeHavenFund: safeHaven,
        benchmark: bench,
      );
    }

    // manager_performance
    final manager = resolved.first;
    final benchOpt =
        await resolveOpt(effectiveInputs['benchmarkTicker'] as String?);
    final bench = benchOpt ??
        (resolved.length >= 2
            ? resolved[1]
            : trimFactorFundAsOf(_mktProxy(ds.factorSeries), asOfYm));
    final snapId = dataSnapshotId ??
        _computeSnapshotId([manager, bench], asOfYm: asOfYm);
    final env = ToolIoEnvelope.now(
      tool: 'manager_performance',
      dataSnapshotId: snapId,
      asOfDate: asOfYm,
      inputs: effectiveInputs,
    );
    return runManagerPerformanceFromEnvelope(
      env,
      manager: manager,
      benchmark: bench,
    );
  }

  List<String> _extractTickers(
    Map<String, dynamic> inputs,
    FactorDataset ds,
  ) {
    final rawList = inputs['tickers'];
    if (rawList is List && rawList.isNotEmpty) {
      return [
        for (final t in rawList)
          if (t.toString().trim().isNotEmpty) t.toString().trim().toUpperCase(),
      ];
    }
    final single = inputs['ticker'] ?? inputs['focusTicker'];
    if (single is String && single.trim().isNotEmpty) {
      return [single.trim().toUpperCase()];
    }
    return [for (final f in ds.preloadedFunds.take(4)) f.ticker];
  }

  /// Audits a [ToolIoEnvelope] JSON map or compact `z1:`/`j1:` token.
  static Map<String, dynamic> auditPayload({
    Map<String, dynamic>? envelopeJson,
    String? token,
  }) {
    final env = _decodeEnvelopeOrToken(envelopeJson: envelopeJson, token: token);
    final report = AssumptionAuditor.audit(env);
    return {
      'tool': env.tool,
      'runId': env.runId,
      'asOfDate': env.asOfDate,
      'audit': report.toJson(),
    };
  }

  /// Compares two [ToolIoEnvelope] runs of the same tool.
  static Map<String, dynamic> diffPayloads({
    required Map<String, dynamic> beforeJson,
    required Map<String, dynamic> afterJson,
  }) {
    final before = ToolIoEnvelope.fromJson(beforeJson);
    final after = ToolIoEnvelope.fromJson(afterJson);
    final diff = RunDiff.compare(before, after);
    Map<String, dynamic> deltaJson(FieldDelta d) => {
          'key': d.key,
          'before': d.before,
          'after': d.after,
          if (d.numericDelta != null) 'numericDelta': d.numericDelta,
        };
    return {
      'tool': diff.tool,
      'beforeRunId': diff.beforeRunId,
      'afterRunId': diff.afterRunId,
      'hasChanges': diff.hasChanges,
      'inputChanges': [for (final d in diff.inputChanges) deltaJson(d)],
      'outputChanges': [for (final d in diff.outputChanges) deltaJson(d)],
      'warningsAdded': diff.warningsAdded,
      'warningsRemoved': diff.warningsRemoved,
    };
  }

  /// Compares overlapping metrics across two or more envelopes (or compact
  /// tokens) using [CrossEngineSanity.compare].
  static Map<String, dynamic> sanityPayloads({
    required List<Object?> rawEnvelopes,
    Map<String, double>? tolerances,
  }) {
    final envelopes = <ToolIoEnvelope>[];
    for (final item in rawEnvelopes) {
      if (item is String && item.trim().isNotEmpty) {
        envelopes.add(ToolIoEnvelope.decodeCompactToken(item.trim()));
      } else if (item is Map) {
        envelopes.add(
          ToolIoEnvelope.fromJson(Map<String, dynamic>.from(item)),
        );
      } else {
        throw const FormatException(
          'Each item in "envelopes" must be a ToolIoEnvelope object or compact token string.',
        );
      }
    }
    final report = CrossEngineSanity.compare(
      envelopes,
      tolerances: tolerances,
    );
    return report.toJson();
  }

  HeadlessWorkspaceReader get workspaceReader =>
      HeadlessWorkspaceReader(prefsJsonPath: config.prefsJsonPath);

  HeadlessWorkspaceWriter get workspaceWriter => HeadlessWorkspaceWriter(
        prefsJsonPath: config.prefsJsonPath,
        inboxPath: config.inboxPath,
      );

  /// Executes a declarative multi-step JSON recipe DAG (#318).
  Future<PipelineRunResult> runPipeline(
    Map<String, dynamic> recipe, {
    String? asOfDateOverride,
    int? seedOverride,
    bool? haltOnCriticalOverride,
  }) =>
      PipelineRunner(runner: this).execute(
        recipe,
        asOfDateOverride: asOfDateOverride,
        seedOverride: seedOverride,
        haltOnCriticalOverride: haltOnCriticalOverride,
      );

  /// Lists tickers available across read-only Market DB, bundled factor data,
  /// and optional CSV folder (#315).
  Future<Map<String, dynamic>> listTickers({
    String? query,
    int limit = 100,
  }) async {
    final notes = <String>[];
    final q = query?.trim().toUpperCase() ?? '';
    final db = await _openDbIfConfigured(notes);
    final dbTickers = <Map<String, dynamic>>[];
    if (db != null) {
      final rows = await db.rawQuery('''
        SELECT
          t.symbol,
          t.asset_class,
          t.sleeve_eligible,
          t.active,
          MIN(dp.date) AS first_date,
          MAX(dp.date) AS last_date,
          COUNT(dp.date) AS obs_count
        FROM tickers t
        LEFT JOIN daily_prices dp ON dp.symbol = t.symbol
        GROUP BY t.symbol
        ORDER BY t.symbol
      ''');
      for (final r in rows) {
        final sym = (r['symbol'] as String).toUpperCase();
        if (q.isNotEmpty && !sym.contains(q)) continue;
        dbTickers.add({
          'symbol': sym,
          'source': 'market_db',
          'assetClass': r['asset_class'],
          'sleeve': r['sleeve_eligible'],
          'active': (r['active'] as num?)?.toInt() == 1,
          if (r['first_date'] != null) 'firstDate': r['first_date'],
          if (r['last_date'] != null) 'lastDate': r['last_date'],
          'observationCount': (r['obs_count'] as num?)?.toInt() ?? 0,
        });
      }
    }

    final bundled = <Map<String, dynamic>>[];
    try {
      final ds = await loadDataset();
      for (final f in ds.preloadedFunds) {
        final sym = f.ticker.toUpperCase();
        if (q.isNotEmpty && !sym.contains(q)) continue;
        bundled.add({
          'symbol': sym,
          'name': f.name,
          'source': 'bundled_json',
          if (f.returns.isNotEmpty) 'firstDate': f.returns.first.date,
          if (f.returns.isNotEmpty) 'lastDate': f.returns.last.date,
          'observationCount': f.returns.length,
        });
      }
    } catch (e) {
      notes.add('Bundled dataset unavailable: $e');
    }

    final csvSymbols = <String>[];
    final dirPath = config.dataDir;
    if (dirPath != null && Directory(dirPath).existsSync()) {
      for (final ent in Directory(dirPath).listSync()) {
        if (ent is! File) continue;
        final name = p.basename(ent.path);
        final sym = name.split('.').first.toUpperCase();
        if (sym.isEmpty) continue;
        if (q.isNotEmpty && !sym.contains(q)) continue;
        csvSymbols.add(sym);
      }
      csvSymbols.sort();
    }

    final cap = limit.clamp(1, 500);
    return {
      'marketDbAvailable': db != null,
      'marketDbCount': dbTickers.length,
      'marketDbTickers': dbTickers.take(cap).toList(),
      'bundledTickers': bundled.take(cap).toList(),
      'csvSymbols': csvSymbols.take(cap).toList(),
      if (notes.isNotEmpty) 'notes': notes,
    };
  }

  /// Returns Market DB provenance metadata for [symbol] (#315).
  Future<Map<String, dynamic>> getSeriesProvenance(String symbol) async {
    final notes = <String>[];
    final sym = symbol.trim().toUpperCase();
    final db = await _openDbIfConfigured(notes);
    if (db == null) {
      return {
        'symbol': sym,
        'available': false,
        'reason': notes.isNotEmpty ? notes.join(' ') : 'No Market DB configured.',
      };
    }
    if (_hasFallbackCol == null) {
      try {
        final cols = await db.rawQuery('PRAGMA table_info(daily_prices)');
        _hasFallbackCol =
            cols.any((r) => r['name']?.toString() == 'adj_fallback');
      } catch (_) {
        _hasFallbackCol = false;
      }
    }
    final fallbackExpr =
        _hasFallbackCol! ? 'SUM(COALESCE(adj_fallback, 0))' : '0';
    final rows = await db.rawQuery(
      '''
      SELECT
        MIN(date) AS first_date,
        MAX(date) AS last_date,
        COUNT(*) AS obs_count,
        MAX(updated_at) AS max_updated_at,
        GROUP_CONCAT(DISTINCT source) AS sources,
        $fallbackExpr AS adj_fallback_count
      FROM daily_prices
      WHERE symbol = ?
      ''',
      [sym],
    );
    final r = rows.first;
    final count = (r['obs_count'] as num?)?.toInt() ?? 0;
    if (count == 0) {
      return {
        'symbol': sym,
        'available': false,
        'reason': 'No daily_prices rows found for "$sym".',
      };
    }
    return {
      'symbol': sym,
      'available': true,
      'firstDate': r['first_date'],
      'lastDate': r['last_date'],
      'observationCount': count,
      'maxUpdatedAt': r['max_updated_at'],
      'sources': ((r['sources'] as String?) ?? '')
          .split(',')
          .where((s) => s.trim().isNotEmpty)
          .toList()
        ..sort(),
      'adjFallbackCount': (r['adj_fallback_count'] as num?)?.toInt() ?? 0,
    };
  }

  /// Lists FRED macro series or returns observations for [seriesId] (#315).
  Future<Map<String, dynamic>> getFredSeries({
    String? seriesId,
    String? asOfDate,
    int limit = 120,
  }) async {
    final notes = <String>[];
    final db = await _openDbIfConfigured(notes);
    if (db == null) {
      return {
        'available': false,
        'reason': notes.isNotEmpty ? notes.join(' ') : 'No Market DB configured.',
      };
    }
    final sid = seriesId?.trim().toUpperCase();
    if (sid == null || sid.isEmpty) {
      final rows = await db.rawQuery('''
        SELECT
          s.series_id,
          s.description,
          s.active,
          MIN(o.date) AS first_date,
          MAX(o.date) AS last_date,
          COUNT(o.date) AS obs_count
        FROM fred_series s
        LEFT JOIN fred_observations o ON o.series_id = s.series_id
        GROUP BY s.series_id
        ORDER BY s.series_id
      ''');
      return {
        'available': true,
        'count': rows.length,
        'series': [
          for (final r in rows)
            {
              'seriesId': r['series_id'],
              'description': r['description'],
              'active': (r['active'] as num?)?.toInt() == 1,
              if (r['first_date'] != null) 'firstDate': r['first_date'],
              if (r['last_date'] != null) 'lastDate': r['last_date'],
              'observationCount': (r['obs_count'] as num?)?.toInt() ?? 0,
            },
        ],
      };
    }

    final cutoff = normalizeAsOfDailyCutoff(asOfDate);
    final cap = limit.clamp(1, 5000);
    final rows = await db.rawQuery(
      cutoff == null
          ? 'SELECT date, value FROM fred_observations WHERE series_id = ? ORDER BY date DESC LIMIT ?'
          : 'SELECT date, value FROM fred_observations WHERE series_id = ? AND date <= ? ORDER BY date DESC LIMIT ?',
      cutoff == null ? [sid, cap] : [sid, cutoff, cap],
    );
    final obs = [
      for (final r in rows.reversed)
        {'date': r['date'], 'value': (r['value'] as num).toDouble()},
    ];
    return {
      'available': true,
      'seriesId': sid,
      if (asOfDate != null && asOfDate.trim().isNotEmpty) 'asOfDate': asOfDate.trim(),
      'count': obs.length,
      'observations': obs,
    };
  }

  /// Reads cached `market_events` (earnings 8-K, filings, macro/FOMC) (#315).
  Future<Map<String, dynamic>> getEvents({
    required String symbol,
    String? startDate,
    String? endDate,
    bool includeMacro = true,
  }) async {
    final notes = <String>[];
    final sym = symbol.trim().toUpperCase();
    final db = await _openDbIfConfigured(notes);
    if (db == null) {
      return {
        'symbol': sym,
        'available': false,
        'reason': notes.isNotEmpty ? notes.join(' ') : 'No Market DB configured.',
        'events': const <Object>[],
      };
    }
    final tbl = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='market_events'",
    );
    if (tbl.isEmpty) {
      return {
        'symbol': sym,
        'available': true,
        'count': 0,
        'events': const <Object>[],
        'note': 'market_events table not yet created in this DB.',
      };
    }
    final whereParts = <String>[
      includeMacro ? "(symbol = ? OR symbol = '__MACRO__')" : 'symbol = ?',
    ];
    final args = <Object?>[sym];
    if (startDate != null && startDate.trim().isNotEmpty) {
      whereParts.add('date >= ?');
      args.add(startDate.trim());
    }
    if (endDate != null && endDate.trim().isNotEmpty) {
      whereParts.add('date <= ?');
      args.add(endDate.trim());
    }
    final rows = await db.query(
      'market_events',
      where: whereParts.join(' AND '),
      whereArgs: args,
      orderBy: 'date DESC',
    );
    return {
      'symbol': sym,
      'available': true,
      'count': rows.length,
      'events': [
        for (final r in rows)
          {
            'symbol': r['symbol'],
            'date': r['date'],
            'kind': r['kind'],
            'title': r['title'],
            'detail': r['detail'],
            if (r['url'] != null) 'url': r['url'],
            'source': r['source'],
          },
      ],
    };
  }

  /// Renders a Markdown memo + audit JSON from an envelope or compact token.
  static Map<String, dynamic> renderMemoPayload({
    Map<String, dynamic>? envelopeJson,
    String? token,
  }) {
    final env = _decodeEnvelopeOrToken(envelopeJson: envelopeJson, token: token);
    final report = AssumptionAuditor.audit(env);
    return {
      'tool': env.tool,
      'runId': env.runId,
      'audit': report.toJson(),
      'memoMarkdown': RunMemoExporter.toMarkdown(env, auditReport: report),
    };
  }

  /// Encodes an envelope JSON object into a compact `z1:`/`j1:` token.
  static Map<String, dynamic> encodeTokenPayload({
    required Map<String, dynamic> envelopeJson,
    bool includeOutputs = false,
  }) {
    final env = ToolIoEnvelope.fromJson(envelopeJson);
    final token = env.encodeCompactToken(includeOutputs: includeOutputs);
    return {
      'tool': env.tool,
      'runId': env.runId,
      'token': token,
      'length': token.length,
    };
  }

  /// Decodes a compact `z1:`/`j1:` token into an envelope JSON object.
  static Map<String, dynamic> decodeTokenPayload({required String token}) {
    final env = ToolIoEnvelope.decodeCompactToken(token.trim());
    return {
      'tool': env.tool,
      'runId': env.runId,
      'envelope': env.toJson(),
    };
  }

  static ToolIoEnvelope _decodeEnvelopeOrToken({
    Map<String, dynamic>? envelopeJson,
    String? token,
  }) {
    if (token != null && token.trim().isNotEmpty) {
      return ToolIoEnvelope.decodeCompactToken(token.trim());
    }
    if (envelopeJson != null) {
      return ToolIoEnvelope.fromJson(envelopeJson);
    }
    throw const FormatException('Provide either "envelope" JSON or "token".');
  }
}

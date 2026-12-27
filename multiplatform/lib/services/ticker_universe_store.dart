import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../engine/csv_ticker_parser.dart';
import '../engine/factor_engine.dart';
import '../models/series_provenance.dart';
import 'diagnostics_log.dart';
import 'local_folder_scanner_stub.dart'
    if (dart.library.io) 'local_folder_scanner_io.dart' as scanner;
import 'market_db_loader_stub.dart'
    if (dart.library.io) 'market_db_loader_io.dart' as market_db;

class TickerUniverseStore extends ChangeNotifier {
  TickerUniverseStore._internal();
  static final TickerUniverseStore instance = TickerUniverseStore._internal();

  static const _folderPrefsKey = 'ticker_universe_folder_v1';
  String? _folderPath;
  bool _restored = false;
  Map<String, String> _folderIndex = {};
  final Map<String, FactorFund> _importedFunds = {};

  bool get supportsFolderScan => scanner.supportsLocalFolderScan;
  String? get folderPath => _folderPath;
  int get indexedCount => _folderIndex.length;
  List<FactorFund> get importedFunds => _importedFunds.values.toList();

  /// Returns up to [limit] indexed tickers matching [query] (prefix matches first).
  List<String> searchIndexedTickers(String query, {int limit = 12}) {
    final q = query.trim().toUpperCase();
    if (q.isEmpty || _folderIndex.isEmpty) return const [];
    final prefix = <String>[];
    final contains = <String>[];
    for (final t in _folderIndex.keys) {
      if (t.startsWith(q)) {
        prefix.add(t);
      } else if (t.contains(q)) {
        contains.add(t);
      }
      if (prefix.length >= limit) break;
    }
    prefix.sort();
    contains.sort();
    return [...prefix, ...contains].take(limit).toList();
  }

  Future<int> indexFolder(String path) async {
    final clean = path.trim();
    final index = await scanner.scanLocalTickerFolder(clean);
    _folderPath = clean;
    _folderIndex = index;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_folderPrefsKey, clean);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'TickerUniverse',
        'Failed to save local folder path',
        e,
      );
    }
    notifyListeners();
    return index.length;
  }

  /// Reloads the saved local folder preference (e.g. after restoring a backup).
  Future<void> reloadFolderPreference() async {
    _restored = false;
    _folderPath = null;
    _folderIndex = {};
    await ensureRestoredAndResolve(const []);
    notifyListeners();
  }

  /// Restores the persisted local ticker folder (if any) and eagerly loads
  /// any [tickers] from that folder so startup portfolios work immediately.
  Future<void> ensureRestoredAndResolve(List<String> tickers) async {
    if (!_restored) {
      _restored = true;
      try {
        final prefs = await SharedPreferences.getInstance();
        final savedPath = prefs.getString(_folderPrefsKey);
        if (savedPath != null &&
            savedPath.trim().isNotEmpty &&
            supportsFolderScan &&
            _folderIndex.isEmpty) {
          _folderPath = savedPath.trim();
          _folderIndex = await scanner.scanLocalTickerFolder(_folderPath!);
        }
      } catch (e) {
        _folderPath = null;
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove(_folderPrefsKey);
        } catch (_) {}
        DiagnosticsLog.reportRecoverable(
          'TickerUniverse',
          'Cleared missing local folder path',
          e,
          isError: false,
        );
      }
    }
    if (_folderIndex.isNotEmpty && tickers.isNotEmpty) {
      await resolveTickers(tickers, const []);
    }
  }

  FactorFund importCsvText(
    String text, {
    String filename = 'custom.csv',
    String? tickerOverride,
    String? nameOverride,
    PriceAdjustmentType? adjustmentTypeOverride,
  }) {
    final fund = parseCsvToFactorFund(
      text,
      filename: filename,
      tickerOverride: tickerOverride,
      nameOverride: nameOverride,
      source: 'local_csv',
      adjustmentTypeOverride: adjustmentTypeOverride,
    );
    _importedFunds[fund.ticker] = fund;
    notifyListeners();
    return fund;
  }

  FactorFund importMappedTable({
    required String text,
    required int dateColIndex,
    required int valueColIndex,
    required CsvValueKind valueKind,
    String filename = 'custom.csv',
    String? tickerOverride,
    String? nameOverride,
    PriceAdjustmentType adjustmentType = PriceAdjustmentType.unknown,
  }) {
    final fund = parseMappedTableToFactorFund(
      text,
      dateColIndex: dateColIndex,
      valueColIndex: valueColIndex,
      valueKind: valueKind,
      filename: filename,
      tickerOverride: tickerOverride,
      nameOverride: nameOverride,
      adjustmentType: adjustmentType,
      source: 'local_csv',
    );
    _importedFunds[fund.ticker] = fund;
    notifyListeners();
    return fund;
  }

  /// Resolves [tickers] from [preloadedFunds], already-imported funds, or lazy-loads
  /// matching files from the indexed local folder on desktop.
  Future<({List<FactorFund> found, List<String> missing})> resolveTickers(
    List<String> tickers,
    List<FactorFund> preloadedFunds,
  ) async {
    final preloadedMap = {for (final f in preloadedFunds) f.ticker: f};
    final found = <FactorFund>[];
    final missing = <String>[];
    bool addedNew = false;

    for (final raw in tickers) {
      final sym = raw.trim().toUpperCase();
      if (sym.isEmpty) continue;

      final existing = _importedFunds[sym] ?? preloadedMap[sym];
      if (existing != null) {
        found.add(existing);
        continue;
      }

      final dbFund = await market_db.loadMarketDbTicker(sym);
      if (dbFund != null) {
        _importedFunds[sym] = dbFund;
        found.add(dbFund);
        addedNew = true;
        continue;
      }

      final filePath = _folderIndex[sym];
      if (filePath != null) {
        try {
          final text = await scanner.readLocalFileText(filePath);
          final fund = parseCsvToFactorFund(
            text,
            filename: filePath,
            tickerOverride: sym,
            nameOverride: '$sym (Local Data)',
            source: 'local_folder',
          );
          _importedFunds[sym] = fund;
          found.add(fund);
          addedNew = true;
          continue;
        } catch (e) {
          DiagnosticsLog.reportRecoverable(
            'TickerUniverse',
            'Failed to parse local file for $sym',
            e,
            isError: false,
          );
        }
      }

      missing.add(sym);
    }

    if (addedNew) notifyListeners();
    return (found: found, missing: missing);
  }
}

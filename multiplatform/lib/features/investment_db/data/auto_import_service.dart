import 'package:flutter/foundation.dart';

import '../../../services/diagnostics_log.dart';
import '../../../services/market_db_loader_stub.dart'
    if (dart.library.io) '../../../services/market_db_loader_io.dart'
    as market_db;
import 'api_keys.dart';
import 'market_db.dart';
import 'sync_service.dart';

/// Manages non-blocking background auto-import of ticker and FRED macro data.
class AutoImportService extends ChangeNotifier {
  AutoImportService._internal();
  static final AutoImportService instance = AutoImportService._internal();

  bool _loaded = false;
  bool _enabled = false;
  bool _syncing = false;
  bool _cancelRequested = false;
  String? _lastUpdatedAt;
  String _lastStatus = '';
  String? _lastError;
  SyncProgress? _progress;

  bool get enabled => _enabled;
  bool get isSyncing => _syncing;
  String? get lastUpdatedAt => _lastUpdatedAt;
  String get lastStatus => _lastStatus;
  String? get lastError => _lastError;
  SyncProgress? get progress => _progress;

  /// Loads persisted settings and triggers a non-blocking sync if enabled.
  Future<void> loadAndMaybeRun() async {
    if (_loaded) return;
    _loaded = true;
    try {
      _enabled = await ApiKeys.getAutoImportOnStartup();
      _lastUpdatedAt = await ApiKeys.getLastAutoImportAt();
      _lastStatus = await ApiKeys.getLastAutoImportStatus();
      notifyListeners();
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'AutoImport',
        'Failed to load auto-import settings',
        e,
      );
      return;
    }

    if (kIsWeb || !_enabled) return;

    // Skip startup sync if we already completed one recently.
    final prev = _lastUpdatedAt != null
        ? DateTime.tryParse(_lastUpdatedAt!)?.toUtc()
        : null;
    if (prev != null &&
        DateTime.now().toUtc().difference(prev) < const Duration(hours: 12)) {
      return;
    }

    // Fire asynchronously without blocking app startup.
    runNow(skipRecent: true);
  }

  Future<void> setEnabled(bool value) async {
    if (_enabled == value) return;
    _enabled = value;
    notifyListeners();
    try {
      await ApiKeys.setAutoImportOnStartup(value);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'AutoImport',
        'Failed to save auto-import toggle',
        e,
      );
    }
  }

  void cancel() {
    if (_syncing) {
      _cancelRequested = true;
      _lastStatus = 'Stopping sync...';
      notifyListeners();
    }
  }

  /// Runs ticker & FRED sync manually or on startup.
  /// Always safe to invoke regardless of the [enabled] toggle.
  Future<void> runNow({bool skipRecent = true}) async {
    if (_syncing) return;
    if (kIsWeb) {
      _lastStatus = 'Local DB sync is available on desktop/mobile builds.';
      notifyListeners();
      return;
    }

    _syncing = true;
    _cancelRequested = false;
    _lastError = null;
    _lastStatus = 'Syncing ticker & Fed data...';
    _progress = null;
    notifyListeners();

    final db = MarketDb();
    try {
      final ok = await db.openAuto();
      if (!ok) {
        _lastStatus = 'Market DB not initialized yet. Open DB Setup first.';
        return;
      }

      final fredKey = await ApiKeys.getFredKey();
      final conc = await ApiKeys.getSyncConcurrency();
      await SyncService.syncAll(
        db: db.rawDb,
        fredApiKey: fredKey,
        concurrency: conc,
        skipRecent: skipRecent,
        onAutoBackfill: (sym, reason) {
          DiagnosticsLog.instance.log(
            'SyncService',
            'Auto-backfill triggered for $sym ($reason)',
            tag: DiagnosticTag.warn,
          );
        },
        isCancelled: () => _cancelRequested,
        onProgress: (p) {
          _progress = p;
          notifyListeners();
        },
      );
      await market_db.invalidateMarketDbCache();

      final nowIso = DateTime.now().toUtc().toIso8601String();
      final p = _progress;
      if (_cancelRequested) {
        _lastStatus = 'Sync cancelled.';
      } else if (p != null && p.errors > 0) {
        _lastStatus =
            'Updated with ${p.errors} error(s) • ${p.rowsUpserted} rows, ${p.skipped} skipped';
        _lastError = '${p.errors} symbol(s) failed (offline or rate-limited).';
        for (final e in p.failedYahoo.entries) {
          DiagnosticsLog.instance.log(
            'SyncService',
            'Yahoo ${e.key}: ${e.value}',
            tag: DiagnosticTag.error,
            isError: true,
          );
        }
        for (final e in p.failedFred.entries) {
          DiagnosticsLog.instance.log(
            'SyncService',
            'FRED ${e.key}: ${e.value}',
            tag: DiagnosticTag.error,
            isError: true,
          );
        }
      } else if (p != null) {
        _lastStatus =
            'Up to date • ${p.rowsUpserted} rows, ${p.skipped} skipped';
      } else {
        _lastStatus = 'Up to date';
      }
      _lastUpdatedAt = nowIso;
      await ApiKeys.setLastAutoImportAt(nowIso);
      await ApiKeys.setLastAutoImportStatus(_lastStatus);
    } catch (e) {
      _lastError = e.toString();
      _lastStatus = 'Sync failed (offline or rate-limited).';
      DiagnosticsLog.reportRecoverable(
        'AutoImport',
        'Background sync failed',
        e,
      );
      await ApiKeys.setLastAutoImportStatus(_lastStatus);
    } finally {
      _syncing = false;
      _cancelRequested = false;
      notifyListeners();
    }
  }
}

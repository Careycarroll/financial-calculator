import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../../services/diagnostics_log.dart';
import '../../services/market_db_loader_stub.dart'
    if (dart.library.io) '../../services/market_db_loader_io.dart'
    as market_db;
import 'core/http/app_http_client.dart';
import 'data/api_keys.dart';
import 'data/cache/cache_settings.dart';
import 'data/cache/research_cache.dart';
import 'data/market_db.dart';
import 'data/repositories/feed_repository_impl.dart';
import 'data/repositories/ticker_repository_impl.dart';
import 'data/sources/sec_edgar_ticker_source.dart';
import 'data/sync_service.dart';
import 'state/research_controller.dart';
import 'ui/screens/research_home_screen.dart';
import 'ui/screens/setup_screen.dart';
import 'ui/widgets/web_market_db_view.dart';
import '../../theme/app_theme.dart';

/// Lazy SQLite launcher for `Investment Database` studios.
/// Guards local DB access behind `!kIsWeb` so web builds stay green.
class InvestmentDbStudioLauncher extends StatefulWidget {
  final String title;
  final Widget Function(MarketDb db) builder;

  const InvestmentDbStudioLauncher({
    super.key,
    required this.title,
    required this.builder,
  });

  @override
  State<InvestmentDbStudioLauncher> createState() =>
      _InvestmentDbStudioLauncherState();
}

class _InvestmentDbStudioLauncherState
    extends State<InvestmentDbStudioLauncher> {
  final MarketDb _db = MarketDb();
  bool _loading = true;
  bool _ready = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _loading = false;
    } else {
      _openDb();
    }
  }

  Future<void> _openDb() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final ok = await _db.openAuto();
      if (!mounted) return;
      setState(() {
        _ready = ok;
        _loading = false;
        if (!ok) {
          _error = 'No local market_data.db found. Open Market DB Setup to create or sync one.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return WebMarketDbView(title: widget.title);
    }

    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (!_ready || _error != null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _error ?? 'Market database unavailable.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.ink(0.72)),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _openDb,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return widget.builder(_db);
  }
}

/// Self-contained host for [SetupScreen] wired to the pure-Dart [SyncService].
/// Lets the app create and populate `market_data.db` directly without Python.
class MarketDbSetupHost extends StatefulWidget {
  const MarketDbSetupHost({super.key});

  @override
  State<MarketDbSetupHost> createState() => _MarketDbSetupHostState();
}

class _MarketDbSetupHostState extends State<MarketDbSetupHost> {
  final MarketDb _db = MarketDb();
  late final TickerRepositoryImpl _tickerRepo = TickerRepositoryImpl(
    SecEdgarTickerSource(DefaultAppHttpClient()),
  );
  final ValueNotifier<({bool syncing, SyncProgress? progress})> _syncState =
      ValueNotifier((syncing: false, progress: null));

  bool _loading = true;
  bool _cancelRequested = false;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _loading = false;
    } else {
      _openOrInit();
    }
  }

  @override
  void dispose() {
    _syncState.dispose();
    super.dispose();
  }

  Future<void> _openOrInit() async {
    try {
      final ok = await _db.openAuto();
      if (!ok) {
        await _db.createNewDb();
        await market_db.invalidateMarketDbCache(closeDb: true);
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() => _loading = false);
  }

  Future<void> _startSync({
    Set<String>? onlySymbols,
    Set<String>? onlyFredIds,
  }) async {
    if (_syncState.value.syncing || !_db.isOpen) return;
    _cancelRequested = false;
    _syncState.value = (syncing: true, progress: null);
    try {
      final fredKey = await ApiKeys.getFredKey();
      final conc = await ApiKeys.getSyncConcurrency();
      await SyncService.syncAll(
        db: _db.rawDb,
        fredApiKey: fredKey,
        concurrency: conc,
        onlySymbols: onlySymbols,
        onlyFredIds: onlyFredIds,
        onAutoBackfill: (sym, reason) {
          DiagnosticsLog.instance.log(
            'SyncService',
            'Auto-backfill triggered for $sym ($reason)',
            tag: DiagnosticTag.warn,
          );
        },
        isCancelled: () => _cancelRequested,
        onProgress: (p) {
          if (mounted) {
            _syncState.value = (syncing: true, progress: p);
          }
        },
      );
      await market_db.invalidateMarketDbCache();
      final p = _syncState.value.progress;
      if (p != null && p.errors > 0) {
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
      }
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'SyncService',
        'Manual sync failed',
        e,
      );
      rethrow;
    } finally {
      _cancelRequested = false;
      if (mounted) {
        _syncState.value = (syncing: false, progress: _syncState.value.progress);
        setState(() {});
      }
    }
  }

  void _stopSync() {
    _cancelRequested = true;
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return Scaffold(
        appBar: AppBar(title: const Text('Market DB Setup & Pipeline')),
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Local SQLite setup is available on desktop/mobile builds.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.ink(0.72)),
            ),
          ),
        ),
      );
    }
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Market DB Setup & Pipeline')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    return SetupScreen(
      db: _db,
      tickerRepo: _tickerRepo,
      syncState: _syncState,
      onStartSync: () => _startSync(),
      onStopSync: _stopSync,
      onRetryFailed: (yahooSymbols, fredIds) => _startSync(
        onlySymbols: yahooSymbols,
        onlyFredIds: fredIds,
      ),
      onSummaryChanged: () {
        market_db.invalidateMarketDbCache();
        if (mounted) setState(() {});
      },
    );
  }
}

/// Self-contained host for [ResearchHomeScreen] (live news, SEC filings,
/// financial statements, and embedded 10-K Health Analyzer).
class ResearchStudioHost extends StatefulWidget {
  const ResearchStudioHost({super.key});

  @override
  State<ResearchStudioHost> createState() => _ResearchStudioHostState();
}

class _ResearchStudioHostState extends State<ResearchStudioHost> {
  late final SharedPrefsResearchCache _cache;
  late final CacheSettings _cacheSettings;
  late final TickerRepositoryImpl _tickerRepo;
  late final ResearchController _controller;
  final ValueNotifier<bool> _searchOpen = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    final httpClient = DefaultAppHttpClient();
    _cache = SharedPrefsResearchCache();
    _cacheSettings = CacheSettings()..load();
    _tickerRepo = TickerRepositoryImpl(
      SecEdgarTickerSource(httpClient),
      cache: _cache,
      cacheTtlProvider: () => _cacheSettings.tickerTtl,
    )..warmUp();
    final feedRepo = FeedRepositoryImpl.fromHttpClient(
      httpClient,
      cache: _cache,
      feedTtlProvider: () => _cacheSettings.feedTtl,
      snapshotTtlProvider: () => _cacheSettings.snapshotTtl,
    );
    _controller = ResearchController(
      tickerRepository: _tickerRepo,
      feedRepository: feedRepo,
    );
  }

  @override
  void dispose() {
    _searchOpen.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Research & 10-K Analyzer'),
        actions: [
          IconButton(
            tooltip: 'Search Ticker',
            icon: const Icon(Icons.search),
            onPressed: () => _searchOpen.value = !_searchOpen.value,
          ),
        ],
      ),
      body: ResearchHomeScreen(
        controller: _controller,
        cacheSettings: _cacheSettings,
        searchOpenNotifier: _searchOpen,
        onClearCache: () async {
          await _cache.clearAll();
        },
      ),
    );
  }
}

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'core/http/app_http_client.dart';
import 'data/api_keys.dart';
import 'data/market_db.dart';
import 'data/repositories/ticker_repository_impl.dart';
import 'data/sources/sec_edgar_ticker_source.dart';
import 'data/sync_service.dart';
import 'ui/screens/setup_screen.dart';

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
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'This studio uses the local SQLite market database and is available on desktop/mobile builds.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70),
            ),
          ),
        ),
      );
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
                  style: const TextStyle(color: Colors.white70),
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
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() => _loading = false);
  }

  Future<void> _startSync() async {
    if (_syncState.value.syncing || !_db.isOpen) return;
    _syncState.value = (syncing: true, progress: null);
    try {
      final fredKey = await ApiKeys.getFredKey();
      final conc = await ApiKeys.getSyncConcurrency();
      await SyncService.syncAll(
        db: _db.rawDb,
        fredApiKey: fredKey,
        concurrency: conc,
        onProgress: (p) {
          if (mounted) {
            _syncState.value = (syncing: true, progress: p);
          }
        },
      );
    } finally {
      if (mounted) {
        _syncState.value = (syncing: false, progress: _syncState.value.progress);
        setState(() {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return Scaffold(
        appBar: AppBar(title: const Text('Market DB Setup & Pipeline')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Local SQLite setup is available on desktop/mobile builds.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70),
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
      onStartSync: _startSync,
      onSummaryChanged: () {
        if (mounted) setState(() {});
      },
    );
  }
}

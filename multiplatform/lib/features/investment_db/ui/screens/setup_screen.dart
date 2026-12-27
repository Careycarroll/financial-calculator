import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/api_keys.dart';
import '../../data/market_db.dart';
import '../../data/repositories/ticker_repository_impl.dart';
import '../../data/sync_service.dart';
import '../../../../services/secure_key_store.dart';
import '../../../../theme/app_theme.dart';

class SetupScreen extends StatefulWidget {
  final MarketDb db;
  final TickerRepositoryImpl tickerRepo;
  final ValueListenable<({bool syncing, SyncProgress? progress})> syncState;
  final VoidCallback onStartSync;
  final VoidCallback? onStopSync;
  final void Function(Set<String> yahooSymbols, Set<String> fredIds)?
      onRetryFailed;
  final VoidCallback onSummaryChanged;

  const SetupScreen({
    super.key,
    required this.db,
    required this.tickerRepo,
    required this.syncState,
    required this.onStartSync,
    this.onStopSync,
    this.onRetryFailed,
    required this.onSummaryChanged,
  });

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _fredController = TextEditingController();
  bool _obscureFred = true;
  bool _loaded = false;

  int _concurrency = 20;
  double _minEquityVolM = 25.0;
  double _minEtfVolM = 5.0;

  bool _nasdaqBusy = false;
  String _nasdaqStatus = '';
  bool _edgarBusy = false;
  String _edgarStatus = '';
  bool _thresholdBusy = false;
  String _thresholdStatus = '';
  String _saveStatus = '';
  SecretStatus _fredStatus = const SecretStatus(
    source: SecretSource.none,
    hasValue: false,
  );

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final fredResult = await SecureKeyStore.instance.readWithStatus(
      SecureKeyStore.fredApiKey,
      legacyPrefsKey: SecureKeyStore.fredApiKey,
    );
    final conc = await ApiKeys.getSyncConcurrency();
    final eq = await ApiKeys.getMinEquityDollarVolM();
    final etf = await ApiKeys.getMinEtfDollarVolM();
    if (!mounted) return;
    _fredController.text = fredResult.value;
    setState(() {
      _fredStatus = fredResult.status;
      _concurrency = conc;
      _minEquityVolM = eq;
      _minEtfVolM = etf;
      _loaded = true;
    });
  }

  @override
  void dispose() {
    _fredController.dispose();
    super.dispose();
  }

  Widget _stepCard({
    required int step,
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF30363D)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFF1F6FEB).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF58A6FF)),
                ),
                child: Text(
                  '$step',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF58A6FF),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Setup & Pipeline')),
      body: !_loaded
          ? const Center(child: LinearProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.98),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF161B22),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.borderSubtle),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.storage_outlined, size: 16, color: Color(0xFF58A6FF)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: SelectableText(
                              'DB Path: ${widget.db.dbPath ?? 'Not initialized'}',
                              style: TextStyle(fontSize: 12, color: AppColors.ink(0.72)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    _stepCard(
                      step: 1,
                      title: 'Universe',
                      subtitle: 'Download reference symbol lists for equities, ETFs, and SEC EDGAR.',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _nasdaqBusy
                                    ? null
                                    : () async {
                                        setState(() {
                                          _nasdaqBusy = true;
                                          _nasdaqStatus = 'Downloading Nasdaq Trader lists...';
                                        });
                                        try {
                                          final res = await SyncService.importNasdaqUniverse(
                                            db: widget.db.rawDb,
                                          );
                                          widget.onSummaryChanged();
                                          if (!mounted) return;
                                          setState(() {
                                            _nasdaqBusy = false;
                                            _nasdaqStatus =
                                                'Added ${res.added} new (${res.totalParsed} total parsed)';
                                          });
                                        } catch (e) {
                                          if (!mounted) return;
                                          setState(() {
                                            _nasdaqBusy = false;
                                            _nasdaqStatus = 'Error: $e';
                                          });
                                        }
                                      },
                                icon: const Icon(Icons.cloud_download_outlined, size: 16),
                                label: const Text('Import Nasdaq Universe'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _edgarBusy
                                    ? null
                                    : () async {
                                        setState(() {
                                          _edgarBusy = true;
                                          _edgarStatus = 'Refreshing SEC EDGAR...';
                                        });
                                        try {
                                          final count = await widget.tickerRepo.forceRefresh();
                                          if (!mounted) return;
                                          setState(() {
                                            _edgarBusy = false;
                                            _edgarStatus = 'Loaded $count EDGAR tickers';
                                          });
                                        } catch (e) {
                                          if (!mounted) return;
                                          setState(() {
                                            _edgarBusy = false;
                                            _edgarStatus = 'Error: $e';
                                          });
                                        }
                                      },
                                icon: const Icon(Icons.refresh, size: 16),
                                label: const Text('Refresh EDGAR Tickers'),
                              ),
                            ],
                          ),
                          if (_nasdaqStatus.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(_nasdaqStatus, style: TextStyle(fontSize: 12, color: AppColors.ink(0.72))),
                          ],
                          if (_edgarStatus.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(_edgarStatus, style: TextStyle(fontSize: 12, color: AppColors.ink(0.72))),
                          ],
                        ],
                      ),
                    ),
                    _stepCard(
                      step: 2,
                      title: 'Liquidity Thresholds',
                      subtitle: 'Promote tickers above 20-day avg dollar volume; keep history for demoted ones.',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Min Equity \$Vol: \$${_minEquityVolM.round()}M/day',
                            style: TextStyle(fontSize: 12, color: AppColors.ink(0.72)),
                          ),
                          Slider(
                            value: _minEquityVolM,
                            min: 1,
                            max: 100,
                            divisions: 99,
                            label: '\$${_minEquityVolM.round()}M',
                            onChanged: (v) => setState(() => _minEquityVolM = v.roundToDouble()),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Min ETF \$Vol: \$${_minEtfVolM.round()}M/day',
                            style: TextStyle(fontSize: 12, color: AppColors.ink(0.72)),
                          ),
                          Slider(
                            value: _minEtfVolM,
                            min: 1,
                            max: 50,
                            divisions: 49,
                            label: '\$${_minEtfVolM.round()}M',
                            onChanged: (v) => setState(() => _minEtfVolM = v.roundToDouble()),
                          ),
                          const SizedBox(height: 6),
                          FilledButton.tonalIcon(
                            onPressed: _thresholdBusy
                                ? null
                                : () async {
                                    setState(() {
                                      _thresholdBusy = true;
                                      _thresholdStatus = 'Evaluating 20-day avg \$vol...';
                                    });
                                    try {
                                      await ApiKeys.setMinEquityDollarVolM(_minEquityVolM);
                                      await ApiKeys.setMinEtfDollarVolM(_minEtfVolM);
                                      final res = await SyncService.applyLiquidityThresholds(
                                        db: widget.db.rawDb,
                                        minEquityDollarVolM: _minEquityVolM,
                                        minEtfDollarVolM: _minEtfVolM,
                                      );
                                      widget.onSummaryChanged();
                                      if (!mounted) return;
                                      setState(() {
                                        _thresholdBusy = false;
                                        _thresholdStatus =
                                            'Promoted ${res.promoted} • Demoted ${res.demoted} • Unchanged ${res.unchanged}';
                                      });
                                    } catch (e) {
                                      if (!mounted) return;
                                      setState(() {
                                        _thresholdBusy = false;
                                        _thresholdStatus = 'Error: $e';
                                      });
                                    }
                                  },
                            icon: const Icon(Icons.filter_alt_outlined, size: 16),
                            label: const Text('Apply Liquidity Thresholds'),
                          ),
                          if (_thresholdStatus.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(_thresholdStatus, style: TextStyle(fontSize: 12, color: AppColors.ink(0.72))),
                          ],
                        ],
                      ),
                    ),
                    _stepCard(
                      step: 3,
                      title: 'API Keys & Concurrency',
                      subtitle: kIsWeb
                          ? 'API keys are disabled on Web for security. Use desktop/mobile builds.'
                          : 'Stored strictly in OS Keychain / Keystore (no .env or plaintext fallback).',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: _fredController,
                            enabled: !kIsWeb,
                            obscureText: _obscureFred,
                            decoration: InputDecoration(
                              labelText: 'FRED API Key',
                              hintText: kIsWeb
                                  ? 'Disabled on Web builds'
                                  : 'api.stlouisfed.org key',
                              border: const OutlineInputBorder(),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscureFred ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                ),
                                onPressed: kIsWeb
                                    ? null
                                    : () => setState(() => _obscureFred = !_obscureFred),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _fredStatus.warning ??
                                switch (_fredStatus.source) {
                                  SecretSource.keychain =>
                                    'Secured in OS Keychain / Keystore.',
                                  SecretSource.legacyPrefsFallback =>
                                    'Temporarily reading legacy preference (keychain unavailable).',
                                  SecretSource.webDisabled =>
                                    'API keys are disabled on Web builds for security.',
                                  SecretSource.none =>
                                    'No FRED key stored yet.',
                                },
                            style: TextStyle(
                              fontSize: 11.5,
                              color: _fredStatus.warning != null ||
                                      _fredStatus.source ==
                                          SecretSource.legacyPrefsFallback
                                  ? AppColors.warning
                                  : AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Yahoo Concurrent Tasks: $_concurrency',
                            style: TextStyle(fontSize: 12, color: AppColors.ink(0.72)),
                          ),
                          Slider(
                            value: _concurrency.toDouble(),
                            min: 1,
                            max: 30,
                            divisions: 29,
                            label: '$_concurrency',
                            onChanged: (v) => setState(() => _concurrency = v.round()),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              FilledButton(
                                onPressed: () async {
                                  String statusMsg = 'Saved locally';
                                  if (!kIsWeb) {
                                    try {
                                      await ApiKeys.setFredKey(_fredController.text);
                                      statusMsg = 'Saved to OS Keychain / Keystore';
                                    } catch (e) {
                                      statusMsg = 'Settings saved; keychain write failed: $e';
                                    }
                                  }
                                  await ApiKeys.setSyncConcurrency(_concurrency);
                                  await ApiKeys.setMinEquityDollarVolM(_minEquityVolM);
                                  await ApiKeys.setMinEtfDollarVolM(_minEtfVolM);
                                  final nextStatus = await ApiKeys.getFredKeyStatus();
                                  if (!mounted) return;
                                  setState(() {
                                    _fredStatus = nextStatus;
                                    _saveStatus = statusMsg;
                                  });
                                },
                                child: const Text('Save Settings'),
                              ),
                              const SizedBox(width: 12),
                              TextButton(
                                onPressed: kIsWeb
                                    ? null
                                    : () async {
                                        _fredController.clear();
                                        await ApiKeys.setFredKey('');
                                        final nextStatus =
                                            await ApiKeys.getFredKeyStatus();
                                        if (!mounted) return;
                                        setState(() {
                                          _fredStatus = nextStatus;
                                          _saveStatus =
                                              'FRED key cleared from OS Keychain';
                                        });
                                      },
                                child: const Text('Clear FRED Key'),
                              ),
                            ],
                          ),
                          if (_saveStatus.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(_saveStatus, style: const TextStyle(fontSize: 12, color: Color(0xFF3FB950))),
                          ],
                        ],
                      ),
                    ),
                    _stepCard(
                      step: 4,
                      title: 'Sync Database',
                      subtitle: 'Runs Yahoo Finance and FRED in parallel. Automatically trues up gaps >25 days.',
                      child: ValueListenableBuilder<({bool syncing, SyncProgress? progress})>(
                        valueListenable: widget.syncState,
                        builder: (context, s, _) {
                          final p = s.progress;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FilledButton.icon(
                                onPressed: s.syncing
                                    ? widget.onStopSync
                                    : widget.onStartSync,
                                icon: Icon(
                                  s.syncing ? Icons.stop_circle_outlined : Icons.sync,
                                  size: 16,
                                ),
                                label: Text(
                                  s.syncing ? 'Stop Sync' : 'Run Yahoo + FRED Sync',
                                ),
                                style: s.syncing
                                    ? FilledButton.styleFrom(
                                        backgroundColor: const Color(0xFFF85149),
                                        foregroundColor: Colors.white,
                                      )
                                    : null,
                              ),
                              if (p != null) ...[
                                const SizedBox(height: 14),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('Yahoo Finance', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                    Text(
                                      p.yahooTotal > 0 ? '${p.yahooDone}/${p.yahooTotal}  ${p.yahooCurrent}' : 'Starting...',
                                      style: TextStyle(fontSize: 11.5, color: AppColors.ink(0.72)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                LinearProgressIndicator(
                                  value: p.yahooTotal > 0 ? (p.yahooDone / p.yahooTotal).clamp(0.0, 1.0) : null,
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('FRED Macro', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                    Text(
                                      p.fredTotal > 0
                                          ? (p.fredDone >= p.fredTotal ? '${p.fredDone}/${p.fredTotal}  Done' : '${p.fredDone}/${p.fredTotal}  ${p.fredCurrent}')
                                          : 'Waiting / no key',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: p.fredTotal > 0 && p.fredDone >= p.fredTotal
                                            ? const Color(0xFF3FB950)
                                            : AppColors.ink(0.72),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                LinearProgressIndicator(
                                  color: p.fredTotal > 0 && p.fredDone >= p.fredTotal
                                      ? const Color(0xFF3FB950)
                                      : const Color(0xFF56D4DD),
                                  value: p.fredTotal > 0 ? (p.fredDone / p.fredTotal).clamp(0.0, 1.0) : 0.0,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '${p.rowsUpserted} rows upserted • ${p.errors} errors'
                                  '${p.restatedBackfills > 0 ? " • ${p.restatedBackfills} restated" : ""}'
                                  '${s.syncing ? "" : " • Complete"}',
                                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                                ),
                                if (!s.syncing &&
                                    (p.failedYahoo.isNotEmpty ||
                                        p.failedFred.isNotEmpty)) ...[
                                  const SizedBox(height: 10),
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF85149)
                                          .withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: const Color(0xFFF85149)
                                            .withValues(alpha: 0.4),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '${p.failedYahoo.length + p.failedFred.length} failed item(s)',
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: Color(0xFFFF7B72),
                                                ),
                                              ),
                                            ),
                                            if (widget.onRetryFailed != null)
                                              OutlinedButton.icon(
                                                onPressed: () =>
                                                    widget.onRetryFailed!(
                                                  p.failedYahoo.keys.toSet(),
                                                  p.failedFred.keys.toSet(),
                                                ),
                                                icon: const Icon(
                                                  Icons.refresh,
                                                  size: 14,
                                                ),
                                                label: const Text(
                                                  'Retry Failed',
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxHeight: 120,
                                          ),
                                          child: SingleChildScrollView(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                for (final e
                                                    in p.failedYahoo.entries)
                                                  Text(
                                                    '${e.key}: ${e.value}',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: AppColors.ink(0.72),
                                                    ),
                                                  ),
                                                for (final e
                                                    in p.failedFred.entries)
                                                  Text(
                                                    'FRED ${e.key}: ${e.value}',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: AppColors.ink(0.72),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

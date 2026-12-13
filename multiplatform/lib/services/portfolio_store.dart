import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/saved_portfolio.dart';
import 'diagnostics_log.dart';

class PortfolioStore extends ChangeNotifier {
  static const _storageKey = 'fc_saved_portfolios_v1';

  PortfolioStore._internal();
  static final PortfolioStore instance = PortfolioStore._internal();

  /// Creates an isolated store instance (useful for unit tests).
  factory PortfolioStore.forTest() => PortfolioStore._internal();

  List<SavedPortfolio> _portfolios = [];
  bool _loaded = false;

  List<SavedPortfolio> get portfolios => List.unmodifiable(_portfolios);
  bool get isLoaded => _loaded;

  static List<SavedPortfolio> starterPortfolios() {
    final now = DateTime.now();
    return [
      SavedPortfolio(
        id: 'starter-60-40',
        name: '60/40 Classic',
        benchmarkTicker: 'VOO',
        notes: 'Core US equity + aggregate bond baseline.',
        updatedAt: now,
        holdings: const [
          PortfolioHolding(ticker: 'VOO', name: 'Vanguard S&P 500 ETF', weightPct: 60),
          PortfolioHolding(ticker: 'BND', name: 'Vanguard Total Bond Market', weightPct: 40),
        ],
      ),
      SavedPortfolio(
        id: 'starter-scv',
        name: 'Small-Cap Value Basket',
        benchmarkTicker: 'IJS',
        notes: 'Equal-weight SCV factor tilt basket.',
        updatedAt: now,
        holdings: const [
          PortfolioHolding(ticker: 'IJS', name: 'iShares S&P 600 Value', weightPct: 25),
          PortfolioHolding(ticker: 'IWN', name: 'iShares Russell 2000 Value', weightPct: 25),
          PortfolioHolding(ticker: 'RZV', name: 'Invesco S&P 600 Pure Value', weightPct: 25),
          PortfolioHolding(ticker: 'VBR', name: 'Vanguard Small-Cap Value', weightPct: 25),
        ],
      ),
    ];
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    await reload();
  }

  Future<void> reload() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.trim().isEmpty) {
        _portfolios = starterPortfolios();
        await _persist(prefs);
      } else {
        _portfolios = SavedPortfolio.decodeList(raw);
      }
    } catch (e) {
      DiagnosticsLog.instance.log(
        'PortfolioStore',
        'SharedPreferences unavailable, using in-memory fallback: $e',
        isError: true,
      );
      // Fallback to in-memory starters if plugin isn't registered yet (e.g. hot-restart after pub add)
      if (_portfolios.isEmpty) {
        _portfolios = starterPortfolios();
      }
    }
    _loaded = true;
    notifyListeners();
  }

  Future<SavedPortfolio> savePortfolio({
    String? id,
    required String name,
    required List<PortfolioHolding> holdings,
    String benchmarkTicker = 'VOO',
    String notes = '',
  }) async {
    await ensureLoaded();
    final cleanId = (id != null && id.trim().isNotEmpty)
        ? id.trim()
        : 'pf-${DateTime.now().microsecondsSinceEpoch}';
    final item = SavedPortfolio(
      id: cleanId,
      name: name.trim().isEmpty ? 'Untitled Portfolio' : name.trim(),
      holdings: holdings,
      benchmarkTicker: benchmarkTicker.trim().toUpperCase(),
      notes: notes.trim(),
      updatedAt: DateTime.now(),
    );

    final idx = _portfolios.indexWhere((p) => p.id == cleanId);
    if (idx >= 0) {
      _portfolios[idx] = item;
    } else {
      _portfolios.insert(0, item);
    }

    await _persistCurrent();
    notifyListeners();
    return item;
  }

  Future<void> deletePortfolio(String id) async {
    await ensureLoaded();
    _portfolios.removeWhere((p) => p.id == id);
    await _persistCurrent();
    notifyListeners();
  }

  String exportJson() => SavedPortfolio.encodeList(_portfolios);

  Future<int> importJson(String raw, {bool replace = false}) async {
    await ensureLoaded();
    final incoming = SavedPortfolio.decodeList(raw);
    if (replace) {
      _portfolios = incoming;
    } else {
      final existingIds = _portfolios.map((p) => p.id).toSet();
      for (final p in incoming) {
        if (existingIds.contains(p.id)) {
          final idx = _portfolios.indexWhere((e) => e.id == p.id);
          _portfolios[idx] = p;
        } else {
          _portfolios.add(p);
        }
      }
    }
    await _persistCurrent();
    notifyListeners();
    return incoming.length;
  }

  Future<void> _persistCurrent() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await _persist(prefs);
    } catch (e) {
      DiagnosticsLog.instance.log(
        'PortfolioStore',
        'Persist skipped (in-memory only): $e',
        isError: true,
      );
    }
  }

  Future<void> _persist(SharedPreferences prefs) async {
    await prefs.setString(_storageKey, SavedPortfolio.encodeList(_portfolios));
  }
}

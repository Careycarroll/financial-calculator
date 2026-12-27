import 'dart:async';

import '../../domain/models/company.dart';
import '../../domain/repositories/ticker_repository.dart';
import '../../../../services/diagnostics_log.dart';
import '../cache/research_cache.dart';
import '../sources/bundled_tickers.dart';
import '../sources/sec_edgar_ticker_source.dart';

/// Cached [TickerRepository] backed by SEC EDGAR, persistent storage, and [bundledTickers].
class TickerRepositoryImpl implements TickerRepository {
  TickerRepositoryImpl(
    this._source, {
    this._cache,
    this._fallbackTickers = bundledTickers,
    Duration Function()? cacheTtlProvider,
    DateTime Function()? clock,
  }) : _cacheTtlProvider = cacheTtlProvider ?? (() => const Duration(days: 7)),
       _clock = clock ?? DateTime.now;

  final SecEdgarTickerSource _source;
  final ResearchCache? _cache;
  final List<Company> _fallbackTickers;
  final Duration Function() _cacheTtlProvider;
  final DateTime Function() _clock;

  List<Company>? _cachedCompanies;
  DateTime? _loadedAt;
  Future<List<Company>>? _inFlightLoad;

  bool get isUsingFallback => _cachedCompanies == null;

  bool get _hasFreshCache {
    final cached = _cachedCompanies;
    final loadedAt = _loadedAt;
    return cached != null &&
        loadedAt != null &&
        _clock().difference(loadedAt) < _cacheTtlProvider();
  }

  /// Triggers a non-blocking background refresh of the SEC ticker directory.
  void warmUp() {
    if (_hasFreshCache || _inFlightLoad != null) return;
    unawaited(_ensureLoaded());
  }

  /// Forces a fresh remote download of SEC EDGAR company_tickers.json and updates the cache.
  Future<int> forceRefresh() async {
    final remote = await _source.fetchAll();
    if (remote.isNotEmpty) {
      _cachedCompanies = remote;
      _loadedAt = _clock();
      await _cache?.writeTickers(remote);
      return remote.length;
    }
    return 0;
  }

  Future<List<Company>> _ensureLoaded() async {
    if (_hasFreshCache) {
      return _cachedCompanies!;
    }

    if (_inFlightLoad != null) {
      return _inFlightLoad!;
    }

    final future = _loadRemoteWithFallback();
    _inFlightLoad = future;
    try {
      return await future;
    } finally {
      _inFlightLoad = null;
    }
  }

  Future<List<Company>> _loadRemoteWithFallback() async {
    if (_cache != null) {
      final persisted = await _cache.readTickers(_cacheTtlProvider());
      if (persisted != null && persisted.isNotEmpty) {
        _cachedCompanies = persisted;
        _loadedAt = _clock();
        return persisted;
      }
    }

    try {
      final remote = await _source.fetchAll();
      if (remote.isNotEmpty) {
        _cachedCompanies = remote;
        _loadedAt = _clock();
        await _cache?.writeTickers(remote);
        return remote;
      }
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'TickerRepo',
        'Remote SEC ticker refresh failed; using cached/bundled list',
        e,
        isError: false,
      );
    }
    return _cachedCompanies ?? _fallbackTickers;
  }

  @override
  Future<List<Company>> search(String query, {int limit = 15}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    // Kick off remote refresh in the background so typing stays instantaneous.
    warmUp();
    final companies = _cachedCompanies ?? _fallbackTickers;
    final upper = trimmed.toUpperCase();
    final lower = trimmed.toLowerCase();

    final scored = <({Company company, int score})>[];
    for (final company in companies) {
      final score = _matchScore(company, upper: upper, lower: lower);
      if (score > 0) {
        scored.add((company: company, score: score));
      }
    }

    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      final byTickerLen = a.company.ticker.length.compareTo(
        b.company.ticker.length,
      );
      if (byTickerLen != 0) return byTickerLen;
      return a.company.ticker.compareTo(b.company.ticker);
    });

    return scored
        .take(limit)
        .map((entry) => entry.company)
        .toList(growable: false);
  }

  @override
  Future<Company?> resolveExact(String tickerOrName) async {
    final trimmed = tickerOrName.trim();
    if (trimmed.isEmpty) return null;

    final upper = trimmed.toUpperCase();
    final lower = trimmed.toLowerCase();

    // Check already-available companies first for instant resolution.
    final quickMatch = _findExact(
      _cachedCompanies ?? _fallbackTickers,
      upper: upper,
      lower: lower,
    );
    if (quickMatch != null) return quickMatch;

    // Otherwise await the full SEC directory for less-common tickers.
    final allCompanies = await _ensureLoaded();
    return _findExact(allCompanies, upper: upper, lower: lower);
  }

  static Company? _findExact(
    List<Company> companies, {
    required String upper,
    required String lower,
  }) {
    for (final company in companies) {
      if (company.ticker == upper) return company;
    }
    for (final company in companies) {
      if (company.name.toLowerCase() == lower) return company;
    }
    return null;
  }

  static int _matchScore(
    Company company, {
    required String upper,
    required String lower,
  }) {
    if (company.ticker == upper) return 100;
    if (company.ticker.startsWith(upper)) return 80;

    final lowerName = company.name.toLowerCase();
    if (lowerName == lower) return 75;
    if (lowerName.startsWith(lower)) return 60;
    if (lowerName.contains(lower)) return 40;
    if (company.ticker.contains(upper)) return 25;
    return 0;
  }
}

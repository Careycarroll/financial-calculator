import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../../services/diagnostics_log.dart';
import '../../domain/models/company.dart';
import '../../domain/models/feed_item.dart';
import '../../domain/models/financial_snapshot.dart';

/// Persistent cache for feeds, XBRL financial snapshots, and SEC ticker lists.
abstract interface class ResearchCache {
  Future<List<FeedItem>?> readFeed(String cacheKey, Duration ttl);
  Future<void> writeFeed(String cacheKey, List<FeedItem> items);

  Future<FinancialSnapshot?> readSnapshot(String cik10, Duration ttl);
  Future<void> writeSnapshot(String cik10, FinancialSnapshot snapshot);

  Future<List<Company>?> readTickers(Duration ttl);
  Future<void> writeTickers(List<Company> companies);

  Future<void> clearAll();
}

/// [ResearchCache] backed by `SharedPreferences` (Android/macOS/Web localStorage).
class SharedPrefsResearchCache implements ResearchCache {
  SharedPrefsResearchCache({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const String _feedPrefix = 'cr_feed_v1:';
  static const String _snapshotPrefix = 'cr_snapshot_v1:';
  static const String _tickersKey = 'cr_tickers_v1';

  final DateTime Function() _clock;
  SharedPreferences? _prefs;

  Future<SharedPreferences> get _instance async =>
      _prefs ??= await SharedPreferences.getInstance();

  bool _isFresh(int savedAtMs, Duration ttl) {
    final ageMs = _clock().millisecondsSinceEpoch - savedAtMs;
    return ageMs >= 0 && ageMs < ttl.inMilliseconds;
  }

  @override
  Future<List<FeedItem>?> readFeed(String cacheKey, Duration ttl) async {
    try {
      final prefs = await _instance;
      final raw = prefs.getString('$_feedPrefix$cacheKey');
      if (raw == null) return null;

      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final savedAt = decoded['savedAt'] as int?;
      if (savedAt == null || !_isFresh(savedAt, ttl)) return null;

      final itemsRaw = decoded['items'] as List<dynamic>? ?? const [];
      return itemsRaw
          .map((e) => FeedItem.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'ResearchCache',
        'Failed to read cached feed "$cacheKey"',
        e,
      );
      return null;
    }
  }

  @override
  Future<void> writeFeed(String cacheKey, List<FeedItem> items) async {
    try {
      final prefs = await _instance;
      final payload = jsonEncode({
        'savedAt': _clock().millisecondsSinceEpoch,
        'items': items.map((e) => e.toJson()).toList(growable: false),
      });
      await prefs.setString('$_feedPrefix$cacheKey', payload);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'ResearchCache',
        'Failed to write cached feed "$cacheKey"',
        e,
      );
    }
  }

  @override
  Future<FinancialSnapshot?> readSnapshot(String cik10, Duration ttl) async {
    try {
      final prefs = await _instance;
      final raw = prefs.getString('$_snapshotPrefix$cik10');
      if (raw == null) return null;

      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final savedAt = decoded['savedAt'] as int?;
      if (savedAt == null || !_isFresh(savedAt, ttl)) return null;

      final data = decoded['snapshot'] as Map<String, dynamic>?;
      if (data == null) return null;
      return FinancialSnapshot.fromJson(data);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'ResearchCache',
        'Failed to read cached snapshot "$cik10"',
        e,
      );
      return null;
    }
  }

  @override
  Future<void> writeSnapshot(String cik10, FinancialSnapshot snapshot) async {
    try {
      final prefs = await _instance;
      final payload = jsonEncode({
        'savedAt': _clock().millisecondsSinceEpoch,
        'snapshot': snapshot.toJson(),
      });
      await prefs.setString('$_snapshotPrefix$cik10', payload);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'ResearchCache',
        'Failed to write cached snapshot "$cik10"',
        e,
      );
    }
  }

  @override
  Future<List<Company>?> readTickers(Duration ttl) async {
    try {
      final prefs = await _instance;
      final raw = prefs.getString(_tickersKey);
      if (raw == null) return null;

      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final savedAt = decoded['savedAt'] as int?;
      if (savedAt == null || !_isFresh(savedAt, ttl)) return null;

      final listRaw = decoded['companies'] as List<dynamic>? ?? const [];
      return listRaw
          .map((e) => Company.fromSecJson(e as Map<String, dynamic>))
          .toList(growable: false);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'ResearchCache',
        'Failed to read cached SEC tickers',
        e,
      );
      return null;
    }
  }

  @override
  Future<void> writeTickers(List<Company> companies) async {
    try {
      final prefs = await _instance;
      final payload = jsonEncode({
        'savedAt': _clock().millisecondsSinceEpoch,
        'companies': companies.map((c) => c.toJson()).toList(growable: false),
      });
      await prefs.setString(_tickersKey, payload);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'ResearchCache',
        'Failed to write cached SEC tickers',
        e,
      );
    }
  }

  @override
  Future<void> clearAll() async {
    try {
      final prefs = await _instance;
      final keys = prefs.getKeys().where(
        (k) =>
            k.startsWith(_feedPrefix) ||
            k.startsWith(_snapshotPrefix) ||
            k == _tickersKey,
      );
      for (final key in keys.toList(growable: false)) {
        await prefs.remove(key);
      }
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'ResearchCache',
        'Failed to clear research cache',
        e,
      );
    }
  }
}

/// In-memory [ResearchCache] for unit tests and ephemeral sessions.
class InMemoryResearchCache implements ResearchCache {
  InMemoryResearchCache({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Map<String, ({int savedAt, List<FeedItem> items})> _feeds = {};
  final Map<String, ({int savedAt, FinancialSnapshot snapshot})> _snapshots =
      {};
  ({int savedAt, List<Company> companies})? _tickers;

  bool _isFresh(int savedAtMs, Duration ttl) {
    final ageMs = _clock().millisecondsSinceEpoch - savedAtMs;
    return ageMs >= 0 && ageMs < ttl.inMilliseconds;
  }

  @override
  Future<List<FeedItem>?> readFeed(String cacheKey, Duration ttl) async {
    final entry = _feeds[cacheKey];
    if (entry == null || !_isFresh(entry.savedAt, ttl)) return null;
    return entry.items;
  }

  @override
  Future<void> writeFeed(String cacheKey, List<FeedItem> items) async {
    _feeds[cacheKey] = (savedAt: _clock().millisecondsSinceEpoch, items: items);
  }

  @override
  Future<FinancialSnapshot?> readSnapshot(String cik10, Duration ttl) async {
    final entry = _snapshots[cik10];
    if (entry == null || !_isFresh(entry.savedAt, ttl)) return null;
    return entry.snapshot;
  }

  @override
  Future<void> writeSnapshot(String cik10, FinancialSnapshot snapshot) async {
    _snapshots[cik10] = (
      savedAt: _clock().millisecondsSinceEpoch,
      snapshot: snapshot,
    );
  }

  @override
  Future<List<Company>?> readTickers(Duration ttl) async {
    final entry = _tickers;
    if (entry == null || !_isFresh(entry.savedAt, ttl)) return null;
    return entry.companies;
  }

  @override
  Future<void> writeTickers(List<Company> companies) async {
    _tickers = (savedAt: _clock().millisecondsSinceEpoch, companies: companies);
  }

  @override
  Future<void> clearAll() async {
    _feeds.clear();
    _snapshots.clear();
    _tickers = null;
  }
}

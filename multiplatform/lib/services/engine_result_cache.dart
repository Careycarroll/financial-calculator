import 'dart:collection';

/// Bounded LRU cache for deterministic engine results keyed by `runId`
/// or canonical input signature. Keeps RAM strictly capped while avoiding
/// redundant recalculations when switching tabs or revisiting unchanged inputs.
class EngineResultCache<T> {
  final int maxEntries;
  final LinkedHashMap<String, T> _map = LinkedHashMap<String, T>();

  int _hits = 0;
  int _misses = 0;

  EngineResultCache({this.maxEntries = 24})
      : assert(maxEntries > 0, 'maxEntries must be positive');

  int get size => _map.length;
  int get hits => _hits;
  int get misses => _misses;

  double get hitRatePct {
    final total = _hits + _misses;
    return total == 0 ? 0.0 : (_hits / total) * 100.0;
  }

  /// Returns cached value for [key] (refreshing recency), or computes and
  /// stores it via [compute], evicting the least-recently-used entry if full.
  T getOrCompute(String key, T Function() compute) {
    final existing = _map.remove(key);
    if (existing != null) {
      _map[key] = existing;
      _hits++;
      return existing;
    }
    _misses++;
    final value = compute();
    if (_map.length >= maxEntries) {
      _map.remove(_map.keys.first);
    }
    _map[key] = value;
    return value;
  }

  void clear() {
    _map.clear();
    _hits = 0;
    _misses = 0;
  }

  /// Fast 64-bit FNV-1a hex fingerprint over arbitrary scalar/iterable parts,
  /// used by engine adapters so cached results never serve stale data when
  /// underlying series change between calls (#309).
  static String fingerprint(Iterable<Object?> parts) {
    var hash = 0xcbf29ce484222325;
    const prime = 0x100000001b3;

    void feedString(String s) {
      for (var i = 0; i < s.length; i++) {
        hash ^= s.codeUnitAt(i);
        hash = (hash * prime) & 0xffffffffffffffff;
      }
      hash ^= 0x1f; // field separator
      hash = (hash * prime) & 0xffffffffffffffff;
    }

    void feedObject(Object? obj) {
      if (obj == null) {
        feedString('null');
      } else if (obj is num) {
        feedString(obj.isNaN ? 'NaN' : obj.toString());
      } else if (obj is Iterable) {
        feedString('[');
        for (final item in obj) {
          feedObject(item);
        }
        feedString(']');
      } else {
        feedString(obj.toString());
      }
    }

    for (final p in parts) {
      feedObject(p);
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }
}

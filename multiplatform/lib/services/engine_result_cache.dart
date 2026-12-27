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

  /// Fast dual 32-bit FNV-1a hex fingerprint (JS/`dart2js`-safe) over
  /// arbitrary scalar/iterable parts, used by engine adapters so cached
  /// results never serve stale data when underlying series change (#309).
  static String fingerprint(Iterable<Object?> parts) {
    var h1 = 0x811c9dc5;
    var h2 = 0x050c5d1f;

    void feedCodeUnit(int code) {
      h1 ^= code;
      h1 = (h1 + (h1 << 1) + (h1 << 4) + (h1 << 7) + (h1 << 8) + (h1 << 24)) &
          0xffffffff;
      h2 ^= (code * 31) & 0xffffffff;
      h2 = (h2 + (h2 << 1) + (h2 << 4) + (h2 << 7) + (h2 << 8) + (h2 << 24)) &
          0xffffffff;
    }

    void feedString(String s) {
      for (var i = 0; i < s.length; i++) {
        feedCodeUnit(s.codeUnitAt(i));
      }
      feedCodeUnit(0x1f); // field separator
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
    return '${h1.toRadixString(16).padLeft(8, '0')}'
        '${h2.toRadixString(16).padLeft(8, '0')}';
  }
}

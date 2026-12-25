import 'package:flutter_test/flutter_test.dart';

import 'package:financial_calculator/services/engine_result_cache.dart';

void main() {
  group('EngineResultCache', () {
    test('caches hits, tracks misses, and evicts least-recently-used entry', () {
      final cache = EngineResultCache<int>(maxEntries: 2);
      var computes = 0;

      int compute(int v) {
        computes++;
        return v;
      }

      expect(cache.getOrCompute('a', () => compute(1)), 1);
      expect(cache.getOrCompute('b', () => compute(2)), 2);
      expect(cache.getOrCompute('a', () => compute(99)), 1); // hit refreshes 'a'
      expect(cache.getOrCompute('c', () => compute(3)), 3); // evicts 'b'

      expect(cache.size, 2);
      expect(cache.hits, 1);
      expect(cache.misses, 3);
      expect(computes, 3);

      // 'b' was evicted so it must recompute
      expect(cache.getOrCompute('b', () => compute(20)), 20);
      expect(computes, 4);
    });

    test('clear resets entries and counters', () {
      final cache = EngineResultCache<String>(maxEntries: 4);
      cache.getOrCompute('k', () => 'v');
      cache.clear();
      expect(cache.size, 0);
      expect(cache.hits, 0);
      expect(cache.misses, 0);
      expect(cache.hitRatePct, 0.0);
    });
  });
}

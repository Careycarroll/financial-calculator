import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:financial_calculator/models/saved_portfolio.dart';
import 'package:financial_calculator/services/portfolio_store.dart';

void main() {
  group('SavedPortfolio & PortfolioStore', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('SavedPortfolio normalizes weights to 100%', () {
      final pf = SavedPortfolio(
        id: 'test-1',
        name: 'Test',
        updatedAt: DateTime(2026, 1, 1),
        holdings: const [
          PortfolioHolding(ticker: 'voo', weightPct: 30),
          PortfolioHolding(ticker: 'bnd', weightPct: 10),
        ],
      );
      final norm = pf.normalized();
      expect(norm.totalWeightPct, closeTo(100.0, 1e-6));
      expect(norm.holdings[0].weightPct, closeTo(75.0, 1e-6));
      expect(norm.holdings[1].weightPct, closeTo(25.0, 1e-6));
    });

    test('PortfolioStore seeds starters, saves, deletes, and imports JSON', () async {
      final store = PortfolioStore.forTest();
      await store.ensureLoaded();
      expect(store.portfolios.length, 2);

      final saved = await store.savePortfolio(
        name: 'Custom All-Equity',
        holdings: const [
          PortfolioHolding(ticker: 'VOO', weightPct: 70),
          PortfolioHolding(ticker: 'IJS', weightPct: 30),
        ],
        benchmarkTicker: 'VOO',
        notes: 'Tilted growth + SCV',
      );
      expect(store.portfolios.length, 3);
      expect(store.portfolios.first.id, saved.id);

      final exported = store.exportJson();
      await store.deletePortfolio(saved.id);
      expect(store.portfolios.length, 2);

      final importedCount = await store.importJson(exported, replace: true);
      expect(importedCount, 3);
      expect(store.portfolios.any((p) => p.name == 'Custom All-Equity'), isTrue);
    });
  });
}

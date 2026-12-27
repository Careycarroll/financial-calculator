import 'package:financial_calculator/engine/fx_decomposition_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FX decomposition engine (#299)', () {
    test('exact multiplicative identity holds for USD and local inputs', () {
      const asset = [
        (date: '2024-01', ret: 0.04),
        (date: '2024-02', ret: -0.025),
        (date: '2024-03', ret: 0.03),
      ];
      const fx = [
        (date: '2024-01', fxReturn: 0.015),
        (date: '2024-02', fxReturn: -0.03),
        (date: '2024-03', fxReturn: 0.01),
      ];

      final res = decomposeFxReturns(
        assetReturns: asset,
        fxReturns: fx,
        returnsAreUsd: true,
        hedgeRatio: 1.0,
        domesticRatePct: 5.0,
        foreignRatePct: 3.0,
      );

      for (final row in res.rows) {
        expect(
          row.localReturn + row.fxReturn + row.crossTerm,
          closeTo(row.usdReturn, 1e-12),
        );
        expect(row.crossTerm, closeTo(row.localReturn * row.fxReturn, 1e-12));
        // Full hedge at 100% replaces fxReturn with monthly rate differential carry.
        expect(row.hedgeCarry, closeTo((0.05 - 0.03) / 12.0, 1e-12));
        expect(
          row.hedgedReturn,
          closeTo((1 + row.localReturn) * (1 + row.hedgeCarry) - 1, 1e-12),
        );
      }
    });

    test('handles both usdPerForeign (DEXUSEU) and foreignPerUsd (DEXJPUS) quotes', () {
      final spots = parseFxSpotCsv('2024-01,100.0\n2024-02,110.0\n');
      final usdPer = fxReturnsFromSpotSeries(
        spots,
        convention: FxQuoteConvention.usdPerForeign,
      );
      final perUsd = fxReturnsFromSpotSeries(
        spots,
        convention: FxQuoteConvention.foreignPerUsd,
      );
      expect(usdPer.single.fxReturn, closeTo(0.10, 1e-12));
      expect(perUsd.single.fxReturn, closeTo((100.0 / 110.0) - 1.0, 1e-12));
    });
  });
}

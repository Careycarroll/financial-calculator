import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:financial_calculator/engine/factor_engine.dart';

void main() {
  group('FactorEngine unit tests', () {
    test('invertMatrix inverts 2x2 matrix accurately', () {
      final inv = invertMatrix([
        [4.0, 7.0],
        [2.0, 6.0],
      ]);
      expect(inv[0][0], closeTo(0.6, 1e-9));
      expect(inv[0][1], closeTo(-0.7, 1e-9));
      expect(inv[1][0], closeTo(-0.2, 1e-9));
      expect(inv[1][1], closeTo(0.4, 1e-9));
    });

    test('runMultivariateRegression recovers exact OLS coefficients', () {
      // y = 0.002 + 1.2 * mkt + 0.6 * smb
      final data = List.generate(24, (i) {
        final mkt = (i % 5 - 2) * 0.01;
        final smb = ((i * 3) % 7 - 3) * 0.008;
        final y = 0.002 + 1.2 * mkt + 0.6 * smb;
        return AlignedFactorPoint(
          date: '2020-${(i + 1).toString().padLeft(2, '0')}',
          fundReturn: y + 0.001,
          rf: 0.001,
          fundExcess: y,
          factors: FactorObservation(
            date: '2020-${(i + 1).toString().padLeft(2, '0')}',
            mktRf: mkt,
            smb: smb,
            hml: 0.0,
            rmw: 0.0,
            cma: 0.0,
            mom: 0.0,
            rf: 0.001,
          ),
        );
      });

      final res = runMultivariateRegression(data, ['mkt_rf', 'smb']);
      expect(res.rSquared, closeTo(1.0, 1e-9));
      expect(res.alpha.monthly, closeTo(0.002, 1e-9));
      expect(res.loadings[0].beta, closeTo(1.2, 1e-9));
      expect(res.loadings[1].beta, closeTo(0.6, 1e-9));
    });

    test('FF3 regression on empirical IJS dataset confirms Small-Cap Value tilt', () {
      final file = File('assets/data/factor_data.json');
      expect(file.existsSync(), isTrue);

      final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final ds = FactorDataset.fromJson(raw);
      final ijs = ds.preloadedFunds.firstWhere((f) => f.ticker == 'IJS');

      final aligned = alignFundWithFactors(ijs.returns, ds.factorSeries);
      expect(aligned.length, greaterThan(100));

      final res = runMultivariateRegression(
        aligned,
        ['mkt_rf', 'smb', 'hml'],
        definitions: ds.definitions,
      );
      expect(res.rSquared, greaterThan(0.80));
      final smb = res.loadings.firstWhere((l) => l.key == 'smb');
      final hml = res.loadings.firstWhere((l) => l.key == 'hml');
      expect(smb.beta, greaterThan(0.6));
      expect(hml.beta, greaterThan(0.1));

      final rolling = runRollingFactorRegression(
        aligned,
        ['mkt_rf', 'smb', 'hml'],
        windowMonths: 36,
      );
      expect(rolling.length, greaterThan(50));
    });
  });
}

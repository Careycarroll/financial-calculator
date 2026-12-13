import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:financial_calculator/engine/capm_engine.dart';
import 'package:financial_calculator/engine/factor_engine.dart';

void main() {
  group('CapmEngine unit tests', () {
    test('self-regression yields beta=1, R2=1, alpha=0, trackingError=0', () {
      final rets = List.generate(
        24,
        (i) => MonthlyReturnPoint(
          date: '2022-${(i % 12 + 1).toString().padLeft(2, '0')}',
          ret: (i % 4 - 1) * 0.02 + 0.01,
        ),
      );
      final fund = FactorFund(ticker: 'VOO', name: 'VOO', returns: rets);
      final res = analyzeFundCapm(fund, fund, annualRf: 0.03)!;

      expect(res.capm.beta, closeTo(1.0, 1e-6));
      expect(res.capm.rSquared, closeTo(1.0, 1e-6));
      expect(res.capm.annualizedAlpha, closeTo(0.0, 1e-6));
      expect(res.capm.trackingError, closeTo(0.0, 1e-6));
    });

    test('empirical IJS vs VOO CAPM analysis computes realistic beta and drawdown', () {
      final file = File('assets/data/factor_data.json');
      final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final ds = FactorDataset.fromJson(raw);

      final ijs = ds.preloadedFunds.firstWhere((f) => f.ticker == 'IJS');
      final iwn = ds.preloadedFunds.firstWhere((f) => f.ticker == 'IWN');

      final res = analyzeFundCapm(ijs, iwn, annualRf: 0.03);
      expect(res, isNotNull);
      expect(res!.capm.beta, greaterThan(0.8));
      expect(res.risk.annualVolatility, greaterThan(0.10));
      expect(res.risk.maxDrawdown, lessThan(0.0));
    });
  });
}

import 'dart:math' as math;

import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/engine/tactical_engine.dart';
import 'package:financial_calculator/engine/trading_friction_engine.dart';
import 'package:financial_calculator/engine/walk_forward_engine.dart';
import 'package:flutter_test/flutter_test.dart';

FactorFund _syntheticFund(String ticker, int seed, double drift, double vol,
    {int months = 96, int startYear = 2016}) {
  final rng = math.Random(seed);
  final returns = <MonthlyReturnPoint>[];
  var year = startYear;
  var month = 1;
  for (var i = 0; i < months; i++) {
    final ym = '$year-${month.toString().padLeft(2, '0')}';
    final z = (rng.nextDouble() + rng.nextDouble() + rng.nextDouble() - 1.5) * 2.0;
    final seasonal = 0.008 * math.sin(i * 0.25 + seed);
    returns.add(MonthlyReturnPoint(date: ym, ret: drift + seasonal + vol * z));
    month++;
    if (month > 12) {
      month = 1;
      year++;
    }
  }
  return FactorFund(
    ticker: ticker,
    name: ticker,
    returns: returns,
  );
}

List<FactorFund> _perturbAfter(List<FactorFund> funds, String cutoffYm) => [
      for (final f in funds)
        FactorFund(
          ticker: f.ticker,
          name: f.name,
          returns: [
            for (final r in f.returns)
              r.date.compareTo(cutoffYm) > 0
                  ? MonthlyReturnPoint(date: r.date, ret: r.ret * -4.0 + 0.15)
                  : r,
          ],
        ),
    ];

void main() {
  final baseFunds = [
    _syntheticFund('EQ_A', 11, 0.008, 0.04),
    _syntheticFund('EQ_B', 23, 0.006, 0.035),
    _syntheticFund('BOND', 37, 0.003, 0.015),
  ];

  group('Walk-forward validator (#301)', () {
    test('optimizer covers 4 objectives x 2 covariance estimators with friction drag',
        () {
      final lowCost = runOptimizerWalkForwardValidation(
        funds: baseFunds,
        windowMode: WalkForwardWindowMode.rolling,
        trainMonths: 24,
        testMonths: 3,
        liquidityTier: LiquidityTier.ultraLiquidEtf,
      );
      final highCost = runOptimizerWalkForwardValidation(
        funds: baseFunds,
        windowMode: WalkForwardWindowMode.rolling,
        trainMonths: 24,
        testMonths: 3,
        liquidityTier: LiquidityTier.smallOrNicheEtf,
      );

      expect(lowCost.rows.length, equals(8));
      expect(
        lowCost.rows.map((r) => r.estimatorLabel).toSet(),
        equals({'Ledoit-Wolf', 'Sample'}),
      );
      expect(
        lowCost.rows.map((r) => r.label).toSet(),
        equals({'Max Sharpe', 'Risk Parity', 'HRP', 'Min CVaR'}),
      );

      // Every candidate has finite degradation and non-negative cost drag when turnover > 0.
      for (final row in lowCost.rows) {
        expect(row.inSampleSharpe.isFinite, isTrue);
        expect(row.oosSharpe.isFinite, isTrue);
        expect(row.sharpeDegradation, closeTo(row.oosSharpe - row.inSampleSharpe, 1e-9));
        expect(row.netOosCagr, lessThanOrEqualTo(row.oosCagr + 1e-9));
      }

      final highById = {for (final r in highCost.rows) r.id: r};
      for (final r in lowCost.rows) {
        final h = highById[r.id]!;
        if (r.annualTurnoverPct > 1.0) {
          expect(h.netOosCagr, lessThan(r.netOosCagr));
          expect(h.costDragBpsPerYear, greaterThan(r.costDragBpsPerYear));
        }
      }
    });

    test('optimizer has zero look-ahead bias under asOfDate and future perturbation',
        () {
      const cutoff = '2021-12';
      final perturbed = _perturbAfter(baseFunds, cutoff);

      final resBase = runOptimizerWalkForwardValidation(
        funds: baseFunds,
        windowMode: WalkForwardWindowMode.expanding,
        trainMonths: 24,
        testMonths: 3,
        asOfDate: cutoff,
      );
      final resPert = runOptimizerWalkForwardValidation(
        funds: perturbed,
        windowMode: WalkForwardWindowMode.expanding,
        trainMonths: 24,
        testMonths: 3,
        asOfDate: cutoff,
      );

      expect(resPert.dates, equals(resBase.dates));
      expect(resBase.endDate.compareTo(cutoff) <= 0, isTrue);

      final pertById = {for (final r in resPert.rows) r.id: r};
      for (final r in resBase.rows) {
        final p = pertById[r.id]!;
        expect(p.oosSharpe, equals(r.oosSharpe));
        expect(p.netOosCagr, equals(r.netOosCagr));
        expect(p.annualTurnoverPct, equals(r.annualTurnoverPct));
        expect(p.grossMonthlyReturns, equals(r.grossMonthlyReturns));
      }

      // Even WITHOUT asOfDate, early OOS prefix strictly <= cutoff must be identical.
      final fullBase = runOptimizerWalkForwardValidation(
        funds: baseFunds,
        windowMode: WalkForwardWindowMode.rolling,
        trainMonths: 24,
        testMonths: 3,
      );
      final fullPert = runOptimizerWalkForwardValidation(
        funds: perturbed,
        windowMode: WalkForwardWindowMode.rolling,
        trainMonths: 24,
        testMonths: 3,
      );
      final fullPertById = {for (final r in fullPert.rows) r.id: r};
      final cutIdx = fullBase.dates.indexOf(cutoff);
      expect(cutIdx, greaterThan(6));
      for (final r in fullBase.rows) {
        final p = fullPertById[r.id]!;
        expect(
          p.grossMonthlyReturns.sublist(0, cutIdx + 1),
          equals(r.grossMonthlyReturns.sublist(0, cutIdx + 1)),
        );
        expect(
          p.oosWeights.sublist(0, cutIdx + 1),
          equals(r.oosWeights.sublist(0, cutIdx + 1)),
        );
      }
    });

    test('tactical validator evaluates all 6 rules with zero look-ahead bias', () {
      const cutoff = '2021-12';
      final perturbed = _perturbAfter(baseFunds, cutoff);

      final fullBase = runTacticalWalkForwardValidation(
        riskFunds: baseFunds.sublist(0, 2),
        safeHavenFund: baseFunds[2],
        windowMode: WalkForwardWindowMode.rolling,
        trainMonths: 24,
        testMonths: 3,
        lookbackMonths: 6,
      );
      final fullPert = runTacticalWalkForwardValidation(
        riskFunds: perturbed.sublist(0, 2),
        safeHavenFund: perturbed[2],
        windowMode: WalkForwardWindowMode.rolling,
        trainMonths: 24,
        testMonths: 3,
        lookbackMonths: 6,
      );

      expect(fullBase.rows.length, equals(TacticalModel.values.length));
      final cutIdx = fullBase.dates.indexOf(cutoff);
      expect(cutIdx, greaterThan(6));

      final pertById = {for (final r in fullPert.rows) r.id: r};
      for (final r in fullBase.rows) {
        final p = pertById[r.id]!;
        expect(p.inSampleSharpe.isFinite, isTrue);
        expect(p.oosSharpe.isFinite, isTrue);
        // Every OOS weight and return <= cutoff must be bitwise identical.
        expect(
          p.oosWeights.sublist(0, cutIdx + 1),
          equals(r.oosWeights.sublist(0, cutIdx + 1)),
        );
        expect(
          p.grossMonthlyReturns.sublist(0, cutIdx + 1),
          equals(r.grossMonthlyReturns.sublist(0, cutIdx + 1)),
        );
      }
    });
  });
}

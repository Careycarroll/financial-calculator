import 'dart:math' as math;

import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/engine/factor_xray_engine.dart';
import 'package:financial_calculator/models/saved_portfolio.dart';
import 'package:financial_calculator/models/tool_validation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Generates deterministic, well-conditioned synthetic Fama-French observations
/// and linear factor funds with independent residual noise so OLS identities
/// can be verified to floating-point precision.
({
  List<FactorObservation> factors,
  List<DurationCreditObservation> rateCredit,
  List<FactorFund> funds,
}) _buildSyntheticUniverse({int months = 60}) {
  final rng = math.Random(42);
  double nextNormal() {
    final u1 = math.max(1e-12, rng.nextDouble());
    final u2 = rng.nextDouble();
    return math.sqrt(-2.0 * math.log(u1)) * math.cos(2.0 * math.pi * u2);
  }

  String fmtDate(int idx) {
    final year = 2020 + (idx ~/ 12);
    final mo = (idx % 12) + 1;
    return '$year-${mo.toString().padLeft(2, '0')}';
  }

  final factors = <FactorObservation>[];
  final rateCredit = <DurationCreditObservation>[];
  final retA = <MonthlyReturnPoint>[];
  final retB = <MonthlyReturnPoint>[];
  final retC = <MonthlyReturnPoint>[];

  for (int i = 0; i < months; i++) {
    final d = fmtDate(i);
    final f = FactorObservation(
      date: d,
      mktRf: 0.006 + 0.045 * nextNormal(),
      smb: 0.001 + 0.025 * nextNormal(),
      hml: 0.002 + 0.028 * nextNormal(),
      rmw: 0.002 + 0.018 * nextNormal(),
      cma: 0.001 + 0.016 * nextNormal(),
      mom: 0.004 + 0.032 * nextNormal(),
      rf: 0.003,
    );
    final dur = 0.001 + 0.022 * nextNormal();
    final crd = 0.002 + 0.015 * nextNormal();
    factors.add(f);
    rateCredit.add(DurationCreditObservation(
      date: d,
      duration: dur,
      credit: crd,
    ));

    // Fund A: Small-Cap Value + Quality equity tilt
    final rA = f.rf +
        0.0015 +
        1.05 * f.mktRf +
        0.65 * f.smb +
        0.55 * f.hml +
        0.35 * f.rmw -
        0.05 * f.cma +
        0.20 * f.mom +
        0.008 * nextNormal();

    // Fund B: Large-Cap Growth / Momentum equity tilt
    final rB = f.rf -
        0.0008 +
        1.10 * f.mktRf -
        0.25 * f.smb -
        0.45 * f.hml +
        0.15 * f.rmw -
        0.20 * f.cma +
        0.45 * f.mom +
        0.009 * nextNormal();

    // Fund C: Long-duration investment-grade / credit bond proxy
    final rC = f.rf +
        0.0002 +
        0.08 * f.mktRf -
        0.02 * f.smb +
        0.01 * f.hml +
        0.02 * f.rmw +
        0.03 * f.cma -
        0.01 * f.mom +
        0.95 * dur +
        0.60 * crd +
        0.004 * nextNormal();

    retA.add(MonthlyReturnPoint(date: d, ret: rA));
    retB.add(MonthlyReturnPoint(date: d, ret: rB));
    retC.add(MonthlyReturnPoint(date: d, ret: rC));
  }

  return (
    factors: factors,
    rateCredit: rateCredit,
    funds: [
      FactorFund(ticker: 'VALU', name: 'Small Value ETF', returns: retA),
      FactorFund(ticker: 'GRWT', name: 'Large Growth ETF', returns: retB),
      FactorFund(ticker: 'BOND', name: 'Core Credit Bond ETF', returns: retC),
    ],
  );
}

void main() {
  group('Stage 1 factor X-ray regression identities', () {
    test('matches direct runMultivariateRegression to < 1e-10 via OLS linearity', () {
      final u = _buildSyntheticUniverse(months: 72);
      final weights = {'VALU': 0.50, 'GRWT': 0.30, 'BOND': 0.20};

      final plan = prepareFactorXrayPlan(
        funds: u.funds,
        factorSeries: u.factors,
      );
      final xray = evaluateFactorXrayWeights(plan, weights);

      // Compute blended portfolio return series directly and run factor_engine OLS.
      final blended = <MonthlyReturnPoint>[];
      for (int i = 0; i < u.factors.length; i++) {
        final r = 0.50 * u.funds[0].returns[i].ret +
            0.30 * u.funds[1].returns[i].ret +
            0.20 * u.funds[2].returns[i].ret;
        blended.add(MonthlyReturnPoint(date: u.factors[i].date, ret: r));
      }
      final aligned = alignFundWithFactors(blended, u.factors);
      final direct = runMultivariateRegression(
        aligned,
        const ['mkt_rf', 'smb', 'hml', 'rmw', 'cma', 'mom'],
      );

      expect(xray.sampleMonths, direct.sampleSize);
      expect(xray.degreesOfFreedom, direct.degreesOfFreedom);
      expect(xray.alphaMonthly, closeTo(direct.alpha.monthly, 1e-10));
      expect(xray.alphaAnnualized, closeTo(direct.alpha.annualized, 1e-10));
      expect(xray.alphaStdError, closeTo(direct.alpha.stdError, 1e-10));
      expect(xray.alphaTStat, closeTo(direct.alpha.tStat, 1e-10));
      expect(xray.alphaPVal, closeTo(direct.alpha.pVal, 1e-10));
      expect(xray.rSquared, closeTo(direct.rSquared, 1e-10));
      expect(xray.adjRSquared, closeTo(direct.adjRSquared, 1e-10));
      expect(xray.fStat, closeTo(direct.fStat, 1e-9));
      expect(xray.residualStdErr, closeTo(direct.residualStdErr, 1e-10));

      for (final loading in direct.loadings) {
        final kind = XrayFactorKind.fromKey(loading.key)!;
        final detail = xray.exposureFor(kind);
        expect(detail.availability, FactorAvailability.available);
        expect(detail.beta, closeTo(loading.beta, 1e-10));
        expect(detail.stdError, closeTo(loading.stdError, 1e-10));
        expect(detail.tStat, closeTo(loading.tStat, 1e-10));
        expect(detail.pVal, closeTo(loading.pVal, 1e-10));
      }

      // Duration and credit must be marked unavailable when not supplied.
      expect(xray.exposureFor(XrayFactorKind.duration).availability,
          FactorAvailability.unavailable);
      expect(xray.exposureFor(XrayFactorKind.duration).beta, isNull);
      expect(xray.exposureFor(XrayFactorKind.duration).tiltLabel, 'Unavailable');
      expect(xray.exposureFor(XrayFactorKind.credit).availability,
          FactorAvailability.unavailable);
    });

    test('Euler factor variance shares + idiosyncratic share sum exactly to 1.0', () {
      final u = _buildSyntheticUniverse(months: 84);
      final plan = prepareFactorXrayPlan(
        funds: u.funds,
        factorSeries: u.factors,
        durationCreditSeries: u.rateCredit,
      );
      final res = evaluateFactorXrayWeights(
        plan,
        {'VALU': 0.40, 'GRWT': 0.25, 'BOND': 0.35},
      );

      final factorShareSum = res.exposures
          .where((e) => e.availability == FactorAvailability.available)
          .fold<double>(0.0, (s, e) => s + (e.varianceShare ?? 0.0));

      expect(factorShareSum, closeTo(res.factorVarianceShare, 1e-12));
      expect(factorShareSum + res.idiosyncraticVarianceShare, closeTo(1.0, 1e-10));
      expect(res.factorVarianceMonthly + res.idiosyncraticVarianceMonthly,
          closeTo(res.totalExcessVarianceMonthly, 1e-12));

      // Verify bond-heavy weights pick up positive duration & credit tilts.
      final bondOnly = evaluateFactorXrayWeights(
        plan,
        {'VALU': 0.0, 'GRWT': 0.0, 'BOND': 1.0},
      );
      expect(bondOnly.exposureFor(XrayFactorKind.duration).beta!, closeTo(0.95, 0.08));
      expect(bondOnly.exposureFor(XrayFactorKind.credit).beta!, closeTo(0.60, 0.08));
      expect(bondOnly.exposureFor(XrayFactorKind.duration).tiltLabel, 'Strong Long Duration');
      expect(bondOnly.exposureFor(XrayFactorKind.credit).tiltLabel, 'Strong Credit-Heavy');
    });

    test('buildDurationCreditFactors derives rate & spread returns and flags divergence', () {
      final yields = <YieldSpreadObservation>[
        const YieldSpreadObservation(
          date: '2025-01',
          treasuryYieldDecimal: 0.040,
          shortRateDecimal: 0.030,
          igSpreadDecimal: 0.010,
          hySpreadDecimal: 0.030,
        ),
        const YieldSpreadObservation(
          date: '2025-02',
          treasuryYieldDecimal: 0.050, // +100 bps shock
          shortRateDecimal: 0.030,
          igSpreadDecimal: 0.012,
          hySpreadDecimal: 0.040, // +100 bps widening
        ),
      ];
      final built = buildDurationCreditFactors(
        yields,
        treasuryDurationYears: 7.5,
        treasuryConvexity: 60.0,
        spreadDurationYears: 4.0,
        useHighYieldSpread: true,
      );

      expect(built.observations, hasLength(1));
      final obs = built.observations.single;
      // carry = (0.04-0.03)/12, shock = -7.5*0.01, convexity = 0.5*60*0.01^2
      const expectedDur = (0.01 / 12.0) - 0.075 + 0.003;
      // credit carry = 0.03/12, spread shock = -4.0*0.01
      const expectedCrd = (0.03 / 12.0) - 0.04;
      expect(obs.duration, closeTo(expectedDur, 1e-12));
      expect(obs.credit, closeTo(expectedCrd, 1e-12));

      // Verify holdings duration divergence flag when proxy metadata is supplied.
      final u = _buildSyntheticUniverse(months: 60);
      final plan = prepareFactorXrayPlan(
        funds: u.funds,
        factorSeries: u.factors,
        durationCreditSeries: u.rateCredit,
        durationProxyYears: 7.5,
      );
      final res = evaluateFactorXrayWeights(
        plan,
        {'VALU': 0.0, 'GRWT': 0.0, 'BOND': 1.0},
        fundCharacteristics: {
          'BOND': const FundCharacteristics(modifiedDurationYears: 2.0),
        },
      );
      expect(res.characteristics, isNotNull);
      expect(res.characteristics!.hasDurationDivergence, isTrue);
      expect(
        res.flags.any((f) => f.code == OverlapFlagCode.holdingsReturnDivergence),
        isTrue,
      );
    });

    test('reusing Stage-1 plan across weight sweeps handles zero weights and matches exact blend', () {
      final u = _buildSyntheticUniverse(months: 60);
      final plan = prepareFactorXrayPlan(
        funds: u.funds,
        factorSeries: u.factors,
      );

      final w1 = evaluateFactorXrayWeights(plan, {'VALU': 1.0, 'GRWT': 0.0});
      expect(w1.exposureFor(XrayFactorKind.value).beta,
          closeTo(plan.fundSummaries[0].betas[XrayFactorKind.value]!, 1e-12));

      final w2 = evaluateFactorXrayWeights(plan, {'VALU': 0.0, 'GRWT': 1.0});
      expect(w2.exposureFor(XrayFactorKind.value).beta,
          closeTo(plan.fundSummaries[1].betas[XrayFactorKind.value]!, 1e-12));

      // 50/50 blend beta is the exact average of the two standalone betas.
      final w50 = evaluateFactorXrayWeights(plan, {'VALU': 0.5, 'GRWT': 0.5});
      expect(
        w50.exposureFor(XrayFactorKind.value).beta!,
        closeTo(
          0.5 * (w1.exposureFor(XrayFactorKind.value).beta! +
              w2.exposureFor(XrayFactorKind.value).beta!),
          1e-12,
        ),
      );
    });
  });

  group('Stage 2 ETF overlap & look-through analyzer', () {
    test('detects identical (100%), disjoint (0%), and hand-calculated partial overlap', () {
      final profiles = {
        'ETF_A': const FundHoldingsProfile(
          fundTicker: 'ETF_A',
          asOfDate: '2026-09-30',
          holdings: [
            FundConstituent(ticker: 'AAPL', name: 'Apple', weight: 0.40, sector: 'Tech'),
            FundConstituent(ticker: 'MSFT', name: 'Microsoft', weight: 0.30, sector: 'Tech'),
            FundConstituent(ticker: 'JPM', name: 'JPMorgan', weight: 0.30, sector: 'Financials'),
          ],
        ),
        'ETF_A_CLONE': const FundHoldingsProfile(
          fundTicker: 'ETF_A_CLONE',
          holdings: [
            FundConstituent(ticker: 'AAPL', name: 'Apple', weight: 0.40, sector: 'Tech'),
            FundConstituent(ticker: 'MSFT', name: 'Microsoft', weight: 0.30, sector: 'Tech'),
            FundConstituent(ticker: 'JPM', name: 'JPMorgan', weight: 0.30, sector: 'Financials'),
          ],
        ),
        'ETF_B': const FundHoldingsProfile(
          fundTicker: 'ETF_B',
          holdings: [
            FundConstituent(ticker: 'AAPL', name: 'Apple', weight: 0.25, sector: 'Tech'),
            FundConstituent(ticker: 'NVDA', name: 'Nvidia', weight: 0.75, sector: 'Tech'),
          ],
        ),
        'ETF_DISJOINT': const FundHoldingsProfile(
          fundTicker: 'ETF_DISJOINT',
          holdings: [
            FundConstituent(ticker: 'XOM', name: 'Exxon', weight: 1.00, sector: 'Energy'),
          ],
        ),
      };

      final plan = prepareHoldingsOverlapPlan(
        fundTickers: ['ETF_A', 'ETF_A_CLONE', 'ETF_B', 'ETF_DISJOINT'],
        profiles: profiles,
      );

      // Pairwise checks independent of portfolio weights.
      final clonePair = plan.pairwiseOverlaps
          .firstWhere((p) => p.fundA == 'ETF_A' && p.fundB == 'ETF_A_CLONE');
      expect(clonePair.weightedOverlap, closeTo(1.0, 1e-12));
      expect(clonePair.jaccardOverlap, closeTo(1.0, 1e-12));
      expect(clonePair.severity, OverlapSeverity.redundant);

      final partialPair = plan.pairwiseOverlaps
          .firstWhere((p) => p.fundA == 'ETF_A' && p.fundB == 'ETF_B');
      // Only AAPL shared: min(0.40, 0.25) = 0.25; Jaccard = 1 / 4 = 0.25
      expect(partialPair.weightedOverlap, closeTo(0.25, 1e-12));
      expect(partialPair.jaccardOverlap, closeTo(0.25, 1e-12));
      expect(partialPair.severity, OverlapSeverity.moderate);

      final disjointPair = plan.pairwiseOverlaps
          .firstWhere((p) => p.fundA == 'ETF_A' && p.fundB == 'ETF_DISJOINT');
      expect(disjointPair.weightedOverlap, 0.0);
      expect(disjointPair.jaccardOverlap, 0.0);
      expect(disjointPair.severity, OverlapSeverity.low);

      // Weighted look-through check: 60% ETF_A + 40% ETF_B
      final res = evaluateHoldingsOverlap(plan, {'ETF_A': 0.60, 'ETF_B': 0.40});
      // AAPL: 0.24 + 0.10 = 0.34; NVDA: 0.30; MSFT: 0.18; JPM: 0.18
      expect(res.lookThroughHoldings.first.ticker, 'AAPL');
      expect(res.lookThroughHoldings.first.effectiveWeight, closeTo(0.34, 1e-12));
      expect(res.lookThroughHoldings.first.isDuplicate, isTrue);
      expect(res.duplicateExposureWeight, closeTo(0.34, 1e-12));
      expect(res.duplicateExposureRatio, closeTo(0.34, 1e-12));
      // HHI = 0.34^2 + 0.30^2 + 0.18^2 + 0.18^2 = 0.2704
      expect(res.disclosedHhi, closeTo(0.2704, 1e-10));
      expect(res.disclosedEffectiveHoldings, closeTo(1.0 / 0.2704, 1e-10));
      expect(res.sectorWeights['Tech'], closeTo(0.82, 1e-12));
      expect(res.sectorWeights['Financials'], closeTo(0.18, 1e-12));
      // Effective pair overlap = min(0.60*0.40, 0.40*0.25) = min(0.24, 0.10) = 0.10
      expect(res.topOverlappingPairs.single.effectivePortfolioOverlap,
          closeTo(0.10, 1e-12));
      expect(
        res.flags.any((f) => f.code == OverlapFlagCode.hiddenConcentration),
        isTrue,
      );
    });

    test('matches holdings by shared CUSIP/ISIN and ticker aliases, and flags partial/missing coverage', () {
      final profiles = {
        'F1': const FundHoldingsProfile(
          fundTicker: 'F1',
          holdings: [
            FundConstituent(
              ticker: 'BRK.B',
              name: 'Berkshire Hathaway',
              weight: 0.30,
              cusip: '084670702',
            ),
            FundConstituent(ticker: 'ABC', weight: 0.20),
          ],
        ),
        'F2': const FundHoldingsProfile(
          fundTicker: 'F2',
          holdings: [
            FundConstituent(
              ticker: 'BRK-B',
              name: 'Berkshire B',
              weight: 0.40,
              cusip: '084670702',
            ),
            FundConstituent(ticker: 'XYZ', weight: 0.60),
          ],
        ),
      };

      final plan = prepareHoldingsOverlapPlan(
        fundTickers: ['F1', 'F2', 'F_UNKNOWN'],
        profiles: profiles,
      );
      final res = evaluateHoldingsOverlap(
        plan,
        {'F1': 0.50, 'F2': 0.30, 'F_UNKNOWN': 0.20},
      );

      final pair = res.topOverlappingPairs
          .firstWhere((p) => p.fundA == 'F1' && p.fundB == 'F2');
      expect(pair.weightedOverlap, closeTo(0.30, 1e-12));
      expect(pair.sharedCount, 1);

      expect(res.coverageByFund['F1']!.disclosedWeight, closeTo(0.50, 1e-12));
      expect(res.coverageByFund['F1']!.missingWeight, closeTo(0.50, 1e-12));
      expect(res.coverageByFund['F1']!.isPartialDisclosure, isTrue);
      expect(res.coverageByFund['F_UNKNOWN']!.isMissingProfile, isTrue);
      expect(res.totalDisclosedWeight, closeTo(0.55, 1e-12));
      expect(res.totalUndisclosedWeight, closeTo(0.45, 1e-12));
      expect(
        res.flags.any((f) => f.code == OverlapFlagCode.partialDisclosure),
        isTrue,
      );
      expect(
        res.flags.any((f) => f.code == OverlapFlagCode.missingHoldings),
        isTrue,
      );
    });

    test('computes benchmark active factor tilts and look-through active share', () {
      final u = _buildSyntheticUniverse(months: 60);
      final factorPlan = prepareFactorXrayPlan(
        funds: u.funds,
        factorSeries: u.factors,
      );
      final overlapPlan = prepareHoldingsOverlapPlan(
        fundTickers: ['VALU', 'GRWT'],
        profiles: {
          'VALU': const FundHoldingsProfile(
            fundTicker: 'VALU',
            holdings: [
              FundConstituent(ticker: 'JPM', weight: 0.60),
              FundConstituent(ticker: 'AAPL', weight: 0.40),
            ],
          ),
          'GRWT': const FundHoldingsProfile(
            fundTicker: 'GRWT',
            holdings: [
              FundConstituent(ticker: 'AAPL', weight: 0.50),
              FundConstituent(ticker: 'NVDA', weight: 0.50),
            ],
          ),
        },
      );

      // Identical portfolio vs benchmark => active betas 0, active share 0.
      final selfCmp = evaluatePortfolioXray(
        weights: {'VALU': 0.5, 'GRWT': 0.5},
        benchmarkWeights: {'VALU': 0.5, 'GRWT': 0.5},
        factorPlan: factorPlan,
        overlapPlan: overlapPlan,
      );
      expect(selfCmp.benchmarkComparison!.activeShare, closeTo(0.0, 1e-12));
      expect(selfCmp.benchmarkComparison!.activeFactorBetas[XrayFactorKind.value],
          closeTo(0.0, 1e-12));

      // VALU vs GRWT: look-through diff = |0.6-0| + |0.4-0.5| + |0-0.5| = 1.2 => active share 0.60
      final vsCmp = evaluatePortfolioXray(
        weights: {'VALU': 1.0},
        benchmarkWeights: {'GRWT': 1.0},
        factorPlan: factorPlan,
        overlapPlan: overlapPlan,
      );
      expect(vsCmp.benchmarkComparison!.activeShare, closeTo(0.60, 1e-12));
      expect(
        vsCmp.benchmarkComparison!.activeFactorBetas[XrayFactorKind.value]!,
        greaterThan(0.7),
      );
    });

    test('merges duplicate ticker rows via weightsFromSavedPortfolio', () {
      final p = SavedPortfolio(
        id: 'p1',
        name: 'Dup Test',
        holdings: const [
          PortfolioHolding(ticker: 'vti', weightPct: 40),
          PortfolioHolding(ticker: 'VTI', weightPct: 20),
          PortfolioHolding(ticker: 'BND', weightPct: 40),
        ],
        updatedAt: DateTime.utc(2026, 12, 26),
      );
      final w = weightsFromSavedPortfolio(p);
      expect(w['VTI'], closeTo(0.60, 1e-12));
      expect(w['BND'], closeTo(0.40, 1e-12));
    });
  });

  group('Validation & edge-case guards', () {
    test('rejects invalid weight sums, unknown tickers, and insufficient common dates', () {
      final u = _buildSyntheticUniverse(months: 48);
      final plan = prepareFactorXrayPlan(
        funds: u.funds,
        factorSeries: u.factors,
      );

      expect(
        () => evaluateFactorXrayWeights(plan, {'VALU': 0.5, 'GRWT': 0.2}),
        throwsA(isA<ToolValidationException>().having(
          (e) => e.code,
          'code',
          ToolErrorCodes.weightsSumInvalid,
        )),
      );
      expect(
        () => evaluateFactorXrayWeights(plan, {'UNKNOWN': 1.0}),
        throwsA(isA<ToolValidationException>().having(
          (e) => e.code,
          'code',
          ToolErrorCodes.insufficientAssets,
        )),
      );

      final shortFund = FactorFund(
        ticker: 'NEW',
        name: 'Short Fund',
        returns: u.funds[0].returns.sublist(0, 5),
      );
      expect(
        () => prepareFactorXrayPlan(
          funds: [shortFund],
          factorSeries: u.factors,
        ),
        throwsA(isA<ToolValidationException>().having(
          (e) => e.code,
          'code',
          ToolErrorCodes.insufficientObservations,
        )),
      );
    });

    test('handles constant optional factor cleanly without singular matrix crash', () {
      final u = _buildSyntheticUniverse(months: 48);
      final flatCredit = [
        for (final obs in u.rateCredit)
          DurationCreditObservation(
            date: obs.date,
            duration: obs.duration,
            credit: 0.002, // zero variance
          ),
      ];
      final plan = prepareFactorXrayPlan(
        funds: u.funds,
        factorSeries: u.factors,
        durationCreditSeries: flatCredit,
      );

      expect(plan.activeFactors, contains(XrayFactorKind.duration));
      expect(plan.activeFactors, isNot(contains(XrayFactorKind.credit)));
      expect(plan.unavailableFactors[XrayFactorKind.credit],
          FactorUnavailableReason.constantFactor);
    });

    test('guards zero-variance excess returns without NaN risk shares', () {
      final factors = <FactorObservation>[];
      final flatReturns = <MonthlyReturnPoint>[];
      for (int i = 0; i < 36; i++) {
        final d = '${2021 + i ~/ 12}-${((i % 12) + 1).toString().padLeft(2, '0')}';
        factors.add(FactorObservation(
          date: d,
          mktRf: 0.01 * math.sin(i * 0.7),
          smb: 0.008 * math.cos(i * 1.1),
          hml: 0.009 * math.sin(i * 1.7),
          rmw: 0.005 * math.cos(i * 2.1),
          cma: 0.006 * math.sin(i * 2.5),
          mom: 0.011 * math.cos(i * 2.9),
          rf: 0.003,
        ));
        flatReturns.add(MonthlyReturnPoint(date: d, ret: 0.003)); // exact rf => excess = 0
      }
      final plan = prepareFactorXrayPlan(
        funds: [FactorFund(ticker: 'CASH', name: 'T-Bill', returns: flatReturns)],
        factorSeries: factors,
      );
      final res = evaluateFactorXrayWeights(plan, {'CASH': 1.0});
      expect(res.totalExcessVarianceMonthly, 0.0);
      expect(res.factorVarianceShare, 0.0);
      expect(res.idiosyncraticVarianceShare, 0.0);
      expect(res.rSquared, 0.0);
      expect(res.alphaTStat, 0.0);
      expect(res.alphaPVal, 1.0);
      for (final e in res.exposures) {
        if (e.varianceShare != null) {
          expect(e.varianceShare!.isNaN, isFalse);
        }
      }
    });
  });
}

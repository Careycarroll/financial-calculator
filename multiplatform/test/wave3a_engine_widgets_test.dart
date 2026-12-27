import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:financial_calculator/theme/app_theme.dart';
import 'package:financial_calculator/widgets/dynamic_withdrawal_card.dart';
import 'package:financial_calculator/widgets/regime_switching_card.dart';
import 'package:financial_calculator/widgets/tail_risk_advanced_card.dart';

Widget _wrap(Widget child, {double textScale = 1.0}) {
  return MaterialApp(
    theme: buildAppTheme(),
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(1100, 900),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: child,
        ),
      ),
    ),
  );
}

List<double> _sampleReturns(int count, {int seed = 7, double vol = 0.04}) {
  final rng = math.Random(seed);
  return [
    for (int i = 0; i < count; i++)
      0.006 +
          vol *
              ((rng.nextDouble() + rng.nextDouble() + rng.nextDouble() - 1.5) *
                  1.5),
  ];
}

void main() {
  testWidgets(
    'TailRiskAdvancedCard renders moments, bootstrap, copula, and 1.35x text scale cleanly',
    (tester) async {
      final a = _sampleReturns(60, seed: 11);
      final b = _sampleReturns(60, seed: 23, vol: 0.02);

      await tester.pumpWidget(
        _wrap(
          TailRiskAdvancedCard(
            focusTicker: 'SPY',
            focusReturns: a,
            assetTickers: const ['SPY', 'AGG'],
            alignedAssetReturns: [a, b],
            assetWeights: const [60, 40],
            bootstrapIterations: 200,
            offloadCompute: false,
          ),
          textScale: 1.35,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Advanced Tail-Risk Diagnostics'), findsOneWidget);
      expect(find.text('Cornish-Fisher'), findsOneWidget);
      expect(find.text('Circular Block'), findsOneWidget);
      expect(find.text('Student-t'), findsOneWidget);
      expect(find.textContaining('NaN'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'TailRiskAdvancedCard shows warning banner when cfMonotonic is false',
    (tester) async {
      // Extreme single-period crash creates huge negative skewness and excess kurtosis,
      // forcing Cornish-Fisher non-monotonicity.
      final extreme = [
        for (int i = 0; i < 40; i++) (i.isEven ? 0.01 : 0.008),
        -0.65,
      ];

      await tester.pumpWidget(
        _wrap(
          TailRiskAdvancedCard(
            focusTicker: 'TAIL',
            focusReturns: extreme,
            assetTickers: const ['TAIL'],
            alignedAssetReturns: [extreme],
            bootstrapIterations: 120,
            offloadCompute: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('cf_non_monotonic_warning')), findsOneWidget);
      expect(find.textContaining('non-monotonic'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DynamicWithdrawalCard compares 4 strategies, switches mortality basis, and rescales O(1)',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          const DynamicWithdrawalCard(
            initialBalance: 1000000,
            initialWithdrawalRate: 0.04,
            horizonYears: 30,
            meanRealReturn: 0.055,
            annualVol: 0.13,
            useFatTails: true,
            startAge: 65,
            simulations: 200,
            offloadCompute: false,
          ),
          textScale: 1.35,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Fixed Real'), findsWidgets);
      expect(find.text('Guyton-Klinger'), findsWidgets);
      expect(find.text('VPW'), findsWidgets);
      expect(find.text('CAPE-Based'), findsWidgets);
      expect(find.textContaining('NaN'), findsNothing);

      // Switch mortality basis.
      await tester.tap(find.text('Joint'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Joint Last-Survivor'), findsOneWidget);

      // Rescale initialBalance (triggers O(1) scaleWithdrawalResult path).
      await tester.pumpWidget(
        _wrap(
          const DynamicWithdrawalCard(
            initialBalance: 2000000,
            initialWithdrawalRate: 0.04,
            horizonYears: 30,
            meanRealReturn: 0.055,
            annualVol: 0.13,
            useFatTails: true,
            startAge: 65,
            simulations: 200,
            offloadCompute: false,
          ),
          textScale: 1.35,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('NaN'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test('classifyMacroSleeves normalizes ETF weights cleanly', () {
    final s = classifyMacroSleeves({'SPY': 0.6, 'TLT': 0.2, 'SGOV': 0.2});
    expect(s.equity + s.bond + s.cash, closeTo(1.0, 1e-9));
    expect(s.equity, closeTo(0.6, 1e-9));
    expect(s.bond, closeTo(0.2, 1e-9));
    expect(s.cash, closeTo(0.2, 1e-9));

    final empty = classifyMacroSleeves({});
    expect(empty.equity + empty.bond + empty.cash, closeTo(1.0, 1e-9));
  });

  testWidgets(
    'RegimeSwitchingCard renders 4 regimes, Gaussian baseline, balance scaling, and JSON dialog',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          const RegimeSwitchingCard(
            presetWeights: {'SPY': 0.6, 'TLT': 0.25, 'SGOV': 0.15},
            presetName: '60/25/15 Test',
            initialBalance: 10000,
            simulations: 200,
            offloadCompute: false,
          ),
          textScale: 1.35,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Disinflation'), findsWidgets);
      expect(find.text('Stagflation'), findsWidgets);
      expect(find.text('Liquidity Crunch'), findsWidgets);
      expect(find.text('Gaussian'), findsOneWidget);
      expect(find.textContaining('NaN'), findsNothing);

      // Balance chip triggers O(1) scaleRegimeStressResult.
      await tester.tap(find.text('\$100.0k'));
      await tester.pumpAndSettle();

      // Open Inspect JSON dialog.
      await tester.tap(find.text('Inspect JSON'));
      await tester.pumpAndSettle();
      expect(find.text('Regime-Switching Model JSON'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    },
  );
}

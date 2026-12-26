import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:financial_calculator/models/portfolio_drift_monitor.dart';
import 'package:financial_calculator/models/saved_portfolio.dart';
import 'package:financial_calculator/screens/portfolio_drift_screen.dart';

void main() {
  final target6040 = SavedPortfolio(
    id: 'p1',
    name: 'Core 60/40',
    holdings: const [
      PortfolioHolding(ticker: 'VTI', weightPct: 60.0),
      PortfolioHolding(ticker: 'BND', weightPct: 40.0),
    ],
    updatedAt: DateTime(2026, 1, 1),
  );

  group('PortfolioDriftMonitor', () {
    test('reports clean when weights and regime metrics are inside bounds', () {
      final report = PortfolioDriftMonitor.evaluate(
        target: target6040,
        currentWeightsPct: const {'VTI': 62.0, 'BND': 38.0},
        portfolioValue: 100000,
        currentDrawdownPct: -8.0,
        equityBondCorrelation: 0.1,
        targetBeta: 0.6,
        currentBeta: 0.65,
        logToDiagnostics: false,
      );

      expect(report.isClean, isTrue);
      expect(report.alerts, isEmpty);
      expect(report.trades.first.ticker, 'BND');
      expect(report.trades.first.dollarTrade, closeTo(2000.0, 1e-6));
    });

    test('flags allocation, drawdown, correlation, and factor tilt breaches', () {
      final report = PortfolioDriftMonitor.evaluate(
        target: target6040,
        currentWeightsPct: const {'VTI': 72.0, 'BND': 28.0},
        portfolioValue: 100000,
        currentDrawdownPct: -24.0,
        equityBondCorrelation: 0.72,
        targetBeta: 0.6,
        currentBeta: 0.95,
        logToDiagnostics: false,
      );

      expect(report.hasCritical, isTrue);
      final cats = report.alerts.map((a) => a.category).toSet();
      expect(
        cats,
        containsAll(['allocation', 'drawdown', 'correlation', 'factor_tilt']),
      );
      expect(report.toMarkdown(), contains('# Drift & Rebalance Report: Core 60/40'));
    });

    test('buy-only mode deploys cash only into underweight holdings', () {
      final report = PortfolioDriftMonitor.evaluate(
        target: target6040,
        currentWeightsPct: const {'VTI': 70.0, 'BND': 30.0},
        portfolioValue: 100000,
        buyOnlyMode: true,
        newCashContribution: 5000.0,
        logToDiagnostics: false,
      );

      final bnd = report.trades.firstWhere((t) => t.ticker == 'BND');
      final vti = report.trades.firstWhere((t) => t.ticker == 'VTI');
      expect(bnd.dollarTrade, closeTo(5000.0, 1e-6));
      expect(vti.dollarTrade, 0.0);
    });

    test('estimates federal + state capital gains tax drag only in taxable accounts', () {
      final roth = PortfolioDriftMonitor.evaluate(
        target: target6040,
        currentWeightsPct: const {'VTI': 70.0, 'BND': 30.0},
        portfolioValue: 100000,
        taxConfig: const RebalanceTaxConfig(
          accountType: RebalanceAccountType.roth,
        ),
        logToDiagnostics: false,
      );
      expect(roth.totalEstimatedTaxDrag, 0.0);

      final taxable = PortfolioDriftMonitor.evaluate(
        target: target6040,
        currentWeightsPct: const {'VTI': 70.0, 'BND': 30.0},
        portfolioValue: 100000,
        taxConfig: const RebalanceTaxConfig(
          accountType: RebalanceAccountType.taxable,
          federalCapGainsPct: 15.0,
          stateTaxPct: 5.0,
          avgUnrealizedGainPct: 50.0,
        ),
        logToDiagnostics: false,
      );
      // Selling $10,000 VTI * 50% gain * 20% combined (15% fed + 5% state) = $1,000
      expect(taxable.totalEstimatedTaxDrag, closeTo(1000.0, 1e-6));
      expect(taxable.toMarkdown(), contains('Est. Tax Drag:'));
    });

    testWidgets('Log Rebalance Check opens pre-filled Hypothesis Journal dialog',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: PortfolioDriftScreen())),
      );
      await tester.pumpAndSettle();

      // Starter portfolio ("60/40 Classic") loads at exact target weights (in band).
      expect(find.text('Log Rebalance Check'), findsNothing);

      // Push VOO live weight past ±5% drift limit to trigger an allocation breach.
      final sliders = find.byType(Slider);
      expect(sliders, findsWidgets);
      await tester.drag(sliders.last, const Offset(-300, 0));
      await tester.pumpAndSettle();

      final btn = find.text('Log Rebalance Check');
      expect(btn, findsOneWidget);
      await tester.tap(btn);
      await tester.pumpAndSettle();

      expect(find.text('Log Thesis to Journal'), findsOneWidget);
      expect(find.textContaining('Drift alert on 60/40 Classic'), findsOneWidget);
      expect(find.textContaining('VOO'), findsWidgets);
    });
  });
}

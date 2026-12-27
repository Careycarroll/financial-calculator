import 'package:financial_calculator/models/market_hypothesis.dart';
import 'package:financial_calculator/models/saved_portfolio.dart';
import 'package:financial_calculator/services/alerts_digest_service.dart';
import 'package:financial_calculator/services/hypothesis_store.dart';
import 'package:financial_calculator/services/portfolio_store.dart';
import 'package:financial_calculator/services/workspace_context.dart';
import 'package:financial_calculator/widgets/alerts_digest_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WorkspaceContext.instance.resetDefaults();
  });

  test('AlertsDigestService aggregates drift breaches and overdue hypotheses (#302)', () async {
    final ws = WorkspaceContext.instance;
    final pfStore = PortfolioStore.forTest();
    final hypStore = HypothesisStore.forTest();
    await pfStore.reload();
    await hypStore.reload();

    final saved = await pfStore.savePortfolio(
      id: 'pf_target',
      name: 'Target 60/40',
      holdings: const [
        PortfolioHolding(ticker: 'VOO', weightPct: 60),
        PortfolioHolding(ticker: 'BND', weightPct: 40),
      ],
    );

    ws.setBasePortfolioId(saved.id);
    ws.setActiveTickers(
      const ['VOO', 'BND'],
      weightsPct: const {'VOO': 75, 'BND': 25}, // +15% drift -> critical (> 2*5%)
      preserveBasePortfolio: true,
    );

    await hypStore.addHypothesis(
      MarketHypothesis(
        id: 'hyp_due_soon',
        asOfDate: '2026-01-01',
        category: HypothesisCategory.macro,
        eventSummary: 'Short overdue thesis',
        reasoning: 'Test',
        invalidationNote: 'None',
        affectedTickers: const ['VOO'],
        direction: HypothesisDirection.bullish,
        horizonDays: 14, // ~21 cal days -> due 2026-01-22
        confidence: 3,
        decision: HypothesisDecision.watch,
        createdAt: '2026-01-01T00:00:00.000Z',
      ),
    );
    await hypStore.addHypothesis(
      MarketHypothesis(
        id: 'hyp_very_old',
        asOfDate: '2025-11-01',
        category: HypothesisCategory.earnings,
        eventSummary: 'Old overdue thesis',
        reasoning: 'Test',
        invalidationNote: 'None',
        affectedTickers: const ['BND'],
        direction: HypothesisDirection.bearish,
        horizonDays: 14, // due ~2025-11-22 -> >60d overdue
        confidence: 4,
        decision: HypothesisDecision.hold,
        createdAt: '2025-11-01T00:00:00.000Z',
      ),
    );

    final summary = AlertsDigestService.build(
      workspace: ws,
      portfolios: pfStore,
      hypotheses: hypStore,
      now: DateTime.utc(2026, 1, 25),
    );

    expect(summary.driftAlertCount, 2); // VOO +15%, BND -15%
    expect(summary.dueReviewCount, 2);
    expect(summary.criticalCount, 3); // 2 critical drifts + 1 critical overdue
    expect(summary.linkedPortfolioName, 'Target 60/40');
    expect(
      summary.items.any((i) => i.targetToolId == 'portfolio-drift-alerts'),
      isTrue,
    );
    expect(
      summary.items.any((i) => i.targetToolId == 'hypothesis-journal'),
      isTrue,
    );
  });

  testWidgets('AlertsDigestCard supports opt-in, deep link, snooze, resume, and mute (#302)', (tester) async {
    final ws = WorkspaceContext.instance;
    final pfStore = PortfolioStore.forTest();
    final hypStore = HypothesisStore.forTest();
    await pfStore.reload();
    await hypStore.reload();

    await hypStore.addHypothesis(
      MarketHypothesis(
        id: 'hyp_widget',
        asOfDate: '2025-12-01',
        category: HypothesisCategory.macro,
        eventSummary: 'Rate path check',
        reasoning: 'Review due',
        invalidationNote: 'None',
        affectedTickers: const ['SPY'],
        direction: HypothesisDirection.bullish,
        horizonDays: 14,
        confidence: 3,
        decision: HypothesisDecision.watch,
        createdAt: '2025-12-01T00:00:00.000Z',
      ),
    );

    String? openedToolId;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AlertsDigestCard(
            workspace: ws,
            portfolios: pfStore,
            hypotheses: hypStore,
            nowOverride: DateTime.utc(2026, 2, 1),
            onOpenToolId: (id) => openedToolId = id,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Opt-in prompt initially shown (disabled by default)
    expect(find.text('Enable Digest'), findsOneWidget);

    await tester.tap(find.text('Enable Digest'));
    await tester.pumpAndSettle();

    expect(find.text('Rate path check'), findsOneWidget);
    await tester.tap(find.text('Rate path check'));
    await tester.pumpAndSettle();
    expect(openedToolId, 'hypothesis-journal');

    // Snooze 24h
    await tester.tap(find.text('Snooze 24h'));
    await tester.pumpAndSettle();
    expect(find.textContaining('snoozed until'), findsOneWidget);

    // Resume
    await tester.tap(find.text('Resume'));
    await tester.pumpAndSettle();
    expect(find.text('Rate path check'), findsOneWidget);

    // Mute returns to opt-in prompt
    await tester.tap(find.text('Mute'));
    await tester.pumpAndSettle();
    expect(find.text('Enable Digest'), findsOneWidget);
  });
}

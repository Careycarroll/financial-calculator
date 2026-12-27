import 'package:financial_calculator/models/saved_portfolio.dart';
import 'package:financial_calculator/navigation/studio_registry.dart';
import 'package:financial_calculator/services/portfolio_store.dart';
import 'package:financial_calculator/services/workspace_context.dart';
import 'package:financial_calculator/widgets/command_palette_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WorkspaceContext.instance.resetDefaults();
  });

  testWidgets('CommandPaletteDialog filters studios, portfolios, tickers, and actions (#291)', (tester) async {
    final ws = WorkspaceContext.instance;
    ws.setActiveTickers(const ['IJS', 'QQQ']);
    final pfStore = PortfolioStore.forTest();
    await pfStore.reload();
    await pfStore.savePortfolio(
      id: 'pf_pal',
      name: 'All-Weather Alpha',
      benchmarkTicker: 'SPY',
      holdings: const [
        PortfolioHolding(ticker: 'VTI', weightPct: 50),
        PortfolioHolding(ticker: 'TLT', weightPct: 50),
      ],
    );

    StudioTool? openedTool;
    var actionRan = false;
    final tools = [
      StudioTool(
        id: 'portfolio-backtest',
        title: 'Portfolio Backtest',
        shortTitle: 'Backtest',
        description: 'Historical compounding and drawdowns',
        domain: StudioDomain.portfolios,
        milestone: 'M1',
        isReady: true,
        builder: (_) => const SizedBox.shrink(),
      ),
      StudioTool(
        id: 'factor-lab',
        title: 'Factor Regression & Style Analysis',
        shortTitle: 'Factor Lab',
        description: 'OLS factor regressions',
        domain: StudioDomain.factors,
        milestone: 'M1',
        isReady: true,
        builder: (_) => const SizedBox.shrink(),
      ),
    ];
    final actions = [
      CommandPaletteAction(
        id: 'open-settings',
        label: 'Settings & Color Pattern Builder',
        subtitle: 'Open preferences',
        icon: Icons.settings_outlined,
        shortcut: 'Cmd/Ctrl+,',
        onExecute: () => actionRan = true,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showCommandPaletteDialog(
                  ctx,
                  tools: tools,
                  onOpenTool: (t) => openedTool = t,
                  actions: actions,
                  workspace: ws,
                  portfolios: pfStore,
                ),
                child: const Text('Open Palette'),
              ),
            ),
          ),
        ),
      ),
    );

    // 1. Filter and trigger saved portfolio
    await tester.tap(find.text('Open Palette'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'All-Weather');
    await tester.pumpAndSettle();
    expect(find.text('All-Weather Alpha'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(openedTool?.id, 'portfolio-backtest');
    expect(ws.basePortfolioId, 'pf_pal');
    expect(ws.activeTickers, ['VTI', 'TLT']);

    // 2. Filter quick action and trigger via Enter
    await tester.tap(find.text('Open Palette'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Settings');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings & Color Pattern Builder'));
    await tester.pumpAndSettle();
    expect(actionRan, isTrue);

    // 3. Escape dismisses palette
    await tester.tap(find.text('Open Palette'));
    await tester.pumpAndSettle();
    expect(find.byType(CommandPaletteDialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(CommandPaletteDialog), findsNothing);
  });
}

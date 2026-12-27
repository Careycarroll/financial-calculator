import 'package:financial_calculator/services/workspace_context.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WorkspaceContext.instance.resetDefaults();
  });

  test('setBasePortfolioId(null) removes persisted key from SharedPreferences (#312)', () async {
    final ws = WorkspaceContext.instance;
    ws.setBasePortfolioId('pf_alpha');
    await Future<void>.delayed(Duration.zero);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('fc_workspace_v1_base_pf_id'), 'pf_alpha');

    ws.setBasePortfolioId(null);
    await Future<void>.delayed(Duration.zero);

    expect(ws.basePortfolioId, isNull);
    expect(prefs.getString('fc_workspace_v1_base_pf_id'), isNull);
    expect(prefs.containsKey('fc_workspace_v1_base_pf_id'), isFalse);
  });

  test('removeActiveTicker prunes _weightsPct and clears _basePortfolioId (#312)', () async {
    final ws = WorkspaceContext.instance;
    ws.setActiveTickers(
      const ['AAA', 'BBB', 'CCC'],
      weightsPct: const {'AAA': 50, 'BBB': 30, 'CCC': 20},
    );
    ws.setBasePortfolioId('pf_123');

    ws.removeActiveTicker('BBB');

    expect(ws.activeTickers, const ['AAA', 'CCC']);
    expect(ws.weightsPct.containsKey('BBB'), isFalse);
    expect(ws.weightsPct['AAA'], 50);
    expect(ws.weightsPct['CCC'], 20);
    expect(ws.basePortfolioId, isNull);
  });

  test('setActiveTickers clears _basePortfolioId unless preserveBasePortfolio is true (#312)', () {
    final ws = WorkspaceContext.instance;
    ws.setBasePortfolioId('pf_base');

    ws.setActiveTickers(
      const ['SPY', 'AGG'],
      weightsPct: const {'SPY': 60, 'AGG': 40, 'GHOST': 10},
      preserveBasePortfolio: true,
    );
    expect(ws.basePortfolioId, 'pf_base');
    expect(ws.weightsPct.containsKey('GHOST'), isFalse);

    ws.setActiveTickers(const ['QQQ', 'TLT']);
    expect(ws.basePortfolioId, isNull);
  });

  test('resetDefaults clears _basePortfolioId in memory and storage (#312)', () async {
    final ws = WorkspaceContext.instance;
    ws.setBasePortfolioId('pf_startup');
    await Future<void>.delayed(Duration.zero);

    ws.resetDefaults();
    await Future<void>.delayed(Duration.zero);

    final prefs = await SharedPreferences.getInstance();
    expect(ws.basePortfolioId, isNull);
    expect(prefs.containsKey('fc_workspace_v1_base_pf_id'), isFalse);
  });
}

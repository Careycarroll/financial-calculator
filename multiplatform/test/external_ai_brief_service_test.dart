import 'dart:convert';

import 'package:financial_calculator/models/investing_objective.dart';
import 'package:financial_calculator/services/external_ai_brief_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('InvestingObjective round-trips cleanly via JSON', () {
    const obj = InvestingObjective(
      preset: ObjectivePreset.retirementFire,
      horizonYears: 22,
      targetGoal: '\$90k/yr real spending',
      riskTolerance: 'Conservative-moderate (20% max DD)',
      accountMix: '50% 401k, 30% taxable, 20% Roth',
      constraintsAndQuestions: 'Minimize early withdrawal penalties',
      updatedAt: '2026-12-27T19:00:00.000Z',
    );
    final decoded = InvestingObjective.fromJson(
      jsonDecode(jsonEncode(obj.toJson())) as Map<String, dynamic>,
    );
    expect(decoded.preset, ObjectivePreset.retirementFire);
    expect(decoded.horizonYears, 22);
    expect(decoded.targetGoal, '\$90k/yr real spending');
    expect(decoded.accountMix, '50% 401k, 30% taxable, 20% Roth');
    expect(decoded.constraintsAndQuestions, 'Minimize early withdrawal penalties');
  });

  test('buildExternalAiBrief enforces goal-scoped schemas, unit rules, and privacy gates',
      () {
    const obj = InvestingObjective(
      preset: ObjectivePreset.taxOptimization,
      horizonYears: 10,
      targetGoal: 'Cut annual tax drag',
    );
    const bundle = ExternalAiWorkspaceBundle(
      selectedPortfolio: {
        'name': 'Taxable Core',
        'holdings': [
          {'ticker': 'VOO', 'weightPct': 100},
        ],
      },
      availableTickers: ['VOO', 'VTI', 'SPY'],
      pinnedRuns: [
        {'runId': 'run_secret_pinned', 'tool': 'portfolio_backtest'},
      ],
      balanceSheetSummary: {'netWorthMarker': 999111},
      retirementPlanSummary: {'annualExpenses': 777222},
      taxLotsSummary: [
        {'lotId': 'LOT_HIDDEN_99'},
      ],
      hypotheses: [
        {'id': 'HYP_HIDDEN_88'},
      ],
    );

    // Default options exclude pinned runs, personal finances, and hypotheses.
    final brief = buildExternalAiBrief(
      objective: obj,
      options: const ExternalAiContextOptions(),
      bundle: bundle,
    );
    expect(brief, contains('tax_loss_harvesting'));
    expect(brief, contains('decimal form'));
    expect(brief, contains('Taxable Core'));
    expect(brief, contains('SPY, VOO, VTI'));
    expect(brief, isNot(contains('run_secret_pinned')));
    expect(brief, isNot(contains('999111')));
    expect(brief, isNot(contains('777222')));
    expect(brief, isNot(contains('LOT_HIDDEN_99')));
    expect(brief, isNot(contains('HYP_HIDDEN_88')));
    expect(brief, isNot(contains('api_key')));

    // Explicit opt-in includes them.
    final full = buildExternalAiBrief(
      objective: obj,
      options: const ExternalAiContextOptions(
        includePinnedRuns: true,
        includePersonalFinances: true,
        includeHypotheses: true,
      ),
      bundle: bundle,
    );
    expect(full, contains('run_secret_pinned'));
    expect(full, contains('999111'));
    expect(full, contains('LOT_HIDDEN_99'));
    expect(full, contains('HYP_HIDDEN_88'));
  });

  test('parsePastedAiPayload detects fenced envelopes and pipeline recipes', () {
    final envParsed = parsePastedAiPayload(
      'Here is your config:\n```json\n'
      '{"schemaVersion": 1, "tool": "retirement_fire", "inputs": {"currentAge": 35}}\n'
      '```\nPaste results back!',
    );
    expect(envParsed.kind, PastedAiPayloadKind.envelope);
    expect(envParsed.toolId, 'retirement_fire');
    expect(envParsed.envelope, isNotNull);

    final pipeParsed = parsePastedAiPayload(
      '```json\n'
      '{"schemaVersion": 1, "name": "Combo", "steps": [{"id": "a", "tool": "tvm_loan", "inputs": {}}]}\n'
      '```',
    );
    expect(pipeParsed.kind, PastedAiPayloadKind.pipelineRecipe);
    expect(pipeParsed.recipeName, 'Combo');
    expect(pipeParsed.stepCount, 1);

    expect(
      () => parsePastedAiPayload('{"hello": "world"}'),
      throwsA(isA<FormatException>()),
    );
  });
}

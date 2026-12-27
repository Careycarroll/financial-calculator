import '../models/assumption_auditor.dart';
import '../models/tool_io_envelope.dart';
import '../models/tool_schema_registry.dart';

/// Structured output returned by [compileNaturalLanguageScenario].
class CompiledScenario {
  final bool matched;
  final String prompt;
  final String? toolId;
  final String label;
  final String summary;
  final ToolIoEnvelope? envelope;
  final Map<String, dynamic>? pipelineRecipe;
  final AuditReport? audit;
  final List<String> inferredAssumptions;
  final String? clarificationQuestion;
  final String aiPromptFallback;

  const CompiledScenario({
    required this.matched,
    required this.prompt,
    this.toolId,
    required this.label,
    required this.summary,
    this.envelope,
    this.pipelineRecipe,
    this.audit,
    this.inferredAssumptions = const [],
    this.clarificationQuestion,
    required this.aiPromptFallback,
  });

  bool get safeForAutomation => audit?.safeForAutomation ?? true;

  Map<String, dynamic> toJson() => {
        'matched': matched,
        'prompt': prompt,
        if (toolId != null) 'toolId': toolId,
        'label': label,
        'summary': summary,
        if (envelope != null) 'envelope': envelope!.toJson(),
        if (pipelineRecipe != null) 'pipelineRecipe': pipelineRecipe,
        if (audit != null) 'audit': audit!.toJson(),
        'inferredAssumptions': inferredAssumptions,
        if (clarificationQuestion != null)
          'clarificationQuestion': clarificationQuestion,
        'aiPromptFallback': aiPromptFallback,
      };
}

/// Pure-Dart deterministic natural-language scenario compiler (#230).
///
/// Compiles structured financial shocks into validated `ToolIoEnvelope` or
/// `schemaVersion: 1` `pipeline_runner` JSON recipes with zero hallucinated
/// schema keys and explicit inferred defaults. Contains zero Flutter or
/// `dart:io` imports.
CompiledScenario compileNaturalLanguageScenario(
  String rawPrompt, {
  String todayIso = '2026-12-27',
}) {
  final prompt = rawPrompt.trim();
  final lower = prompt.toLowerCase();

  if (prompt.isEmpty) {
    return _fallback(
      prompt,
      'Enter a scenario such as "retire at 58 with \$80k spend and 3.5% inflation".',
    );
  }

  // 1. Tax-Loss Harvesting intent
  if (lower.contains('tax-loss') ||
      lower.contains('tax loss') ||
      lower.contains('harvest')) {
    return _compileTlh(prompt, todayIso);
  }

  // 2. Retirement / FIRE intent
  if (lower.contains('retire') || lower.contains('fire')) {
    return _compileRetirement(prompt);
  }

  // 3. Macro / Portfolio Shock pipeline intent (e.g. "60/40 if rates jump 200bps and tech drops 35%")
  final hasAllocation = RegExp(r'\b(\d{1,3})\s*/\s*(\d{1,3})\b').hasMatch(lower);
  final hasRateShock =
      RegExp(r'(rate|yield|fed).{0,24}(jump|up|rise|hike|plus|\+|drop|cut|fall|down|-)?\s*(\d+)\s*bp').hasMatch(lower);
  final hasDrop =
      RegExp(r'(drop|fall|crash|down|shock|selloff).{0,16}(\d+(?:\.\d+)?)\s*%').hasMatch(lower);
  if (hasAllocation || (hasRateShock && hasDrop)) {
    return _compileMacroShockPipeline(prompt);
  }

  // 4. Fixed Income / Bond intent
  if (lower.contains('bond') || lower.contains('treasury') || hasRateShock) {
    return _compileFixedIncome(prompt);
  }

  // 5. Monte Carlo intent
  if (lower.contains('monte carlo') ||
      RegExp(r'\$\s*\d').hasMatch(lower) ||
      lower.contains('vol') ||
      lower.contains('years')) {
    return _compileMonteCarlo(prompt);
  }

  return _fallback(
    prompt,
    'Could not match a deterministic grammar. Try specifying target tool details '
    '(e.g., retirement age + spending, allocation + bps/drawdown shock, bond coupon/yield, or harvest tickers), '
    'or click Copy AI Prompt to delegate to an external LLM/MCP client.',
  );
}

CompiledScenario _compileRetirement(String prompt) {
  final lower = prompt.toLowerCase();
  final base = Map<String, dynamic>.from(kToolExampleInputs['retirement_fire']!);
  final inferred = <String>[];

  final retAge = _matchInt(lower, RegExp(r'retire\s+(?:at|by)\s+(\d{2})'));
  if (retAge != null) {
    base['retirementAge'] = retAge.clamp(25, 85);
  } else {
    inferred.add('retirementAge defaulted to ${base['retirementAge']}');
  }

  final curAge = _matchInt(lower, RegExp(r'(?:current(?:ly)?\s+(?:age\s+)?|age\s+)(\d{2})'));
  if (curAge != null) {
    base['currentAge'] = curAge.clamp(18, 80);
  } else {
    inferred.add('currentAge defaulted to ${base['currentAge']}');
  }

  final spend = _matchDollars(lower, RegExp(r'\$\s*([\d,.]+)\s*(k|m)?\s*(?:spend|expense|yr|year|per year)?'));
  if (spend != null && lower.contains('spend')) {
    base['annualExpenses'] = spend;
  } else if (spend != null && lower.contains('sav')) {
    base['currentSavings'] = spend;
    inferred.add('annualExpenses defaulted to \$${base['annualExpenses']}');
  } else {
    inferred.add('annualExpenses defaulted to \$${base['annualExpenses']}');
  }

  final saved = _matchDollars(lower, RegExp(r'\$\s*([\d,.]+)\s*(k|m)?\s*(?:saved|savings|portfolio|nest egg)'));
  if (saved != null) {
    base['currentSavings'] = saved;
  } else {
    inferred.add('currentSavings defaulted to \$${base['currentSavings']}');
  }

  final infl = _matchDouble(lower, RegExp(r'(\d+(?:\.\d+)?)\s*%\s*inflation'));
  if (infl != null) {
    base['inflationPct'] = infl;
  } else {
    inferred.add('inflationPct defaulted to ${base['inflationPct']}%');
  }

  final swr = _matchDouble(lower, RegExp(r'(\d+(?:\.\d+)?)\s*%\s*(?:swr|withdrawal)'));
  if (swr != null) {
    base['swrPct'] = swr;
  } else {
    inferred.add('swrPct defaulted to ${base['swrPct']}%');
  }

  final ret = _matchDouble(lower, RegExp(r'(\d+(?:\.\d+)?)\s*%\s*(?:nominal\s+)?return'));
  if (ret != null) {
    base['expectedNominalReturnPct'] = ret;
  } else {
    inferred.add('expectedNominalReturnPct defaulted to ${base['expectedNominalReturnPct']}%');
  }

  final env = ToolIoEnvelope.now(tool: 'retirement_fire', inputs: base);
  return CompiledScenario(
    matched: true,
    prompt: prompt,
    toolId: 'retirement_fire',
    label: 'Retirement & FIRE Scenario',
    summary:
        'Retire at ${base['retirementAge']} with \$${(base['annualExpenses'] as num).toStringAsFixed(0)}/yr spend, '
        '${base['inflationPct']}% inflation, ${base['swrPct']}% SWR.',
    envelope: env,
    audit: AssumptionAuditor.audit(env),
    inferredAssumptions: inferred,
    aiPromptFallback: _buildExternalPrompt(prompt, 'retirement_fire', base),
  );
}

CompiledScenario _compileTlh(String prompt, String todayIso) {
  final base = Map<String, dynamic>.from(kToolExampleInputs['tax_loss_harvesting']!);
  base['harvestDate'] = todayIso;
  final tickers = RegExp(r'\b[A-Z]{2,5}\b')
      .allMatches(prompt)
      .map((m) => m.group(0)!)
      .where((t) => !const {'TLH', 'ETF', 'IRS', 'AND', 'THE', 'FOR', 'VS'}.contains(t))
      .toList();
  final inferred = <String>[
    'tax rates defaulted to ST ${base['shortTermTaxPct']}% / LT ${base['longTermTaxPct']}% / state ${base['stateTaxPct']}%',
  ];
  final minLoss = _matchDollars(prompt.toLowerCase(), RegExp(r'min(?:imum)?\s+loss\s+\$\s*([\d,.]+)\s*(k|m)?'));
  if (minLoss != null) {
    base['minLossDollars'] = minLoss;
  } else {
    inferred.add('minLossDollars defaulted to \$${base['minLossDollars']}');
  }

  if (tickers.isNotEmpty) {
    final primary = tickers.first;
    base['lots'] = [
      {
        'id': 'nl_lot_1',
        'ticker': primary,
        'acquiredDate': '2025-10-01',
        'shares': 50.0,
        'costBasisPerShare': 200.0,
        'currentPrice': 170.0,
        'accountType': 'taxable',
        'liquidityTier': 'ultraLiquidEtf',
      },
    ];
    inferred.add(
      'Created placeholder loss lot for $primary (50 sh, \$200 → \$170) — replace with actual cost basis & share count before trading.',
    );
  } else {
    inferred.add('No ticker found; uses default sample lots on open.');
  }

  final env = ToolIoEnvelope.now(tool: 'tax_loss_harvesting', inputs: base);
  return CompiledScenario(
    matched: true,
    prompt: prompt,
    toolId: 'tax_loss_harvesting',
    label: 'Tax-Loss Harvesting Scan',
    summary: tickers.isEmpty
        ? 'Scan taxable lots for losses ≥ \$${(base['minLossDollars'] as num).toStringAsFixed(0)}.'
        : 'Scan ${tickers.join(' vs ')} for harvestable losses and ±30-day wash-sale conflicts.',
    envelope: env,
    audit: AssumptionAuditor.audit(env),
    inferredAssumptions: inferred,
    aiPromptFallback: _buildExternalPrompt(prompt, 'tax_loss_harvesting', base),
  );
}

CompiledScenario _compileMacroShockPipeline(String prompt) {
  final lower = prompt.toLowerCase();
  final allocMatch = RegExp(r'\b(\d{1,3})\s*/\s*(\d{1,3})\b').firstMatch(lower);
  final eqPct = allocMatch != null
      ? (double.tryParse(allocMatch.group(1)!) ?? 60.0).clamp(0.0, 100.0)
      : 60.0;
  final rateBpsMatch = RegExp(
    r'(rate|yield|fed).{0,24}(jump|up|rise|hike|plus|\+|drop|cut|fall|down|-)?\s*(\d+)\s*bp',
  ).firstMatch(lower);
  final rawBps = rateBpsMatch != null ? (double.tryParse(rateBpsMatch.group(3)!) ?? 0.0) : 200.0;
  final isRateCut = rateBpsMatch != null &&
      RegExp(r'drop|cut|fall|down|-').hasMatch(rateBpsMatch.group(2) ?? '');
  final rateShockPct = (isRateCut ? -rawBps : rawBps) / 100.0;

  final dropMatch = RegExp(
    r'(drop|fall|crash|down|shock|selloff).{0,16}(\d+(?:\.\d+)?)\s*%',
  ).firstMatch(lower);
  final dropPct = dropMatch != null ? (double.tryParse(dropMatch.group(2)!) ?? 25.0) : 25.0;

  final fiInputs = Map<String, dynamic>.from(kToolExampleInputs['fixed_income']!);
  fiInputs['ytm'] = ((fiInputs['ytm'] as num).toDouble() + rateShockPct / 100.0).clamp(0.0, 0.25);

  final optInputs = Map<String, dynamic>.from(kToolExampleInputs['options_stress']!);
  optInputs['equityWeightPct'] = eqPct;
  optInputs['stressScenario'] = rateShockPct >= 1.5 ? 'rates2022' : 'gfc2008';

  final mcInputs = Map<String, dynamic>.from(kToolExampleInputs['monte_carlo']!);
  mcInputs['expectedAnnualReturn'] =
      ((0.08 - (dropPct / 100.0) * 0.12)).clamp(-0.10, 0.20);
  mcInputs['annualVolatility'] =
      (0.14 + (dropPct / 100.0) * 0.15).clamp(0.05, 0.60);
  mcInputs['numSimulations'] = 500;
  mcInputs['seed'] = 42;

  final recipe = <String, dynamic>{
    'schemaVersion': 1,
    'name': 'Macro Shock Pipeline (${eqPct.round()}/${(100 - eqPct).round()})',
    'seed': 42,
    'haltOnCritical': true,
    'steps': [
      {'id': 'bond_shock', 'tool': 'fixed_income', 'inputs': fiInputs},
      {'id': 'stress_replay', 'tool': 'options_stress', 'inputs': optInputs},
      {
        'id': 'mc_aftershock',
        'tool': 'monte_carlo',
        'inputs': mcInputs,
        'bindings': {
          'noteFromStress': {r'$ref': 'steps.stress_replay.runId'},
        },
        'dependsOn': ['bond_shock'],
      },
    ],
  };

  final mcEnv = ToolIoEnvelope.now(tool: 'monte_carlo', seed: 42, inputs: mcInputs);
  return CompiledScenario(
    matched: true,
    prompt: prompt,
    toolId: 'pipeline_studio',
    label: 'Macro Shock Multi-Tool Pipeline',
    summary:
        '${eqPct.round()}/${(100 - eqPct).round()} shock: rates ${rateShockPct >= 0 ? '+' : ''}${(rateShockPct * 100).round()} bps, '
        'equity drawdown −${dropPct.toStringAsFixed(0)}%.',
    envelope: mcEnv,
    pipelineRecipe: recipe,
    audit: AssumptionAuditor.audit(mcEnv),
    inferredAssumptions: [
      'Bond sleeve modeled via 10Y Treasury base (coupon ${(fiInputs['couponRate'] * 100).toStringAsFixed(2)}%, shocked YTM ${(fiInputs['ytm'] * 100).toStringAsFixed(2)}%).',
      'Stress preset mapped to "${optInputs['stressScenario']}" with \$${optInputs['portfolioValue']} portfolio.',
      'Monte Carlo return/vol adjusted heuristically to ${((mcInputs['expectedAnnualReturn'] as double) * 100).toStringAsFixed(1)}% / ${((mcInputs['annualVolatility'] as double) * 100).toStringAsFixed(1)}% (seed 42).',
    ],
    aiPromptFallback: _buildExternalPrompt(prompt, 'pipeline_studio', recipe),
  );
}

CompiledScenario _compileFixedIncome(String prompt) {
  final lower = prompt.toLowerCase();
  final base = Map<String, dynamic>.from(kToolExampleInputs['fixed_income']!);
  final inferred = <String>[];

  final years = _matchDouble(lower, RegExp(r'(\d+(?:\.\d+)?)\s*(?:-|\s)?(?:year|yr)'));
  if (years != null) {
    base['maturityYears'] = years.clamp(1, 40);
  } else {
    inferred.add('maturityYears defaulted to ${base['maturityYears']}');
  }

  final coupon = _matchDouble(lower, RegExp(r'(\d+(?:\.\d+)?)\s*%\s*coupon'));
  if (coupon != null) {
    base['couponRate'] = coupon / 100.0;
  } else {
    inferred.add('couponRate defaulted to ${((base['couponRate'] as num) * 100).toStringAsFixed(2)}%');
  }

  final ytm = _matchDouble(lower, RegExp(r'(\d+(?:\.\d+)?)\s*%\s*(?:ytm|yield)'));
  if (ytm != null) {
    base['ytm'] = ytm / 100.0;
  } else {
    final bps = RegExp(r'(jump|up|rise|hike|\+|drop|cut|fall|-)?\s*(\d+)\s*bp').firstMatch(lower);
    if (bps != null) {
      final delta = (double.tryParse(bps.group(2)!) ?? 0.0) / 10000.0;
      final down = RegExp(r'drop|cut|fall|-').hasMatch(bps.group(1) ?? '');
      base['ytm'] = ((base['ytm'] as num).toDouble() + (down ? -delta : delta)).clamp(0.0, 0.25);
      inferred.add('Applied ${down ? '-' : '+'}${bps.group(2)} bps to baseline YTM.');
    } else {
      inferred.add('ytm defaulted to ${((base['ytm'] as num) * 100).toStringAsFixed(2)}%');
    }
  }

  final env = ToolIoEnvelope.now(tool: 'fixed_income', inputs: base);
  return CompiledScenario(
    matched: true,
    prompt: prompt,
    toolId: 'fixed_income',
    label: 'Fixed Income / Bond Shock',
    summary:
        '${base['maturityYears']}Y bond, coupon ${((base['couponRate'] as num) * 100).toStringAsFixed(2)}%, '
        'YTM ${((base['ytm'] as num) * 100).toStringAsFixed(2)}%.',
    envelope: env,
    audit: AssumptionAuditor.audit(env),
    inferredAssumptions: inferred,
    aiPromptFallback: _buildExternalPrompt(prompt, 'fixed_income', base),
  );
}

CompiledScenario _compileMonteCarlo(String prompt) {
  final lower = prompt.toLowerCase();
  final base = Map<String, dynamic>.from(kToolExampleInputs['monte_carlo']!);
  final inferred = <String>[];

  final bal = _matchDollars(lower, RegExp(r'\$\s*([\d,.]+)\s*(k|m)?'));
  if (bal != null) {
    base['initialBalance'] = bal;
  } else {
    inferred.add('initialBalance defaulted to \$${base['initialBalance']}');
  }

  final yrs = _matchInt(lower, RegExp(r'(\d{1,2})\s*(?:years?|yrs?)'));
  if (yrs != null) {
    base['horizonYears'] = yrs.clamp(1, 60);
  } else {
    inferred.add('horizonYears defaulted to ${base['horizonYears']}');
  }

  final ret = _matchDouble(lower, RegExp(r'(\d+(?:\.\d+)?)\s*%\s*return'));
  if (ret != null) {
    base['expectedAnnualReturn'] = ret / 100.0;
  } else {
    inferred.add('expectedAnnualReturn defaulted to ${((base['expectedAnnualReturn'] as num) * 100).toStringAsFixed(1)}%');
  }

  final vol = _matchDouble(lower, RegExp(r'(\d+(?:\.\d+)?)\s*%\s*vol'));
  if (vol != null) {
    base['annualVolatility'] = vol / 100.0;
  } else {
    inferred.add('annualVolatility defaulted to ${((base['annualVolatility'] as num) * 100).toStringAsFixed(1)}%');
  }

  base['numSimulations'] = 1000;
  final env = ToolIoEnvelope.now(tool: 'monte_carlo', seed: 42, inputs: base);
  return CompiledScenario(
    matched: true,
    prompt: prompt,
    toolId: 'monte_carlo',
    label: 'Monte Carlo Simulation',
    summary:
        '\$${(base['initialBalance'] as num).toStringAsFixed(0)} over ${base['horizonYears']} yrs '
        '(${((base['expectedAnnualReturn'] as num) * 100).toStringAsFixed(1)}% ret / ${((base['annualVolatility'] as num) * 100).toStringAsFixed(1)}% vol).',
    envelope: env,
    audit: AssumptionAuditor.audit(env),
    inferredAssumptions: inferred,
    aiPromptFallback: _buildExternalPrompt(prompt, 'monte_carlo', base),
  );
}

CompiledScenario _fallback(String prompt, String question) => CompiledScenario(
      matched: false,
      prompt: prompt,
      label: 'Needs Clarification / External AI Prompt',
      summary: question,
      clarificationQuestion: question,
      aiPromptFallback: _buildExternalPrompt(
        prompt,
        'monte_carlo',
        kToolExampleInputs['monte_carlo']!,
      ),
    );

String _buildExternalPrompt(
  String prompt,
  String toolId,
  Map<String, dynamic> examplePayload,
) =>
    buildToolAiPrompt(
      toolId: toolId,
      currentEnvelopeJson: {
        'userPrompt': prompt,
        'schemaVersion': 1,
        'tool': toolId,
        'inputs': examplePayload,
      },
      exampleInputs: examplePayload,
    );

int? _matchInt(String input, RegExp re) {
  final m = re.firstMatch(input);
  return m == null ? null : int.tryParse(m.group(1)!);
}

double? _matchDouble(String input, RegExp re) {
  final m = re.firstMatch(input);
  return m == null ? null : double.tryParse(m.group(1)!);
}

double? _matchDollars(String input, RegExp re) {
  final m = re.firstMatch(input);
  if (m == null) return null;
  final rawNum = double.tryParse(m.group(1)!.replaceAll(',', ''));
  if (rawNum == null) return null;
  final suffix = m.group(2)?.toLowerCase();
  if (suffix == 'm') return rawNum * 1e6;
  if (suffix == 'k') return rawNum * 1e3;
  return rawNum;
}

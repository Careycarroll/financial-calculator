import '../../models/tool_io_envelope.dart';
import '../../models/tool_validation.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../regime_switching_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic Markov
/// regime-switching stress test runs.
final EngineResultCache<ToolIoEnvelope> regimeSwitchingEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

T _parseEnumByName<T extends Enum>(
  List<T> values,
  String? raw,
  T fallback,
  String field,
  List<ToolWarning> warnings,
) {
  if (raw == null || raw.isEmpty) return fallback;
  return values.firstWhere(
    (v) => v.name == raw,
    orElse: () {
      warnings.add(
        ToolWarning(
          code: 'unknown_enum_fallback',
          message: 'Unknown $field "$raw"; falling back to ${fallback.name}.',
          field: field,
        ),
      );
      return fallback;
    },
  );
}

List<RegimeParameters>? _parseRegimes(
  Object? raw,
  List<ToolWarning> warnings,
) {
  if (raw == null) return null;
  if (raw is! List) {
    throw const FormatException('inputs.regimes must be an array of objects.');
  }
  final out = <RegimeParameters>[];
  for (final item in raw) {
    if (item is! Map) {
      throw const FormatException('Each entry in inputs.regimes must be an object.');
    }
    final regime = _parseEnumByName(
      MacroRegime.values,
      item['regime'] as String?,
      MacroRegime.disinflation,
      'regimes.regime',
      warnings,
    );
    double reqNum(String key) {
      final v = item[key];
      if (v is num && v.isFinite) return v.toDouble();
      throw FormatException('inputs.regimes.$key must be a finite number.');
    }

    out.add(
      RegimeParameters(
        regime: regime,
        equityMeanAnnual: reqNum('equityMeanAnnual'),
        bondMeanAnnual: reqNum('bondMeanAnnual'),
        cashMeanAnnual: reqNum('cashMeanAnnual'),
        equityVolAnnual: reqNum('equityVolAnnual'),
        bondVolAnnual: reqNum('bondVolAnnual'),
        equityBondCorr: reqNum('equityBondCorr'),
        fatTailDf: (item['fatTailDf'] as num?)?.toDouble() ?? 5.0,
      ),
    );
  }
  return out;
}

List<List<double>>? _parseTransitionMatrix(Object? raw) {
  if (raw == null) return null;
  if (raw is! List) {
    throw const FormatException(
      'inputs.transitionMatrix must be a 2D array of probabilities.',
    );
  }
  final out = <List<double>>[];
  for (final row in raw) {
    if (row is! List) {
      throw const FormatException(
        'Each row in inputs.transitionMatrix must be an array of numbers.',
      );
    }
    out.add([
      for (final v in row)
        if (v is num && v.isFinite)
          v.toDouble()
        else
          throw const FormatException(
            'inputs.transitionMatrix must contain finite numbers.',
          ),
    ]);
  }
  return out;
}

List<ScriptedPhase>? _parseScriptedPhases(
  Object? raw,
  List<ToolWarning> warnings,
) {
  if (raw == null) return null;
  if (raw is! List) {
    throw const FormatException(
      'inputs.scriptedPhases must be an array of objects.',
    );
  }
  final out = <ScriptedPhase>[];
  for (final item in raw) {
    if (item is! Map) {
      throw const FormatException(
        'Each item in inputs.scriptedPhases must be an object.',
      );
    }
    final regime = _parseEnumByName(
      MacroRegime.values,
      item['regime'] as String?,
      MacroRegime.liquidityCrunch,
      'scriptedPhases.regime',
      warnings,
    );
    final months = (item['months'] as num?)?.toInt();
    if (months == null || months < 1) {
      throw const FormatException(
        'inputs.scriptedPhases.months must be an integer >= 1.',
      );
    }
    out.add(
      ScriptedPhase(
        regime: regime,
        months: months,
        equityShockZ: (item['equityShockZ'] as num?)?.toDouble() ?? 0.0,
        bondShockZ: (item['bondShockZ'] as num?)?.toDouble() ?? 0.0,
      ),
    );
  }
  return out;
}

/// Executes [runRegimeSwitchingStress] and optional
/// [runDeterministicStressPath] from a [ToolIoEnvelope] payload.
/// Sleeve weights and annual rates use **decimal** form (sum to `1.0`).
ToolIoEnvelope runRegimeSwitchingFromEnvelope(ToolIoEnvelope envelope) {
  if (envelope.tool != 'regime_switching') {
    throw FormatException(
      'Expected tool "regime_switching", got "${envelope.tool}".',
    );
  }

  final inp = envelope.inputs;
  final seed = envelope.seed ?? (inp['seed'] as num?)?.toInt() ?? 42;
  final cacheKey = ToolIoEnvelope.computeRunId(
    schemaVersion: envelope.schemaVersion,
    engineVersion: envelope.engineVersion,
    tool: 'regime_switching',
    seed: seed,
    inputs: inp,
    dataSnapshotId: envelope.dataSnapshotId,
  );

  return regimeSwitchingEnvelopeCache.getOrCompute(cacheKey, () {
    final warnings = <ToolWarning>[];
    final initialBalance =
        (inp['initialBalance'] as num?)?.toDouble() ?? 100000.0;
    final equityWeight = (inp['equityWeight'] as num?)?.toDouble() ?? 0.60;
    final bondWeight = (inp['bondWeight'] as num?)?.toDouble() ?? 0.30;
    final cashWeight = (inp['cashWeight'] as num?)?.toDouble() ?? 0.10;
    final horizonMonths = (inp['horizonMonths'] as num?)?.toInt() ?? 120;
    final simulations = (inp['simulations'] as num?)?.toInt() ?? 1000;
    final initialRegime = _parseEnumByName(
      MacroRegime.values,
      inp['initialRegime'] as String?,
      MacroRegime.disinflation,
      'initialRegime',
      warnings,
    );
    final useFatTails = (inp['useFatTails'] as bool?) ?? true;
    final regimes = _parseRegimes(inp['regimes'], warnings);
    final transitionMatrix = _parseTransitionMatrix(inp['transitionMatrix']);
    final scriptedPhases = _parseScriptedPhases(
      inp['scriptedPhases'],
      warnings,
    );
    final includeScriptedSeries =
        (inp['includeScriptedSeries'] as bool?) ?? false;

    late final RegimeStressResult res;
    DeterministicStressResult? scripted;
    try {
      res = runRegimeSwitchingStress(
        initialBalance: initialBalance,
        equityWeight: equityWeight,
        bondWeight: bondWeight,
        cashWeight: cashWeight,
        horizonMonths: horizonMonths,
        simulations: simulations,
        initialRegime: initialRegime,
        useFatTails: useFatTails,
        seed: seed,
        regimes: regimes,
        transitionMatrix: transitionMatrix,
      );
      if (scriptedPhases != null && scriptedPhases.isNotEmpty) {
        scripted = runDeterministicStressPath(
          initialBalance: initialBalance,
          equityWeight: equityWeight,
          bondWeight: bondWeight,
          cashWeight: cashWeight,
          phases: scriptedPhases,
          regimes: regimes,
        );
      }
    } on ToolValidationException catch (e) {
      throw FormatException('${e.field}: ${e.message}');
    }

    if (res.regimeStats.any((s) => !s.expectedDurationMonths.isFinite)) {
      warnings.add(
        const ToolWarning(
          code: 'absorbing_regime_detected',
          message:
              'At least one regime has probability ~1.0 self-transition; expectedDurationMonths omitted as absorbing.',
          field: 'transitionMatrix',
        ),
      );
    }

    final outEnv = ToolIoEnvelope.now(
      tool: 'regime_switching',
      seed: seed,
      dataSnapshotId: envelope.dataSnapshotId,
      inputs: inp,
      outputs: {
        'seed': seed,
        'initialBalance': res.initialBalance,
        'equityWeight': res.equityWeight,
        'bondWeight': res.bondWeight,
        'cashWeight': res.cashWeight,
        'horizonMonths': res.horizonMonths,
        'simulations': res.simulations,
        'initialRegime': res.initialRegime.name,
        'useFatTails': res.useFatTails,
        'percentiles': {
          'p5': res.p5,
          'p10': res.p10,
          'p25': res.p25,
          'p50': res.p50,
          'p75': res.p75,
          'p90': res.p90,
          'p95': res.p95,
        },
        'var95TerminalReturn': res.var95TerminalReturn,
        'cvar95TerminalReturn': res.cvar95TerminalReturn,
        'probLoss': res.probLoss,
        'maxDrawdownP50': res.maxDrawdownP50,
        'maxDrawdownP95': res.maxDrawdownP95,
        'regimeTailPenalty': res.regimeTailPenalty,
        'regimeStats': [
          for (final s in res.regimeStats)
            {
              'regime': s.regime.name,
              'stationaryShare': s.stationaryShare,
              'simulatedShare': s.simulatedShare,
              if (s.expectedDurationMonths.isFinite)
                'expectedDurationMonths': s.expectedDurationMonths,
              'analyticMeanAnnual': s.analyticMeanAnnual,
              'analyticVolAnnual': s.analyticVolAnnual,
            },
        ],
        'gaussianBaseline': {
          'meanAnnual': res.gaussianBaseline.meanAnnual,
          'volAnnual': res.gaussianBaseline.volAnnual,
          'terminalP5': res.gaussianBaseline.terminalP5,
          'terminalP50': res.gaussianBaseline.terminalP50,
          'terminalP95': res.gaussianBaseline.terminalP95,
          'var95TerminalReturn': res.gaussianBaseline.var95TerminalReturn,
          'probLoss': res.gaussianBaseline.probLoss,
        },
        if (scripted != null)
          'deterministicStress': {
            'initialBalance': scripted.initialBalance,
            'finalBalance': scripted.finalBalance,
            'totalReturn': scripted.totalReturn,
            'maxDrawdown': scripted.maxDrawdown,
            if (includeScriptedSeries)
              'monthlyBalances': scripted.monthlyBalances,
          },
      },
      warnings: warnings,
    );
    NumericWatchdog.scanOutputs(
      tool: outEnv.tool,
      runId: outEnv.runId,
      outputs: outEnv.outputs,
    );
    return outEnv;
  });
}

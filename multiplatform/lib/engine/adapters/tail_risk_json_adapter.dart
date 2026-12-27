import '../../models/series_provenance.dart';
import '../../models/tool_io_envelope.dart';
import '../../models/tool_validation.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../factor_engine.dart';
import '../tail_risk_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic tail-risk
/// analytics runs (Cornish-Fisher, IID/block bootstrap, optional copula).
final EngineResultCache<ToolIoEnvelope> tailRiskEnvelopeCache =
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

List<double> _resolveNormalizedWeights(
  List<FactorFund> funds,
  Map<String, dynamic> inp,
  List<ToolWarning> warnings,
) {
  final rawWeightsPct = inp['weightsPct'];
  final rawWeights = inp['weights'];
  if (rawWeightsPct is Map && rawWeightsPct.isNotEmpty) {
    final vals = [
      for (final f in funds)
        ((rawWeightsPct[f.ticker] ?? rawWeightsPct[f.ticker.toUpperCase()])
                    as num?)
                ?.toDouble() ??
            0.0,
    ];
    final sum = vals.fold<double>(0.0, (a, b) => a + b);
    if (sum > 1e-12) {
      if ((sum - 100.0).abs() > 0.05) {
        warnings.add(
          const ToolWarning(
            code: 'weights_normalized',
            message: 'weightsPct did not sum to 100; normalized automatically.',
            field: 'weightsPct',
          ),
        );
      }
      return [for (final v in vals) v / sum];
    }
  } else if (rawWeights is Map && rawWeights.isNotEmpty) {
    final vals = [
      for (final f in funds)
        ((rawWeights[f.ticker] ?? rawWeights[f.ticker.toUpperCase()]) as num?)
                ?.toDouble() ??
            0.0,
    ];
    final sum = vals.fold<double>(0.0, (a, b) => a + b);
    if (sum > 1e-12) {
      if ((sum - 1.0).abs() > 1e-4) {
        warnings.add(
          const ToolWarning(
            code: 'weights_normalized',
            message: 'weights did not sum to 1.0; normalized automatically.',
            field: 'weights',
          ),
        );
      }
      return [for (final v in vals) v / sum];
    }
  } else if (rawWeights is List && rawWeights.length == funds.length) {
    final vals = [for (final v in rawWeights) (v as num).toDouble()];
    final sum = vals.fold<double>(0.0, (a, b) => a + b);
    if (sum > 1e-12) {
      return [for (final v in vals) v / sum];
    }
  }
  final eq = 1.0 / funds.length;
  return List<double>.filled(funds.length, eq);
}

Map<String, dynamic> _bootstrapToJson(BootstrapRiskResult r) => {
      'isBlockBootstrap': r.isBlockBootstrap,
      'blockLength': r.blockLength,
      'iterations': r.iterations,
      'horizonLength': r.horizonLength,
      'confidence': r.confidence,
      'periodVar': r.periodVar,
      'periodCvar': r.periodCvar,
      'cumulativeVar': r.cumulativeVar,
      'cumulativeCvar': r.cumulativeCvar,
      'meanLag1AbsAutocorr': r.meanLag1AbsAutocorr,
    };

/// Executes [computeTailRiskSummary] (and optional [simulateCopulaReturns]
/// when `funds.length >= 2`) from a [ToolIoEnvelope] input payload.
ToolIoEnvelope runTailRiskFromEnvelope(
  ToolIoEnvelope envelope, {
  required List<FactorFund> funds,
}) {
  if (envelope.tool != 'tail_risk') {
    throw FormatException(
      'Expected tool "tail_risk", got "${envelope.tool}".',
    );
  }
  if (funds.isEmpty) {
    throw const FormatException(
      'tail_risk requires at least 1 resolved fund.',
    );
  }

  final inp = envelope.inputs;
  final seed = envelope.seed ?? (inp['seed'] as num?)?.toInt() ?? 42;
  final asOfYm =
      normalizeAsOfYm(envelope.asOfDate ?? (inp['asOfDate'] as String?));
  final effFunds = trimFactorFundsAsOf(funds, asOfYm);

  final cacheKey = EngineResultCache.fingerprint([
    ToolIoEnvelope.computeRunId(
      schemaVersion: envelope.schemaVersion,
      engineVersion: envelope.engineVersion,
      tool: 'tail_risk',
      seed: seed,
      inputs: inp,
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
    ),
    for (final f in effFunds) ...[
      f.ticker,
      f.provenance?.source,
      f.provenance?.hasAdjustmentFallback,
      for (final p in f.returns) ...[p.date, p.ret],
    ],
  ]);

  return tailRiskEnvelopeCache.getOrCompute(cacheKey, () {
    final warnings = <ToolWarning>[];
    if (asOfYm != null) {
      warnings.add(
        ToolWarning(
          code: ToolWarningCodes.asOfCutoffApplied,
          message: 'Trimmed input observations to <= $asOfYm.',
          field: 'asOfDate',
        ),
      );
    }
    if (effFunds.any((f) => f.provenance?.hasAdjustmentFallback == true)) {
      warnings.add(
        const ToolWarning(
          code: ToolWarningCodes.adjustmentFallbackDetected,
          message:
              'One or more series contain rows that fell back from missing adj_close to close.',
          field: 'provenance',
        ),
      );
    }

    final confidence = (inp['confidence'] as num?)?.toDouble() ?? 0.95;
    final bootstrapIterations =
        (inp['bootstrapIterations'] as num?)?.toInt() ?? 1000;
    final blockLength = (inp['blockLength'] as num?)?.toInt();
    final horizonLength = (inp['horizonLength'] as num?)?.toInt();
    final maxMonths = (inp['maxMonths'] as num?)?.toInt();
    final includeCopula =
        (inp['includeCopula'] as bool?) ?? (effFunds.length >= 2);
    final copulaType = _parseEnumByName(
      CopulaType.values,
      inp['copulaType'] as String?,
      CopulaType.studentT,
      'copulaType',
      warnings,
    );
    final copulaDf = (inp['degreesOfFreedom'] as num?)?.toDouble() ?? 4.0;
    final copulaSimulations =
        (inp['copulaSimulations'] as num?)?.toInt() ?? 2000;

    final weights = _resolveNormalizedWeights(effFunds, inp, warnings);

    // Align all funds onto common dates (or single-fund history).
    final maps = [
      for (final f in effFunds) {for (final pt in f.returns) pt.date: pt.ret},
    ];
    var commonDates = maps.first.keys
        .where((d) => maps.every((m) => m.containsKey(d)))
        .toList()
      ..sort();
    if (maxMonths != null && maxMonths > 0 && commonDates.length > maxMonths) {
      commonDates = commonDates.sublist(commonDates.length - maxMonths);
    }
    if (commonDates.length < 5) {
      throw FormatException(
        'tail_risk requires at least 5 aligned monthly observations (found ${commonDates.length}).',
      );
    }

    final assetReturns = [
      for (var i = 0; i < effFunds.length; i++)
        [for (final d in commonDates) maps[i][d]!],
    ];
    final portfolioReturns = [
      for (var t = 0; t < commonDates.length; t++)
        () {
          var r = 0.0;
          for (var i = 0; i < effFunds.length; i++) {
            r += weights[i] * assetReturns[i][t];
          }
          return r;
        }(),
    ];

    late final TailRiskSummary summary;
    CopulaSimulationResult? copula;
    try {
      summary = computeTailRiskSummary(
        portfolioReturns,
        confidence: confidence,
        bootstrapIterations: bootstrapIterations,
        blockLength: blockLength,
        horizonLength: horizonLength,
        seed: seed,
      );
      if (includeCopula && effFunds.length >= 2) {
        if (commonDates.length >= 10) {
          copula = simulateCopulaReturns(
            assetReturns: assetReturns,
            weights: weights,
            copulaType: copulaType,
            degreesOfFreedom: copulaDf,
            simulations: copulaSimulations,
            confidence: confidence,
            seed: seed,
          );
        } else {
          warnings.add(
            ToolWarning(
              code: 'insufficient_observations',
              message:
                  'Copula simulation skipped: need >= 10 aligned months (found ${commonDates.length}).',
              field: 'tickers',
            ),
          );
        }
      }
    } on ToolValidationException catch (e) {
      throw FormatException('${e.field}: ${e.message}');
    }

    final cf = summary.parametricAndHistorical;
    if (!cf.cfMonotonic && cf.warning != null) {
      warnings.add(
        ToolWarning(
          code: 'cornish_fisher_non_monotonic',
          message: cf.warning!,
          field: 'parametricAndHistorical',
        ),
      );
    }

    final provenance = buildFundsProvenanceSummary(
      effFunds,
      asOfDate: asOfYm,
    );

    final outEnv = ToolIoEnvelope.now(
      tool: 'tail_risk',
      seed: seed,
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
      provenance: provenance,
      inputs: inp,
      outputs: {
        'seed': seed,
        'tickers': [for (final f in effFunds) f.ticker],
        'weights': {
          for (var i = 0; i < effFunds.length; i++) effFunds[i].ticker: weights[i],
        },
        'startDate': commonDates.first,
        'endDate': commonDates.last,
        'sampleMonths': commonDates.length,
        'confidence': confidence,
        'parametricAndHistorical': {
          'confidence': cf.confidence,
          'gaussianZ': cf.gaussianZ,
          'cornishFisherZ': cf.cornishFisherZ,
          'gaussianVar': cf.gaussianVar,
          'gaussianCvar': cf.gaussianCvar,
          'cornishFisherVar': cf.cornishFisherVar,
          'historicalVar': cf.historicalVar,
          'historicalCvar': cf.historicalCvar,
          'nonNormalTailPenalty': cf.nonNormalTailPenalty,
          'cfMonotonic': cf.cfMonotonic,
          'warning': ?cf.warning,
          'moments': {
            'count': cf.moments.count,
            'mean': cf.moments.mean,
            'stdDev': cf.moments.stdDev,
            'skewness': cf.moments.skewness,
            'excessKurtosis': cf.moments.excessKurtosis,
            'lag1Autocorr': cf.moments.lag1Autocorr,
            'lag1AbsAutocorr': cf.moments.lag1AbsAutocorr,
          },
        },
        'iidBootstrap': _bootstrapToJson(summary.iidBootstrap),
        'blockBootstrap': _bootstrapToJson(summary.blockBootstrap),
        if (copula != null)
          'copula': {
            'copulaType': copula.copulaType.name,
            if (copula.degreesOfFreedom.isFinite)
              'degreesOfFreedom': copula.degreesOfFreedom,
            'assetCount': copula.assetCount,
            'simulations': copula.simulations,
            'confidence': copula.confidence,
            'portfolioVar': copula.portfolioVar,
            'portfolioCvar': copula.portfolioCvar,
            'portfolioMean': copula.portfolioMean,
            'portfolioStdDev': copula.portfolioStdDev,
            'avgLowerTailCoExceedance5': copula.avgLowerTailCoExceedance5,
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

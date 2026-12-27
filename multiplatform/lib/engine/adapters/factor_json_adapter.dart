import '../../models/series_provenance.dart';
import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../factor_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic factor
/// regression runs (#309).
final EngineResultCache<ToolIoEnvelope> factorEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [runMultivariateRegression] from a [ToolIoEnvelope] input payload
/// and returns a new [ToolIoEnvelope] populated with deterministic outputs.
///
/// The caller supplies aligned factor observations [alignedData].
ToolIoEnvelope runFactorRegressionFromEnvelope(
  ToolIoEnvelope envelope, {
  required List<AlignedFactorPoint> alignedData,
  Map<String, FactorDefinition> definitions = const {},
}) {
  if (envelope.tool != 'factor_regression') {
    throw FormatException(
      'Expected tool "factor_regression", got "${envelope.tool}".',
    );
  }

  final inp = envelope.inputs;
  final factorKeys = (inp['factorKeys'] as List?)
          ?.map((e) => e.toString())
          .where((s) => s.isNotEmpty)
          .toList() ??
      const <String>[];
  if (factorKeys.isEmpty) {
    throw const FormatException(
      'inputs.factorKeys must be a non-empty list of factor names.',
    );
  }

  final warnings = <ToolWarning>[];
  final asOfYm =
      normalizeAsOfYm(envelope.asOfDate ?? (inp['asOfDate'] as String?));
  final effAligned = asOfYm == null
      ? alignedData
      : alignedData
          .where((p) => p.date.compareTo(asOfYm) <= 0)
          .toList(growable: false);
  final cacheKey = EngineResultCache.fingerprint([
    ToolIoEnvelope.computeRunId(
      schemaVersion: envelope.schemaVersion,
      engineVersion: envelope.engineVersion,
      tool: 'factor_regression',
      inputs: inp,
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
    ),
    for (final k in (definitions.keys.toList()..sort())) k,
    for (final p in effAligned) ...[
      p.date,
      p.fundExcess,
      p.factors.mktRf,
      p.factors.smb,
      p.factors.hml,
      p.factors.rmw,
      p.factors.cma,
      p.factors.mom,
    ],
  ]);

  return factorEnvelopeCache.getOrCompute(cacheKey, () {
    if (asOfYm != null) {
      warnings.add(
        ToolWarning(
          code: ToolWarningCodes.asOfCutoffApplied,
          message: 'Trimmed aligned factor observations to <= $asOfYm.',
          field: 'asOfDate',
        ),
      );
    }
    final res = runMultivariateRegression(
      effAligned,
      factorKeys,
      definitions: definitions,
    );

    if (res.sampleSize < 24) {
      warnings.add(
        ToolWarning(
          code: ToolWarningCodes.shortSample,
          message:
              'Regression has only ${res.sampleSize} observations (< 24); factor loadings may be unstable.',
        ),
      );
    }

    final provenance = <String, dynamic>{
      'asOfDate': ?asOfYm,
      'sources': ['aligned_factor_input'],
      'adjustmentTypes': [PriceAdjustmentType.unknown.name],
      'hasMixedSources': false,
      'hasMixedAdjustments': false,
      'hasAdjustmentFallback': false,
      if (asOfYm != null) 'vintageStatus': DataVintageStatus.latestRevised.name,
      'series': {
        'ALIGNED_INPUT': {
          'source': 'aligned_factor_input',
          'adjustmentType': PriceAdjustmentType.unknown.name,
          'asOfDate': ?asOfYm,
          if (effAligned.isNotEmpty) 'firstDate': effAligned.first.date,
          if (effAligned.isNotEmpty) 'lastDate': effAligned.last.date,
          'observationCount': effAligned.length,
          'vintageStatus': (asOfYm != null
                  ? DataVintageStatus.latestRevised
                  : DataVintageStatus.unknown)
              .name,
        },
      },
    };

    final outEnv = ToolIoEnvelope.now(
      tool: 'factor_regression',
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
      provenance: provenance,
      inputs: inp,
      warnings: warnings,
      outputs: {
        'sampleSize': res.sampleSize,
        'degreesOfFreedom': res.degreesOfFreedom,
        'rSquared': res.rSquared,
        'adjRSquared': res.adjRSquared,
        'fStat': res.fStat,
        'residualStdErr': res.residualStdErr,
        'annualizedResidualStdErr': res.annualizedResidualStdErr,
        'durbinWatson': res.durbinWatson,
        'alphaMonthly': res.alpha.monthly,
        'alphaAnnualized': res.alpha.annualized,
        'alphaTStat': res.alpha.tStat,
        'loadings': [
          for (final l in res.loadings)
            {
              'key': l.key,
              'beta': l.beta,
              'stdErr': l.stdError,
              'tStat': l.tStat,
              'pValue': l.pVal,
            },
        ],
      },
    );
    NumericWatchdog.scanOutputs(
      tool: outEnv.tool,
      runId: outEnv.runId,
      outputs: outEnv.outputs,
    );
    return outEnv;
  });
}

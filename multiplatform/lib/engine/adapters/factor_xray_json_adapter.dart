import '../../models/series_provenance.dart';
import '../../models/tool_io_envelope.dart';
import '../../models/tool_validation.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../factor_engine.dart';
import '../factor_xray_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic Factor X-Ray
/// and ETF holdings overlap runs.
final EngineResultCache<ToolIoEnvelope> factorXrayEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

Map<String, double> _resolveWeights({
  required List<FactorFund> funds,
  required Map<String, dynamic> inp,
  required String weightsKey,
  required String weightsPctKey,
  required bool normalize,
  required List<ToolWarning> warnings,
}) {
  final available = {for (final f in funds) f.ticker.trim().toUpperCase()};
  final rawPct = inp[weightsPctKey];
  final rawDec = inp[weightsKey];

  if (rawPct is Map && rawPct.isNotEmpty) {
    final out = <String, double>{};
    for (final e in rawPct.entries) {
      final t = e.key.toString().trim().toUpperCase();
      final v = e.value;
      if (v is! num || !v.isFinite || v < 0) {
        throw FormatException('inputs.$weightsPctKey.$t must be a non-negative finite number.');
      }
      if (!available.contains(t)) {
        throw FormatException(
          'inputs.$weightsPctKey references unresolved ticker "$t".',
        );
      }
      out[t] = (out[t] ?? 0.0) + v.toDouble() / 100.0;
    }
    final sum = out.values.fold<double>(0.0, (a, b) => a + b);
    if (normalize && sum > 1e-12 && (sum - 1.0).abs() > 1e-4) {
      warnings.add(
        ToolWarning(
          code: 'weights_normalized',
          message: '$weightsPctKey did not sum to 100; normalized automatically.',
          field: weightsPctKey,
        ),
      );
    }
    return out;
  }

  if (rawDec is Map && rawDec.isNotEmpty) {
    final out = <String, double>{};
    for (final e in rawDec.entries) {
      final t = e.key.toString().trim().toUpperCase();
      final v = e.value;
      if (v is! num || !v.isFinite || v < 0) {
        throw FormatException('inputs.$weightsKey.$t must be a non-negative finite number.');
      }
      if (!available.contains(t)) {
        throw FormatException(
          'inputs.$weightsKey references unresolved ticker "$t".',
        );
      }
      out[t] = (out[t] ?? 0.0) + v.toDouble();
    }
    final sum = out.values.fold<double>(0.0, (a, b) => a + b);
    if (normalize && sum > 1e-12 && (sum - 1.0).abs() > 1e-4) {
      warnings.add(
        ToolWarning(
          code: 'weights_normalized',
          message: '$weightsKey did not sum to 1.0; normalized automatically.',
          field: weightsKey,
        ),
      );
    }
    return out;
  }

  if (weightsKey == 'weights') {
    final eq = 1.0 / funds.length;
    return {for (final f in funds) f.ticker.trim().toUpperCase(): eq};
  }
  return const {};
}

Map<String, FundHoldingsProfile> _parseHoldingsProfiles(Object? raw) {
  if (raw == null) return const {};
  if (raw is! Map) {
    throw const FormatException(
      'inputs.holdings must be an object mapping fund ticker -> profile.',
    );
  }
  final out = <String, FundHoldingsProfile>{};
  for (final entry in raw.entries) {
    final ft = entry.key.toString().trim().toUpperCase();
    final val = entry.value;
    if (val is! Map) {
      throw FormatException('inputs.holdings.$ft must be an object.');
    }
    final rawList = val['holdings'];
    if (rawList is! List) {
      throw FormatException('inputs.holdings.$ft.holdings must be an array.');
    }
    final constituents = <FundConstituent>[];
    for (final item in rawList) {
      if (item is! Map) {
        throw FormatException(
          'Each item in inputs.holdings.$ft.holdings must be an object.',
        );
      }
      final sym = (item['ticker'] ?? '').toString().trim().toUpperCase();
      final w = item['weight'];
      if (w is! num || !w.isFinite) {
        throw FormatException(
          'inputs.holdings.$ft.${sym.isEmpty ? '?' : sym}.weight must be a finite number.',
        );
      }
      constituents.add(
        FundConstituent(
          ticker: sym,
          name: (item['name'] as String?) ?? '',
          weight: w.toDouble(),
          cusip: item['cusip'] as String?,
          isin: item['isin'] as String?,
          sector: item['sector'] as String?,
          assetClass: item['assetClass'] as String?,
          modifiedDurationYears:
              (item['modifiedDurationYears'] as num?)?.toDouble(),
          creditSpreadBps: (item['creditSpreadBps'] as num?)?.toDouble(),
        ),
      );
    }
    out[ft] = FundHoldingsProfile(
      fundTicker: ft,
      holdings: constituents,
      asOfDate: val['asOfDate'] as String?,
      source: val['source'] as String?,
    );
  }
  return out;
}

Map<String, FundCharacteristics>? _parseFundCharacteristics(Object? raw) {
  if (raw == null) return null;
  if (raw is! Map) {
    throw const FormatException(
      'inputs.fundCharacteristics must be an object mapping ticker -> characteristics.',
    );
  }
  final out = <String, FundCharacteristics>{};
  for (final entry in raw.entries) {
    final ft = entry.key.toString().trim().toUpperCase();
    final v = entry.value;
    if (v is! Map) continue;
    out[ft] = FundCharacteristics(
      modifiedDurationYears: (v['modifiedDurationYears'] as num?)?.toDouble(),
      creditSpreadBps: (v['creditSpreadBps'] as num?)?.toDouble(),
      highYieldWeight: (v['highYieldWeight'] as num?)?.toDouble(),
      investmentGradeWeight: (v['investmentGradeWeight'] as num?)?.toDouble(),
    );
  }
  return out.isEmpty ? null : out;
}

Map<String, String> _parseTickerAliases(Object? raw) {
  if (raw is! Map) return const {};
  return {
    for (final e in raw.entries)
      e.key.toString().trim().toUpperCase():
          e.value.toString().trim().toUpperCase(),
  };
}

List<DurationCreditObservation>? _parseDurationCredit(
  Map<String, dynamic> inp,
  String? asOfYm,
) {
  final rawDc = inp['durationCreditSeries'];
  if (rawDc is List && rawDc.isNotEmpty) {
    final out = <DurationCreditObservation>[];
    for (final item in rawDc) {
      if (item is Map && item['date'] != null) {
        final d = item['date'].toString();
        if (asOfYm != null && d.compareTo(asOfYm) > 0) continue;
        out.add(
          DurationCreditObservation(
            date: d,
            duration: (item['duration'] as num?)?.toDouble(),
            credit: (item['credit'] as num?)?.toDouble(),
          ),
        );
      }
    }
    return out.isEmpty ? null : out;
  }
  return null;
}

DurationCreditBuildResult? _buildFromYieldSpreads(
  Map<String, dynamic> inp,
  String? asOfYm,
) {
  final rawYs = inp['yieldSpreadSeries'];
  if (rawYs is! List || rawYs.isEmpty) return null;
  final obs = <YieldSpreadObservation>[];
  for (final item in rawYs) {
    if (item is Map &&
        item['date'] != null &&
        item['treasuryYieldDecimal'] is num) {
      final d = item['date'].toString();
      if (asOfYm != null && d.compareTo(asOfYm) > 0) continue;
      obs.add(
        YieldSpreadObservation(
          date: d,
          treasuryYieldDecimal:
              (item['treasuryYieldDecimal'] as num).toDouble(),
          shortRateDecimal: (item['shortRateDecimal'] as num?)?.toDouble(),
          igSpreadDecimal: (item['igSpreadDecimal'] as num?)?.toDouble(),
          hySpreadDecimal: (item['hySpreadDecimal'] as num?)?.toDouble(),
        ),
      );
    }
  }
  if (obs.length < 2) return null;
  return buildDurationCreditFactors(
    obs,
    treasuryDurationYears:
        (inp['treasuryDurationYears'] as num?)?.toDouble() ?? 7.5,
    treasuryConvexity: (inp['treasuryConvexity'] as num?)?.toDouble() ?? 65.0,
    spreadDurationYears:
        (inp['spreadDurationYears'] as num?)?.toDouble() ?? 4.0,
    useHighYieldSpread: (inp['useHighYieldSpread'] as bool?) ?? true,
  );
}

Map<String, dynamic> _flagToJson(XrayFlag f) => {
      'code': f.code.name,
      'severity': f.severity,
      'message': f.message,
      'tickers': f.tickers,
      'value': ?f.value,
    };

/// Executes [evaluatePortfolioXray] (return-based factor decomposition +
/// optional ETF holdings overlap + optional benchmark comparison) from a
/// [ToolIoEnvelope] input payload.
///
/// Factor outputs are nested under `factor` to avoid false-positive
/// `CrossEngineSanity` flags against single-fund regressions.
ToolIoEnvelope runFactorXrayFromEnvelope(
  ToolIoEnvelope envelope, {
  required List<FactorFund> funds,
  required List<FactorObservation> factorSeries,
  Map<String, FactorDefinition> definitions = const {},
}) {
  if (envelope.tool != 'factor_xray') {
    throw FormatException(
      'Expected tool "factor_xray", got "${envelope.tool}".',
    );
  }
  if (funds.isEmpty) {
    throw const FormatException(
      'factor_xray requires at least 1 resolved fund.',
    );
  }

  final inp = envelope.inputs;
  final asOfYm =
      normalizeAsOfYm(envelope.asOfDate ?? (inp['asOfDate'] as String?));
  final effFunds = trimFactorFundsAsOf(funds, asOfYm);
  final effFactors = trimFactorSeriesAsOf(factorSeries, asOfYm);

  final cacheKey = EngineResultCache.fingerprint([
    ToolIoEnvelope.computeRunId(
      schemaVersion: envelope.schemaVersion,
      engineVersion: envelope.engineVersion,
      tool: 'factor_xray',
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
    for (final o in effFactors) ...[
      o.date,
      o.mktRf,
      o.smb,
      o.hml,
      o.rmw,
      o.cma,
      o.mom,
      o.rf,
    ],
  ]);

  return factorXrayEnvelopeCache.getOrCompute(cacheKey, () {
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

    final normalizeWeights = (inp['normalizeWeights'] as bool?) ?? true;
    final weights = _resolveWeights(
      funds: effFunds,
      inp: inp,
      weightsKey: 'weights',
      weightsPctKey: 'weightsPct',
      normalize: normalizeWeights,
      warnings: warnings,
    );
    final benchmarkWeights = _resolveWeights(
      funds: effFunds,
      inp: inp,
      weightsKey: 'benchmarkWeights',
      weightsPctKey: 'benchmarkWeightsPct',
      normalize: normalizeWeights,
      warnings: warnings,
    );

    final includeInvestmentFactor =
        (inp['includeInvestmentFactor'] as bool?) ?? true;
    final startDate = inp['startDate'] as String?;
    final endDate = inp['endDate'] as String? ?? asOfYm;
    final maxMonths = (inp['maxMonths'] as num?)?.toInt();
    final duplicateHoldingThreshold =
        (inp['duplicateHoldingThreshold'] as num?)?.toDouble() ?? 0.05;
    final concentrationThreshold =
        (inp['concentrationThreshold'] as num?)?.toDouble() ?? 0.10;
    final profiles = _parseHoldingsProfiles(inp['holdings']);
    final aliases = _parseTickerAliases(inp['tickerAliases']);
    final fundCharacteristics =
        _parseFundCharacteristics(inp['fundCharacteristics']);
    final dcBuilt = _buildFromYieldSpreads(inp, asOfYm);
    final dcSeries =
        _parseDurationCredit(inp, asOfYm) ?? dcBuilt?.observations;

    // Apply optional maxMonths window onto effective funds cleanly.
    final windowedFunds = (maxMonths != null && maxMonths > 0)
        ? [
            for (final f in effFunds)
              FactorFund(
                ticker: f.ticker,
                name: f.name,
                returns: f.returns.length > maxMonths
                    ? f.returns.sublist(f.returns.length - maxMonths)
                    : f.returns,
                provenance: f.provenance,
              ),
          ]
        : effFunds;

    late final PortfolioXrayResult res;
    try {
      final factorPlan = prepareFactorXrayPlan(
        funds: windowedFunds,
        factorSeries: effFactors,
        durationCreditSeries: dcSeries,
        durationProxyYears: dcBuilt?.treasuryDurationYears,
        creditSpreadDurationYears: dcBuilt?.spreadDurationYears,
        includeInvestmentFactor: includeInvestmentFactor,
        startDate: startDate,
        endDate: endDate,
        definitions: definitions,
      );
      final overlapPlan = profiles.isNotEmpty
          ? prepareHoldingsOverlapPlan(
              fundTickers: [for (final f in windowedFunds) f.ticker],
              profiles: profiles,
              tickerAliases: aliases,
            )
          : null;
      res = evaluatePortfolioXray(
        weights: weights,
        factorPlan: factorPlan,
        overlapPlan: overlapPlan,
        benchmarkWeights:
            benchmarkWeights.isNotEmpty ? benchmarkWeights : null,
        fundCharacteristics: fundCharacteristics,
        normalizeWeights: normalizeWeights,
        duplicateHoldingThreshold: duplicateHoldingThreshold,
        concentrationThreshold: concentrationThreshold,
      );
    } on ToolValidationException catch (e) {
      throw FormatException('${e.field}: ${e.message}');
    }

    // Surface warning/critical X-ray flags (incl. partialDisclosure) as ToolWarnings.
    for (final flag in res.allFlags) {
      if (flag.severity == 'warning' || flag.severity == 'critical') {
        warnings.add(
          ToolWarning(
            code: flag.code.name,
            message: flag.message,
            field: flag.tickers.isNotEmpty ? flag.tickers.join(',') : 'xray',
          ),
        );
      }
    }

    final factorRes = res.factorResult;
    final overlapRes = res.overlapResult;
    final benchCmp = res.benchmarkComparison;
    final provenance = buildFundsProvenanceSummary(
      windowedFunds,
      factorSeries: effFactors,
      asOfDate: asOfYm,
    );

    final outEnv = ToolIoEnvelope.now(
      tool: 'factor_xray',
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
      provenance: provenance,
      inputs: inp,
      outputs: {
        'tickers': [for (final f in windowedFunds) f.ticker],
        'weights': factorRes?.normalizedWeights ??
            overlapRes?.normalizedWeights ??
            weights,
        if (factorRes != null)
          'factor': {
            'sampleMonths': factorRes.sampleMonths,
            'degreesOfFreedom': factorRes.degreesOfFreedom,
            'startDate': factorRes.startDate,
            'endDate': factorRes.endDate,
            'alphaMonthly': factorRes.alphaMonthly,
            'alphaAnnualized': factorRes.alphaAnnualized,
            'alphaStdError': factorRes.alphaStdError,
            'alphaTStat': factorRes.alphaTStat,
            'alphaPVal': factorRes.alphaPVal,
            'alphaStars': factorRes.alphaStars,
            'rSquared': factorRes.rSquared,
            'adjRSquared': factorRes.adjRSquared,
            'fStat': factorRes.fStat,
            'residualStdErr': factorRes.residualStdErr,
            'annualizedResidualStdErr': factorRes.annualizedResidualStdErr,
            'annualizedExcessVol': factorRes.annualizedExcessVol,
            'factorVarianceShare': factorRes.factorVarianceShare,
            'idiosyncraticVarianceShare': factorRes.idiosyncraticVarianceShare,
            'exposures': [
              for (final e in factorRes.exposures)
                {
                  'key': e.key,
                  'symbol': e.symbol,
                  'name': e.name,
                  'availability': e.availability.name,
                  if (e.unavailableReason != null)
                    'unavailableReason': e.unavailableReason!.name,
                  'beta': ?e.beta,
                  'stdError': ?e.stdError,
                  'tStat': ?e.tStat,
                  'pVal': ?e.pVal,
                  'stars': e.stars,
                  'isStatisticallySignificant': e.isStatisticallySignificant,
                  'tiltLabel': e.tiltLabel,
                  'annualizedFactorReturn': ?e.annualizedFactorReturn,
                  'annualizedReturnContribution':
                      ?e.annualizedReturnContribution,
                  'varianceContribution': ?e.varianceContribution,
                  'varianceShare': ?e.varianceShare,
                },
            ],
            if (factorRes.characteristics != null)
              'characteristics': {
                'weightedModifiedDurationYears':
                    ?factorRes.characteristics!.weightedModifiedDurationYears,
                'durationCoverageWeight':
                    factorRes.characteristics!.durationCoverageWeight,
                'weightedCreditSpreadBps':
                    ?factorRes.characteristics!.weightedCreditSpreadBps,
                'creditSpreadCoverageWeight':
                    factorRes.characteristics!.creditSpreadCoverageWeight,
                'weightedHighYieldFraction':
                    ?factorRes.characteristics!.weightedHighYieldFraction,
                'impliedDurationYearsFromBeta':
                    ?factorRes.characteristics!.impliedDurationYearsFromBeta,
                'hasDurationDivergence':
                    factorRes.characteristics!.hasDurationDivergence,
              },
          },
        if (overlapRes != null)
          'overlap': {
            'nominalFundCount': overlapRes.nominalFundCount,
            'totalDisclosedHoldingsCount':
                overlapRes.totalDisclosedHoldingsCount,
            'totalDisclosedWeight': overlapRes.totalDisclosedWeight,
            'totalUndisclosedWeight': overlapRes.totalUndisclosedWeight,
            'duplicateExposureWeight': overlapRes.duplicateExposureWeight,
            'duplicateExposureRatio': overlapRes.duplicateExposureRatio,
            'disclosedHhi': overlapRes.disclosedHhi,
            'disclosedEffectiveHoldings': overlapRes.disclosedEffectiveHoldings,
            'sectorWeights': overlapRes.sectorWeights,
            'assetClassWeights': overlapRes.assetClassWeights,
            'matrixFundTickers': overlapRes.matrixFundTickers,
            'pairwiseOverlapMatrix': overlapRes.pairwiseOverlapMatrix,
            'topOverlappingPairs': [
              for (final p in overlapRes.topOverlappingPairs)
                {
                  'fundA': p.fundA,
                  'fundB': p.fundB,
                  'weightedOverlap': p.weightedOverlap,
                  'jaccardOverlap': p.jaccardOverlap,
                  'sharedCount': p.sharedCount,
                  'unionCount': p.unionCount,
                  'severity': p.severity.name,
                  'effectivePortfolioOverlap': p.effectivePortfolioOverlap,
                  'topSharedHoldings': [
                    for (final s in p.topSharedHoldings)
                      {
                        'ticker': s.ticker,
                        'name': s.name,
                        'weightInA': s.weightInA,
                        'weightInB': s.weightInB,
                        'overlapWeight': s.overlapWeight,
                      },
                  ],
                },
            ],
            'topLookThroughHoldings': [
              for (final h in overlapRes.lookThroughHoldings.take(25))
                {
                  'ticker': h.ticker,
                  'name': h.name,
                  'effectiveWeight': h.effectiveWeight,
                  'fundContributions': h.fundContributions,
                  'fundCount': h.fundCount,
                  'isDuplicate': h.isDuplicate,
                  'isExpanded': h.isExpanded,
                  'sector': ?h.sector,
                  'assetClass': ?h.assetClass,
                },
            ],
          },
        if (benchCmp != null)
          'benchmarkComparison': {
            'activeFactorBetas': {
              for (final e in benchCmp.activeFactorBetas.entries)
                e.key.key: e.value,
            },
            'activeShare': ?benchCmp.activeShare,
            'isPartialCoverage': benchCmp.isPartialCoverage,
          },
        'flags': [for (final f in res.allFlags) _flagToJson(f)],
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

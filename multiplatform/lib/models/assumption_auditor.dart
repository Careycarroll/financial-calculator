import 'tool_io_envelope.dart';

/// Severity of an automated assumption/anomaly audit flag.
enum AuditSeverity {
  info,
  warning,
  critical,
}

/// Canonical machine-readable audit codes for pre- and post-execution
/// safety checks on tool envelopes.
abstract final class AuditFlagCodes {
  static const String shortLookback = 'audit_short_lookback';
  static const String zeroFees = 'audit_zero_fees';
  static const String extremeReturnAssumption = 'audit_extreme_return';
  static const String extremeVolatilityAssumption = 'audit_extreme_volatility';
  static const String invalidCorrelation = 'audit_invalid_correlation';
  static const String concentratedWeight = 'audit_concentrated_weight';
  static const String survivorshipBiasRisk = 'audit_survivorship_bias_risk';
  static const String fatTailUnderstatement = 'audit_fat_tail_understatement';
  static const String missingSeed = 'audit_missing_seed';
  static const String missingSnapshot = 'audit_missing_snapshot';
  static const String mixedDataSources = 'audit_mixed_data_sources';
  static const String mixedAdjustmentTypes = 'audit_mixed_adjustment_types';
  static const String unadjustedFallback = 'audit_unadjusted_fallback';
  static const String legacyUnverifiedSource = 'audit_legacy_unverified_source';
  static const String revisedVintageLimitation =
      'audit_revised_vintage_limitation';
  static const String unboundedAsOfDate = 'audit_unbounded_as_of_date';
  static const String nonFiniteOutput = 'audit_non_finite_output';
  static const String extremeDrawdownOutput = 'audit_extreme_drawdown_output';
}

/// A single red/safety flag raised by [AssumptionAuditor].
class AuditFlag {
  final String code;
  final AuditSeverity severity;
  final String message;
  final String? field;
  final String? recommendation;

  const AuditFlag({
    required this.code,
    required this.severity,
    required this.message,
    this.field,
    this.recommendation,
  });

  /// Converts this flag into a [ToolWarning] for embedding in a [ToolIoEnvelope].
  ToolWarning toToolWarning() => ToolWarning(
        code: code,
        message: message,
        field: field,
      );

  Map<String, dynamic> toJson() => {
        'code': code,
        'severity': severity.name,
        'message': message,
        if (field != null) 'field': field,
        if (recommendation != null) 'recommendation': recommendation,
      };
}

/// Result of auditing a [ToolIoEnvelope] before or after execution.
class AuditReport {
  final String tool;
  final List<AuditFlag> flags;

  const AuditReport({
    required this.tool,
    required this.flags,
  });

  bool get hasCritical => flags.any((f) => f.severity == AuditSeverity.critical);
  bool get hasWarnings => flags.any((f) => f.severity == AuditSeverity.warning);
  bool get isClean => flags.isEmpty;

  /// Safe for unattended automation only when no critical flags are raised.
  bool get safeForAutomation => !hasCritical;

  Map<String, dynamic> toJson() => {
        'tool': tool,
        'safeForAutomation': safeForAutomation,
        'criticalCount':
            flags.where((f) => f.severity == AuditSeverity.critical).length,
        'warningCount':
            flags.where((f) => f.severity == AuditSeverity.warning).length,
        'infoCount': flags.where((f) => f.severity == AuditSeverity.info).length,
        'flags': flags.map((f) => f.toJson()).toList(),
      };
}

/// Pure-Dart automated anomaly and assumption auditor (#233).
///
/// Inspects [ToolIoEnvelope] inputs and outputs for questionable assumptions,
/// invalid statistical bounds, missing reproducibility metadata, and
/// non-finite outputs so automated workflows can gate or annotate runs.
abstract final class AssumptionAuditor {
  static const _stochasticTools = {'monte_carlo'};
  static const _marketDataTools = {
    'monte_carlo',
    'portfolio_backtest',
    'black_litterman',
    'portfolio_optimizer',
    'capm',
    'factor_regression',
  };

  /// Audits an envelope's inputs (and outputs, if present) and returns an
  /// [AuditReport] containing structured red/safety flags.
  static AuditReport audit(ToolIoEnvelope envelope) {
    final flags = <AuditFlag>[];
    final inputs = envelope.inputs;

    _auditReproducibility(envelope, flags);
    _auditProvenance(envelope, flags);
    _auditLookback(inputs, flags);
    _auditFees(inputs, flags);
    _auditReturnAndVol(inputs, flags);
    _auditCorrelations(inputs, flags);
    _auditWeights(inputs, flags);
    _auditFatTails(envelope.tool, inputs, flags);
    if (envelope.outputs != null) {
      _auditOutputs(envelope.outputs!, flags);
    }

    return AuditReport(tool: envelope.tool, flags: flags);
  }

  static void _auditReproducibility(
    ToolIoEnvelope envelope,
    List<AuditFlag> flags,
  ) {
    if (_stochasticTools.contains(envelope.tool) && envelope.seed == null) {
      flags.add(
        const AuditFlag(
          code: AuditFlagCodes.missingSeed,
          severity: AuditSeverity.warning,
          message:
              'Stochastic tool run has no PRNG seed; results are not strictly reproducible.',
          field: 'seed',
          recommendation: 'Provide an explicit integer "seed" for automation.',
        ),
      );
    }
    if (_marketDataTools.contains(envelope.tool) &&
        envelope.dataSnapshotId == null) {
      flags.add(
        const AuditFlag(
          code: AuditFlagCodes.missingSnapshot,
          severity: AuditSeverity.info,
          message:
              'Run is not pinned to a frozen MarketDataSnapshot; live data updates may alter results.',
          field: 'dataSnapshotId',
          recommendation:
              'Freeze inputs with MarketDataSnapshot.freeze() for auditability.',
        ),
      );
    }
  }

  static void _auditProvenance(
    ToolIoEnvelope envelope,
    List<AuditFlag> flags,
  ) {
    final prov = envelope.provenance;
    if (prov == null || prov.isEmpty) return;

    final asOf = envelope.asOfDate ?? (prov['asOfDate'] as String?);
    final isMarketTool = _marketDataTools.contains(envelope.tool);

    if (isMarketTool && (asOf == null || asOf.trim().isEmpty)) {
      flags.add(
        const AuditFlag(
          code: AuditFlagCodes.unboundedAsOfDate,
          severity: AuditSeverity.info,
          message:
              'No point-in-time asOfDate cutoff set; analysis runs through latest loaded observations.',
          field: 'asOfDate',
          recommendation:
              'Set an explicit asOfDate when reproducing historical analyses.',
        ),
      );
    }

    if (prov['hasMixedSources'] == true) {
      final srcs = (prov['sources'] as List?)?.join(', ') ?? 'multiple';
      flags.add(
        AuditFlag(
          code: AuditFlagCodes.mixedDataSources,
          severity: AuditSeverity.warning,
          message: 'Series mix multiple data sources ($srcs).',
          field: 'provenance.sources',
          recommendation:
              'Verify calendar alignment and return conventions across sources.',
        ),
      );
    }

    if (prov['hasMixedAdjustments'] == true) {
      final adjs = (prov['adjustmentTypes'] as List?)?.join(', ') ?? 'multiple';
      flags.add(
        AuditFlag(
          code: AuditFlagCodes.mixedAdjustmentTypes,
          severity: AuditSeverity.warning,
          message:
              'Series mix corporate-action adjustment types ($adjs); comparisons may be biased by dividends or splits.',
          field: 'provenance.adjustmentTypes',
          recommendation:
              'Align all holdings and benchmark to total-return adjusted or price-only series.',
        ),
      );
    }

    if (prov['hasAdjustmentFallback'] == true) {
      flags.add(
        const AuditFlag(
          code: AuditFlagCodes.unadjustedFallback,
          severity: AuditSeverity.warning,
          message:
              'One or more rows fell back from missing adj_close to unadjusted close.',
          field: 'provenance.hasAdjustmentFallback',
          recommendation:
              'Re-sync or inspect affected tickers for dividend/split gaps.',
        ),
      );
    }

    if (prov['hasLegacyUnverifiedSource'] == true) {
      flags.add(
        const AuditFlag(
          code: AuditFlagCodes.legacyUnverifiedSource,
          severity: AuditSeverity.info,
          message:
              'Includes legacy DB rows (source "yfinance") written before adj_fallback tracking.',
          field: 'provenance.sources',
          recommendation:
              'Re-sync Market DB to tag rows with yahoo_chart_v8 provenance.',
        ),
      );
    }

    final vintage = prov['vintageStatus'] as String?;
    if (asOf != null &&
        asOf.trim().isNotEmpty &&
        vintage == 'latestRevised') {
      flags.add(
        AuditFlag(
          code: AuditFlagCodes.revisedVintageLimitation,
          severity: AuditSeverity.info,
          message:
              'Point-in-time cutoff ($asOf) trims dates strictly, but live sources still reflect retroactively revised values and surviving tickers.',
          field: 'asOfDate',
        ),
      );
    }
  }

  static void _auditLookback(
    Map<String, dynamic> inputs,
    List<AuditFlag> flags,
  ) {
    final lookbackYears = _asDouble(inputs['lookbackYears']) ??
        _asDouble(inputs['horizonYears']);
    if (lookbackYears != null &&
        inputs.containsKey('lookbackYears') &&
        lookbackYears < 3) {
      flags.add(
        AuditFlag(
          code: AuditFlagCodes.shortLookback,
          severity: AuditSeverity.warning,
          message:
              'Short lookback window (${lookbackYears.toStringAsFixed(1)}y) may miss full market cycles.',
          field: 'lookbackYears',
          recommendation: 'Use at least 5–10 years of history when available.',
        ),
      );
    }

    final startDate = inputs['startDate'];
    final endDate = inputs['endDate'];
    if (startDate is String && endDate is String) {
      final start = DateTime.tryParse(startDate);
      final end = DateTime.tryParse(endDate);
      if (start != null && end != null) {
        final years = end.difference(start).inDays / 365.25;
        if (years >= 0 && years < 3) {
          flags.add(
            AuditFlag(
              code: AuditFlagCodes.shortLookback,
              severity: AuditSeverity.warning,
              message:
                  'Date range spans only ${years.toStringAsFixed(1)} years; sample may be regime-biased.',
              field: 'startDate',
            ),
          );
        }
        if (end.difference(start).inDays > 365 * 10) {
          flags.add(
            const AuditFlag(
              code: AuditFlagCodes.survivorshipBiasRisk,
              severity: AuditSeverity.info,
              message:
                  'Long historical window (>10y) using current tickers carries survivorship bias risk.',
              field: 'tickers',
              recommendation:
                  'Treat backtests of surviving single stocks cautiously.',
            ),
          );
        }
      }
    }
  }

  static void _auditFees(Map<String, dynamic> inputs, List<AuditFlag> flags) {
    for (final key in const ['expenseRatio', 'feeRate', 'tradingCostBps']) {
      final val = _asDouble(inputs[key]);
      if (val != null && val == 0) {
        flags.add(
          AuditFlag(
            code: AuditFlagCodes.zeroFees,
            severity: AuditSeverity.info,
            message:
                'Zero fee/cost assumption ($key = 0) may overstate net performance.',
            field: key,
          ),
        );
      }
    }
  }

  static void _auditReturnAndVol(
    Map<String, dynamic> inputs,
    List<AuditFlag> flags,
  ) {
    for (final key in const ['expectedReturn', 'annualReturn', 'mu']) {
      final val = _asDouble(inputs[key]);
      if (val != null && (val > 0.25 || val < -0.20)) {
        flags.add(
          AuditFlag(
            code: AuditFlagCodes.extremeReturnAssumption,
            severity: AuditSeverity.warning,
            message:
                'Extreme annual return assumption ($key = ${(val * 100).toStringAsFixed(1)}%).',
            field: key,
            recommendation: 'Verify decimal vs percent unit contract.',
          ),
        );
      }
    }

    for (final key in const ['volatility', 'annualVolatility', 'sigma']) {
      final val = _asDouble(inputs[key]);
      if (val != null && (val < 0 || val > 1.5)) {
        flags.add(
          AuditFlag(
            code: AuditFlagCodes.extremeVolatilityAssumption,
            severity: val < 0 ? AuditSeverity.critical : AuditSeverity.warning,
            message:
                'Unusual volatility assumption ($key = ${(val * 100).toStringAsFixed(1)}%).',
            field: key,
          ),
        );
      }
    }
  }

  static void _auditCorrelations(
    Map<String, dynamic> inputs,
    List<AuditFlag> flags,
  ) {
    final matrix = inputs['correlationMatrix'];
    if (matrix is! List) return;
    for (var i = 0; i < matrix.length; i++) {
      final row = matrix[i];
      if (row is! List) continue;
      for (var j = 0; j < row.length; j++) {
        final v = _asDouble(row[j]);
        if (v == null) continue;
        if (v < -1.0001 || v > 1.0001) {
          flags.add(
            AuditFlag(
              code: AuditFlagCodes.invalidCorrelation,
              severity: AuditSeverity.critical,
              message:
                  'Correlation out of [-1, 1] bounds at [$i][$j]: $v.',
              field: 'correlationMatrix',
            ),
          );
          return;
        }
        if (i == j && (v - 1.0).abs() > 0.001) {
          flags.add(
            AuditFlag(
              code: AuditFlagCodes.invalidCorrelation,
              severity: AuditSeverity.critical,
              message:
                  'Correlation matrix diagonal entry [$i][$j] is $v (expected 1.0).',
              field: 'correlationMatrix',
            ),
          );
          return;
        }
      }
    }
  }

  static void _auditWeights(
    Map<String, dynamic> inputs,
    List<AuditFlag> flags,
  ) {
    final weights = inputs['weights'];
    if (weights is Map) {
      for (final entry in weights.entries) {
        final w = _asDouble(entry.value);
        if (w != null && w > 0.60) {
          flags.add(
            AuditFlag(
              code: AuditFlagCodes.concentratedWeight,
              severity: AuditSeverity.info,
              message:
                  'Single-asset concentration: ${entry.key} is ${(w * 100).toStringAsFixed(1)}% of portfolio.',
              field: 'weights',
            ),
          );
        }
      }
    }
  }

  static void _auditFatTails(
    String tool,
    Map<String, dynamic> inputs,
    List<AuditFlag> flags,
  ) {
    if (tool != 'monte_carlo') return;
    final dist = inputs['distribution'];
    final fatTail = inputs['useFatTails'];
    if (dist == 'normal' || fatTail == false) {
      flags.add(
        const AuditFlag(
          code: AuditFlagCodes.fatTailUnderstatement,
          severity: AuditSeverity.info,
          message:
              'Gaussian/normal return assumption may understate extreme tail risk.',
          field: 'distribution',
          recommendation: 'Stress-test with Student-t or historical bootstrap.',
        ),
      );
    }
  }

  static void _auditOutputs(
    Map<String, dynamic> outputs,
    List<AuditFlag> flags,
  ) {
    for (final entry in outputs.entries) {
      final v = entry.value;
      if (v is double && (v.isNaN || v.isInfinite)) {
        flags.add(
          AuditFlag(
            code: AuditFlagCodes.nonFiniteOutput,
            severity: AuditSeverity.critical,
            message: 'Output "${entry.key}" is non-finite ($v).',
            field: entry.key,
          ),
        );
      }
    }
    final maxDd = _asDouble(outputs['maxDrawdown']);
    if (maxDd != null && maxDd.abs() > 0.85) {
      flags.add(
        AuditFlag(
          code: AuditFlagCodes.extremeDrawdownOutput,
          severity: AuditSeverity.warning,
          message:
              'Output maxDrawdown (${(maxDd * 100).toStringAsFixed(1)}%) exceeds 85%.',
          field: 'maxDrawdown',
        ),
      );
    }
  }

  static double? _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    return null;
  }
}

import 'dart:math' as math;

import '../models/saved_portfolio.dart';
import '../models/tool_validation.dart';
import 'factor_engine.dart';

part 'factor_xray_models.dart';
part 'factor_xray_regression.dart';
part 'factor_xray_overlap.dart';

// ---------------------------------------------------------------------------
// Public Helpers
// ---------------------------------------------------------------------------

/// Converts a [SavedPortfolio] into normalized decimal weights keyed by
/// uppercase ticker, merging any duplicate ticker rows.
Map<String, double> weightsFromSavedPortfolio(
  SavedPortfolio portfolio, {
  bool normalize = true,
}) {
  final merged = <String, double>{};
  for (final h in portfolio.holdings) {
    final t = h.ticker.trim().toUpperCase();
    if (t.isEmpty) continue;
    final w = h.weightPct / 100.0;
    if (!w.isFinite || w < 0) {
      throw ToolValidationException(
        code: ToolErrorCodes.weightsSumInvalid,
        field: 'holdings.$t',
        message: 'Holding weight must be finite and non-negative.',
      );
    }
    merged[t] = (merged[t] ?? 0.0) + w;
  }
  return _validateAndPrepareWeights(merged, normalize: normalize);
}

/// Builds monthly duration and credit excess-return factor observations from
/// Treasury yield & OAS level series (e.g., FRED `DGS10` + `BAMLC0A0CM` /
/// `BAMLH0A0HYM2`).
///
/// Uses first-order duration + optional convexity approximation:
/// - `duration_t = (y_{t-1} - rf_{t-1}) * dt - D * (y_t - y_{t-1}) + 0.5 * C * (dy)^2`
/// - `credit_t   = s_{t-1} * dt - D_s * (s_t - s_{t-1})`
DurationCreditBuildResult buildDurationCreditFactors(
  List<YieldSpreadObservation> series, {
  double treasuryDurationYears = 7.5,
  double treasuryConvexity = 65.0,
  double spreadDurationYears = 4.0,
  bool useHighYieldSpread = true,
  String source = 'yield_spread_proxy',
}) {
  ToolValidation.requirePositive(
    treasuryDurationYears,
    field: 'treasuryDurationYears',
    code: ToolErrorCodes.invalidBounds,
  );
  ToolValidation.requireNonNegative(
    treasuryConvexity,
    field: 'treasuryConvexity',
    code: ToolErrorCodes.invalidBounds,
  );
  ToolValidation.requirePositive(
    spreadDurationYears,
    field: 'spreadDurationYears',
    code: ToolErrorCodes.invalidBounds,
  );

  if (series.length < 2) {
    return DurationCreditBuildResult(
      observations: const [],
      treasuryDurationYears: treasuryDurationYears,
      treasuryConvexity: treasuryConvexity,
      spreadDurationYears: spreadDurationYears,
      usedHighYieldSpread: useHighYieldSpread,
      source: source,
    );
  }

  final sorted = List<YieldSpreadObservation>.from(series)
    ..sort((a, b) => a.date.compareTo(b.date));

  final out = <DurationCreditObservation>[];
  for (int i = 1; i < sorted.length; i++) {
    final prev = sorted[i - 1];
    final curr = sorted[i];
    final monthDiff = _monthsBetween(prev.date, curr.date);
    if (monthDiff <= 0) continue;
    final dt = monthDiff / 12.0;

    final dy = curr.treasuryYieldDecimal - prev.treasuryYieldDecimal;
    final rfPrev = prev.shortRateDecimal ?? 0.0;
    final durRet = (prev.treasuryYieldDecimal - rfPrev) * dt -
        treasuryDurationYears * dy +
        0.5 * treasuryConvexity * dy * dy;

    final prevSpread = useHighYieldSpread
        ? (prev.hySpreadDecimal ?? prev.igSpreadDecimal)
        : (prev.igSpreadDecimal ?? prev.hySpreadDecimal);
    final currSpread = useHighYieldSpread
        ? (curr.hySpreadDecimal ?? curr.igSpreadDecimal)
        : (curr.igSpreadDecimal ?? curr.hySpreadDecimal);

    double? creditRet;
    if (prevSpread != null && currSpread != null) {
      final ds = currSpread - prevSpread;
      creditRet = prevSpread * dt - spreadDurationYears * ds;
    }

    out.add(DurationCreditObservation(
      date: curr.date,
      duration: durRet.isFinite ? durRet : null,
      credit: (creditRet != null && creditRet.isFinite) ? creditRet : null,
    ));
  }

  return DurationCreditBuildResult(
    observations: out,
    treasuryDurationYears: treasuryDurationYears,
    treasuryConvexity: treasuryConvexity,
    spreadDurationYears: spreadDurationYears,
    usedHighYieldSpread: useHighYieldSpread,
    source: source,
  );
}

// ---------------------------------------------------------------------------
// Combined Entrypoint & Benchmark Comparison
// ---------------------------------------------------------------------------

/// Runs both factor X-ray (Stage 1) and ETF holdings overlap (Stage 2), plus
/// optional active comparison vs [benchmarkWeights].
///
/// Pass precomputed [factorPlan] / [overlapPlan] when sweeping portfolio
/// weights to avoid repeating regression matrix inversions and pairwise scans.
PortfolioXrayResult evaluatePortfolioXray({
  required Map<String, double> weights,
  FactorXrayPlan? factorPlan,
  HoldingsOverlapPlan? overlapPlan,
  Map<String, double>? benchmarkWeights,
  Map<String, FundCharacteristics>? fundCharacteristics,
  bool normalizeWeights = false,
  double duplicateHoldingThreshold = 0.05,
  double concentrationThreshold = 0.10,
}) {
  if (factorPlan == null && overlapPlan == null) {
    throw const ToolValidationException(
      code: ToolErrorCodes.insufficientAssets,
      field: 'plans',
      message: 'Provide at least one of factorPlan or overlapPlan.',
    );
  }

  final factorRes = factorPlan != null
      ? evaluateFactorXrayWeights(
          factorPlan,
          weights,
          normalizeWeights: normalizeWeights,
          fundCharacteristics: fundCharacteristics,
          holdingsPlan: overlapPlan,
        )
      : null;

  final overlapRes = overlapPlan != null
      ? evaluateHoldingsOverlap(
          overlapPlan,
          weights,
          normalizeWeights: normalizeWeights,
          duplicateHoldingThreshold: duplicateHoldingThreshold,
          concentrationThreshold: concentrationThreshold,
        )
      : null;

  ActiveXrayComparison? benchCmp;
  if (benchmarkWeights != null && benchmarkWeights.isNotEmpty) {
    final activeBetas = <XrayFactorKind, double>{};
    if (factorPlan != null && factorRes != null) {
      final bFactor = evaluateFactorXrayWeights(
        factorPlan,
        benchmarkWeights,
        normalizeWeights: normalizeWeights,
      );
      for (final pExp in factorRes.exposures) {
        final bExp = bFactor.exposureFor(pExp.kind);
        if (pExp.availability == FactorAvailability.available &&
            bExp.availability == FactorAvailability.available &&
            pExp.beta != null &&
            bExp.beta != null) {
          activeBetas[pExp.kind] = pExp.beta! - bExp.beta!;
        }
      }
    }

    double? activeShare;
    var isPartial = false;
    if (overlapPlan != null && overlapRes != null) {
      final bOverlap = evaluateHoldingsOverlap(
        overlapPlan,
        benchmarkWeights,
        normalizeWeights: normalizeWeights,
      );
      isPartial = overlapRes.totalDisclosedWeight < 0.95 ||
          bOverlap.totalDisclosedWeight < 0.95;

      final pMap = {
        for (final h in overlapRes.lookThroughHoldings)
          h.canonicalKey: h.effectiveWeight,
      };
      final bMap = {
        for (final h in bOverlap.lookThroughHoldings)
          h.canonicalKey: h.effectiveWeight,
      };
      final allKeys = <String>{...pMap.keys, ...bMap.keys};
      var diffSum = 0.0;
      for (final key in allKeys) {
        diffSum += ((pMap[key] ?? 0.0) - (bMap[key] ?? 0.0)).abs();
      }
      activeShare = (0.5 * diffSum).clamp(0.0, 1.0);
    }

    benchCmp = ActiveXrayComparison(
      activeFactorBetas: activeBetas,
      activeShare: activeShare,
      isPartialCoverage: isPartial,
    );
  }

  final allFlags = <XrayFlag>[
    if (factorRes != null) ...factorRes.flags,
    if (overlapRes != null) ...overlapRes.flags,
  ];

  return PortfolioXrayResult(
    factorResult: factorRes,
    overlapResult: overlapRes,
    benchmarkComparison: benchCmp,
    allFlags: allFlags,
  );
}

// ---------------------------------------------------------------------------
// Internal Helpers
// ---------------------------------------------------------------------------

Map<String, double> _validateAndPrepareWeights(
  Map<String, double> raw, {
  required bool normalize,
}) {
  if (raw.isEmpty) {
    throw const ToolValidationException(
      code: ToolErrorCodes.insufficientAssets,
      field: 'weights',
      message: 'Portfolio weights map must not be empty.',
    );
  }

  final cleaned = <String, double>{};
  var sum = 0.0;
  for (final entry in raw.entries) {
    final t = entry.key.trim().toUpperCase();
    final w = entry.value;
    if (!w.isFinite || w < 0) {
      throw ToolValidationException(
        code: ToolErrorCodes.weightsSumInvalid,
        field: 'weights.$t',
        message: 'Weight for $t must be finite and non-negative (got $w).',
      );
    }
    cleaned[t] = (cleaned[t] ?? 0.0) + w;
    sum += w;
  }

  if (normalize) {
    if (sum <= 1e-12) {
      throw const ToolValidationException(
        code: ToolErrorCodes.weightsSumInvalid,
        field: 'weights',
        message: 'Weights sum to 0; cannot normalize.',
      );
    }
    return {for (final e in cleaned.entries) e.key: e.value / sum};
  }

  ToolValidation.validateWeightsSum(
    cleaned.values.toList(),
    field: 'weights',
  );
  return cleaned;
}

List<List<double>> _symmetricCrossProduct(List<List<double>> mat, int rows, int cols) {
  final out = List.generate(cols, (_) => List<double>.filled(cols, 0.0));
  for (int i = 0; i < cols; i++) {
    for (int j = i; j < cols; j++) {
      var acc = 0.0;
      for (int r = 0; r < rows; r++) {
        acc += mat[r][i] * mat[r][j];
      }
      out[i][j] = acc;
      out[j][i] = acc;
    }
  }
  return out;
}

double _quadForm(List<List<double>> mat, List<double> v) {
  final n = v.length;
  var acc = 0.0;
  for (int i = 0; i < n; i++) {
    final vi = v[i];
    if (vi == 0.0) continue;
    var rowDot = 0.0;
    for (int j = 0; j < n; j++) {
      rowDot += mat[i][j] * v[j];
    }
    acc += vi * rowDot;
  }
  return acc;
}

double _annualizeMonthlyAlpha(double alphaMonthly) {
  return alphaMonthly.abs() > 0.5
      ? alphaMonthly * 12.0
      : (math.pow(math.max(1e-4, 1.0 + alphaMonthly), 12).toDouble() - 1.0);
}

String _classifyTilt(XrayFactorKind kind, double beta) {
  switch (kind) {
    case XrayFactorKind.market:
      if (beta < 0.70) return 'Defensive';
      if (beta < 0.90) return 'Low Beta';
      if (beta <= 1.10) return 'Market-Like';
      if (beta <= 1.30) return 'High Beta';
      return 'Aggressive';
    case XrayFactorKind.size:
      return _signedTilt(beta, 'Small-Cap', 'Large-Cap', 0.10, 0.30);
    case XrayFactorKind.value:
      return _signedTilt(beta, 'Value', 'Growth', 0.10, 0.30);
    case XrayFactorKind.quality:
      return _signedTilt(beta, 'High Quality', 'Low Profitability', 0.10, 0.30);
    case XrayFactorKind.investment:
      return _signedTilt(beta, 'Conservative Inv.', 'Aggressive Inv.', 0.10, 0.30);
    case XrayFactorKind.momentum:
      return _signedTilt(beta, 'Momentum', 'Contrarian', 0.10, 0.30);
    case XrayFactorKind.duration:
      return _signedTilt(beta, 'Long Duration', 'Short-Rate Sensitive', 0.10, 0.35);
    case XrayFactorKind.credit:
      return _signedTilt(beta, 'Credit-Heavy', 'Flight-to-Quality', 0.10, 0.35);
  }
}

String _signedTilt(
  double beta,
  String posLabel,
  String negLabel,
  double moderateThreshold,
  double strongThreshold,
) {
  final mag = beta.abs();
  if (mag < moderateThreshold) return 'Neutral';
  final strength = mag >= strongThreshold ? 'Strong' : 'Moderate';
  return beta > 0 ? '$strength $posLabel' : '$strength $negLabel';
}

HoldingsCharacteristicSummary? _computeCharacteristicsSummary(
  Map<String, double> normW, {
  Map<String, FundCharacteristics>? fundCharacteristics,
  HoldingsOverlapPlan? holdingsPlan,
  double? durationBeta,
  double? durationProxyYears,
  required List<XrayFlag> flags,
}) {
  if (fundCharacteristics == null && holdingsPlan == null) return null;

  final upperChars = <String, FundCharacteristics>{
    if (fundCharacteristics != null)
      for (final e in fundCharacteristics.entries)
        e.key.trim().toUpperCase(): e.value,
  };

  var durNum = 0.0;
  var durCov = 0.0;
  var sprNum = 0.0;
  var sprCov = 0.0;
  var hyNum = 0.0;
  var hyCov = 0.0;

  for (final e in normW.entries) {
    final ft = e.key;
    final w = e.value;
    if (w <= 0) continue;
    final fc = upperChars[ft];
    final dur = fc?.modifiedDurationYears ?? holdingsPlan?._impliedDurationByFund[ft];
    if (dur != null && dur.isFinite) {
      durNum += w * dur;
      durCov += w;
    }
    final spr = fc?.creditSpreadBps ?? holdingsPlan?._impliedSpreadBpsByFund[ft];
    if (spr != null && spr.isFinite) {
      sprNum += w * spr;
      sprCov += w;
    }
    if (fc?.highYieldWeight != null && fc!.highYieldWeight!.isFinite) {
      hyNum += w * fc.highYieldWeight!;
      hyCov += w;
    }
  }

  if (durCov <= 1e-12 && sprCov <= 1e-12 && hyCov <= 1e-12) return null;

  final wDur = durCov > 1e-12 ? durNum / durCov : null;
  final wSpr = sprCov > 1e-12 ? sprNum / sprCov : null;
  final wHy = hyCov > 1e-12 ? hyNum / hyCov : null;

  double? impliedDur;
  var hasDurDiv = false;
  if (wDur != null && durationBeta != null && durationProxyYears != null) {
    impliedDur = durationBeta * durationProxyYears;
    final diff = (impliedDur - wDur).abs();
    final tol = math.max(1.5, 0.35 * math.max(impliedDur.abs(), wDur.abs()));
    if (diff > tol) {
      hasDurDiv = true;
      flags.add(XrayFlag(
        code: OverlapFlagCode.holdingsReturnDivergence,
        severity: 'warning',
        value: diff,
        message:
            'Holdings duration (${wDur.toStringAsFixed(1)} yr) diverges from return-implied duration (${impliedDur.toStringAsFixed(1)} yr).',
      ));
    }
  }

  return HoldingsCharacteristicSummary(
    weightedModifiedDurationYears: wDur,
    durationCoverageWeight: durCov,
    weightedCreditSpreadBps: wSpr,
    creditSpreadCoverageWeight: sprCov,
    weightedHighYieldFraction: wHy,
    impliedDurationYearsFromBeta: impliedDur,
    hasDurationDivergence: hasDurDiv,
  );
}

String? _cleanId(String? raw) {
  if (raw == null) return null;
  final cleaned = raw.trim().toUpperCase();
  return cleaned.isEmpty ? null : cleaned;
}

int _monthsBetween(String startDate, String endDate) {
  final s = startDate.split('-');
  final e = endDate.split('-');
  if (s.length < 2 || e.length < 2) return 0;
  final sy = int.tryParse(s[0]);
  final sm = int.tryParse(s[1]);
  final ey = int.tryParse(e[0]);
  final em = int.tryParse(e[1]);
  if (sy == null || sm == null || ey == null || em == null) return 0;
  return (ey - sy) * 12 + (em - sm);
}

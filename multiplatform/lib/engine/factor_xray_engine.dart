import 'dart:math' as math;

import '../models/saved_portfolio.dart';
import '../models/tool_validation.dart';
import 'factor_engine.dart';

/// Canonical factor dimensions supported by the portfolio X-ray engine.
enum XrayFactorKind {
  market('mkt_rf', 'MKT', 'Market'),
  size('smb', 'SMB', 'Size'),
  value('hml', 'HML', 'Value'),
  quality('rmw', 'RMW', 'Quality'),
  investment('cma', 'CMA', 'Investment'),
  momentum('mom', 'MOM', 'Momentum'),
  duration('duration', 'DUR', 'Duration'),
  credit('credit', 'CRD', 'Credit');

  final String key;
  final String symbol;
  final String label;

  const XrayFactorKind(this.key, this.symbol, this.label);

  static XrayFactorKind? fromKey(String key) {
    final normalized = key.trim().toLowerCase();
    for (final k in values) {
      if (k.key == normalized) return k;
    }
    return null;
  }
}

/// Whether a factor dimension was measured via return regression or missing.
enum FactorAvailability {
  available,
  unavailable,
}

/// Reason an optional factor could not be included in regression.
enum FactorUnavailableReason {
  noSeries('No factor return series provided'),
  insufficientOverlap('Insufficient overlapping dates with fund returns'),
  constantFactor('Factor series has zero variance over the common window');

  final String description;

  const FactorUnavailableReason(this.description);
}

/// Qualitative severity band for pairwise fund overlap.
enum OverlapSeverity {
  low('Low'),
  moderate('Moderate'),
  high('High'),
  redundant('Redundant');

  final String label;

  const OverlapSeverity(this.label);

  static OverlapSeverity fromWeightedOverlap(double overlap) {
    if (overlap >= 0.60) return OverlapSeverity.redundant;
    if (overlap >= 0.35) return OverlapSeverity.high;
    if (overlap >= 0.15) return OverlapSeverity.moderate;
    return OverlapSeverity.low;
  }
}

/// Machine-readable diagnostic flag codes emitted by the overlap & X-ray engine.
enum OverlapFlagCode {
  redundantFundPair,
  highOverlapPair,
  duplicateHolding,
  hiddenConcentration,
  partialDisclosure,
  missingHoldings,
  grossExposureOver100,
  shortCommonWindow,
  holdingsReturnDivergence,
  factorUnavailable,
}

/// Structured warning or actionable finding produced by the X-ray engine.
class XrayFlag {
  final OverlapFlagCode code;
  final String severity; // 'info' | 'warning' | 'critical'
  final String message;
  final List<String> tickers;
  final double? value;

  const XrayFlag({
    required this.code,
    required this.severity,
    required this.message,
    this.tickers = const [],
    this.value,
  });
}

/// Optional monthly duration & credit factor excess return observation.
class DurationCreditObservation {
  /// Date key matching `FactorObservation.date` (typically `YYYY-MM`).
  final String date;

  /// Long-Treasury excess return minus short rate (decimal per month).
  final double? duration;

  /// Credit spread excess return minus duration-matched Treasury (decimal per month).
  final double? credit;

  const DurationCreditObservation({
    required this.date,
    this.duration,
    this.credit,
  });
}

/// Yield/OAS level observation used by [buildDurationCreditFactors].
class YieldSpreadObservation {
  final String date;

  /// Benchmark Treasury yield in decimal (e.g., `0.042` = 4.2%).
  final double treasuryYieldDecimal;

  /// Optional short-term risk-free rate in decimal (defaults to `0.0` if omitted).
  final double? shortRateDecimal;

  /// Optional investment-grade OAS in decimal (e.g., `0.011` = 110 bps).
  final double? igSpreadDecimal;

  /// Optional high-yield OAS in decimal (e.g., `0.035` = 350 bps).
  final double? hySpreadDecimal;

  const YieldSpreadObservation({
    required this.date,
    required this.treasuryYieldDecimal,
    this.shortRateDecimal,
    this.igSpreadDecimal,
    this.hySpreadDecimal,
  });
}

/// Output of [buildDurationCreditFactors], carrying proxy-duration metadata
/// so holdings-weighted duration/credit checks stay unit-consistent.
class DurationCreditBuildResult {
  final List<DurationCreditObservation> observations;
  final double treasuryDurationYears;
  final double treasuryConvexity;
  final double spreadDurationYears;
  final bool usedHighYieldSpread;
  final String source;

  const DurationCreditBuildResult({
    required this.observations,
    required this.treasuryDurationYears,
    required this.treasuryConvexity,
    required this.spreadDurationYears,
    required this.usedHighYieldSpread,
    required this.source,
  });
}

/// Optional holdings-level fixed-income characteristics supplied per fund.
class FundCharacteristics {
  final double? modifiedDurationYears;
  final double? creditSpreadBps;
  final double? highYieldWeight;
  final double? investmentGradeWeight;

  const FundCharacteristics({
    this.modifiedDurationYears,
    this.creditSpreadBps,
    this.highYieldWeight,
    this.investmentGradeWeight,
  });
}

/// Stage-1 per-fund factor regression summary stored inside [FactorXrayPlan].
class FundFactorSummary {
  final String ticker;
  final String name;
  final int originalMonths;
  final int commonMonths;
  final double alphaMonthly;
  final double alphaAnnualized;
  final double rSquared;
  final double residualStdErr;
  final Map<XrayFactorKind, double> betas;

  const FundFactorSummary({
    required this.ticker,
    required this.name,
    required this.originalMonths,
    required this.commonMonths,
    required this.alphaMonthly,
    required this.alphaAnnualized,
    required this.rSquared,
    required this.residualStdErr,
    required this.betas,
  });
}

/// Stage-1 cached, weight-independent factor X-ray plan.
///
/// Exploits exact OLS linearity on a shared aligned date window:
/// - `beta_p = sum_i w_i * beta_i`
/// - `alpha_p = sum_i w_i * alpha_i`
/// - `e_p = E * w`, so `RSS_p = w^T (E^T E) w` and `TSS_p = w^T C_y w`
///
/// Re-evaluating any portfolio weight vector via [evaluateFactorXrayWeights]
/// takes `O(M*K + K^2 + M^2)` with zero matrix inversions and zero time-series
/// loops.
class FactorXrayPlan {
  final List<String> tickers;
  final Map<String, int> tickerToIndex;
  final List<XrayFactorKind> activeFactors;
  final Map<XrayFactorKind, FactorUnavailableReason> unavailableFactors;
  final Map<String, FactorDefinition> definitions;
  final int sampleMonths;
  final int degreesOfFreedom;
  final String startDate;
  final String endDate;
  final List<FundFactorSummary> fundSummaries;

  /// Optional metadata from [buildDurationCreditFactors] for unit-consistent
  /// holdings-vs-return cross-checks.
  final double? durationProxyYears;
  final double? creditSpreadDurationYears;

  /// Flag emitted when common-window alignment drops history or yields a short sample.
  final List<XrayFlag> planFlags;

  // Cached regression cross-products (all private to avoid accidental mutation).
  final List<double> _alphaMonthlyByFund; // M
  final List<List<double>> _betasByFund; // M x K
  final List<List<double>> _xtxInv; // (K+1) x (K+1)
  final List<List<double>> _ete; // M x M = E^T E
  final List<List<double>> _centeredYty; // M x M = (Y - mean(Y))^T (Y - mean(Y))
  final List<List<double>> _factorCov; // K x K sample covariance (denom T - 1)
  final List<double> _factorMeanMonthly; // K

  const FactorXrayPlan._({
    required this.tickers,
    required this.tickerToIndex,
    required this.activeFactors,
    required this.unavailableFactors,
    required this.definitions,
    required this.sampleMonths,
    required this.degreesOfFreedom,
    required this.startDate,
    required this.endDate,
    required this.fundSummaries,
    required this.durationProxyYears,
    required this.creditSpreadDurationYears,
    required this.planFlags,
    required this._alphaMonthlyByFund,
    required this._betasByFund,
    required this._xtxInv,
    required this._ete,
    required this._centeredYty,
    required this._factorCov,
    required this._factorMeanMonthly,
  });
}

/// Detailed factor loading & qualitative tilt output for one factor dimension.
class FactorExposureDetail {
  final XrayFactorKind kind;
  final String key;
  final String symbol;
  final String name;
  final FactorAvailability availability;
  final FactorUnavailableReason? unavailableReason;
  final double? beta;
  final double? stdError;
  final double? tStat;
  final double? pVal;
  final String stars;
  final bool isStatisticallySignificant;
  final String tiltLabel;

  /// Annualized factor mean return over the aligned window (decimal).
  final double? annualizedFactorReturn;

  /// Annualized return contribution (`beta * annualizedFactorReturn`).
  final double? annualizedReturnContribution;

  /// Euler variance contribution (`beta_j * (Sigma_f * beta)_j`), monthly units.
  final double? varianceContribution;

  /// Share of total portfolio excess-return variance (`[-inf, +inf]`, hedging can be < 0).
  /// Sum across all active factors plus `idiosyncraticVarianceShare` equals `1.0`.
  final double? varianceShare;

  const FactorExposureDetail({
    required this.kind,
    required this.key,
    required this.symbol,
    required this.name,
    required this.availability,
    this.unavailableReason,
    this.beta,
    this.stdError,
    this.tStat,
    this.pVal,
    this.stars = '',
    this.isStatisticallySignificant = false,
    required this.tiltLabel,
    this.annualizedFactorReturn,
    this.annualizedReturnContribution,
    this.varianceContribution,
    this.varianceShare,
  });
}

/// Portfolio-level fixed-income characteristics summary from holdings metadata
/// compared against return-based factor betas when proxy metadata is supplied.
class HoldingsCharacteristicSummary {
  final double? weightedModifiedDurationYears;
  final double durationCoverageWeight;
  final double? weightedCreditSpreadBps;
  final double creditSpreadCoverageWeight;
  final double? weightedHighYieldFraction;
  final double? impliedDurationYearsFromBeta;
  final bool hasDurationDivergence;

  const HoldingsCharacteristicSummary({
    this.weightedModifiedDurationYears,
    required this.durationCoverageWeight,
    this.weightedCreditSpreadBps,
    required this.creditSpreadCoverageWeight,
    this.weightedHighYieldFraction,
    this.impliedDurationYearsFromBeta,
    this.hasDurationDivergence = false,
  });
}

/// Portfolio factor decomposition returned by [evaluateFactorXrayWeights].
class FactorXrayResult {
  final Map<String, double> normalizedWeights;
  final int sampleMonths;
  final int degreesOfFreedom;
  final String startDate;
  final String endDate;
  final double alphaMonthly;
  final double alphaAnnualized;
  final double alphaStdError;
  final double alphaTStat;
  final double alphaPVal;
  final String alphaStars;
  final double rSquared;
  final double adjRSquared;
  final double fStat;
  final double residualStdErr;
  final double annualizedResidualStdErr;
  final double totalExcessVarianceMonthly;
  final double annualizedExcessVol;
  final double factorVarianceMonthly;
  final double idiosyncraticVarianceMonthly;
  final double factorVarianceShare;
  final double idiosyncraticVarianceShare;
  final List<FactorExposureDetail> exposures;
  final HoldingsCharacteristicSummary? characteristics;
  final List<XrayFlag> flags;

  const FactorXrayResult({
    required this.normalizedWeights,
    required this.sampleMonths,
    required this.degreesOfFreedom,
    required this.startDate,
    required this.endDate,
    required this.alphaMonthly,
    required this.alphaAnnualized,
    required this.alphaStdError,
    required this.alphaTStat,
    required this.alphaPVal,
    required this.alphaStars,
    required this.rSquared,
    required this.adjRSquared,
    required this.fStat,
    required this.residualStdErr,
    required this.annualizedResidualStdErr,
    required this.totalExcessVarianceMonthly,
    required this.annualizedExcessVol,
    required this.factorVarianceMonthly,
    required this.idiosyncraticVarianceMonthly,
    required this.factorVarianceShare,
    required this.idiosyncraticVarianceShare,
    required this.exposures,
    this.characteristics,
    this.flags = const [],
  });

  /// Convenience lookup by [XrayFactorKind].
  FactorExposureDetail exposureFor(XrayFactorKind kind) =>
      exposures.firstWhere((e) => e.kind == kind);
}

/// Single constituent line item inside an ETF / mutual fund profile.
class FundConstituent {
  final String ticker;
  final String name;

  /// Weight inside the fund in decimal form (e.g., `0.068` = 6.8%).
  final double weight;
  final String? cusip;
  final String? isin;
  final String? sector;
  final String? assetClass;
  final double? modifiedDurationYears;
  final double? creditSpreadBps;

  const FundConstituent({
    required this.ticker,
    this.name = '',
    required this.weight,
    this.cusip,
    this.isin,
    this.sector,
    this.assetClass,
    this.modifiedDurationYears,
    this.creditSpreadBps,
  });
}

/// Holdings disclosure snapshot for a single ETF / fund.
class FundHoldingsProfile {
  final String fundTicker;
  final List<FundConstituent> holdings;
  final String? asOfDate;
  final String? source;

  const FundHoldingsProfile({
    required this.fundTicker,
    required this.holdings,
    this.asOfDate,
    this.source,
  });

  double get totalDisclosedWeight =>
      holdings.fold<double>(0.0, (sum, h) => sum + h.weight);
}

/// Disclosure coverage status for one fund inside [HoldingsOverlapPlan].
class FundCoverageInfo {
  final String fundTicker;
  final int holdingCount;
  final double disclosedWeight;
  final double missingWeight;
  final bool isMissingProfile;
  final bool isPartialDisclosure;
  final bool isGrossExposureOver100;
  final String? asOfDate;
  final String? source;

  const FundCoverageInfo({
    required this.fundTicker,
    required this.holdingCount,
    required this.disclosedWeight,
    required this.missingWeight,
    required this.isMissingProfile,
    required this.isPartialDisclosure,
    required this.isGrossExposureOver100,
    this.asOfDate,
    this.source,
  });
}

/// Shared underlying holding inside a fund pair comparison.
class SharedHoldingItem {
  final String canonicalKey;
  final String ticker;
  final String name;
  final double weightInA;
  final double weightInB;
  final double overlapWeight;

  const SharedHoldingItem({
    required this.canonicalKey,
    required this.ticker,
    required this.name,
    required this.weightInA,
    required this.weightInB,
    required this.overlapWeight,
  });
}

/// Pairwise overlap summary between two funds (weight-independent metrics plus
/// optional portfolio-level duplicate weight when evaluated with weights).
class FundPairOverlap {
  final String fundA;
  final String fundB;

  /// Institutional weighted overlap `sum_h min(w_{A,h}, w_{B,h})` in `[0, 1]`.
  final double weightedOverlap;

  /// Count overlap `|H_A ∩ H_B| / |H_A ∪ H_B|` in `[0, 1]`.
  final double jaccardOverlap;
  final int sharedCount;
  final int unionCount;
  final OverlapSeverity severity;
  final List<SharedHoldingItem> topSharedHoldings;

  /// Effective duplicate fraction of the total portfolio:
  /// `sum_h min(W_A * w_{A,h}, W_B * w_{B,h})`.
  final double effectivePortfolioOverlap;

  const FundPairOverlap({
    required this.fundA,
    required this.fundB,
    required this.weightedOverlap,
    required this.jaccardOverlap,
    required this.sharedCount,
    required this.unionCount,
    required this.severity,
    required this.topSharedHoldings,
    this.effectivePortfolioOverlap = 0.0,
  });

  FundPairOverlap withEffectivePortfolioOverlap(double value) {
    return FundPairOverlap(
      fundA: fundA,
      fundB: fundB,
      weightedOverlap: weightedOverlap,
      jaccardOverlap: jaccardOverlap,
      sharedCount: sharedCount,
      unionCount: unionCount,
      severity: severity,
      topSharedHoldings: topSharedHoldings,
      effectivePortfolioOverlap: value,
    );
  }
}

/// Merged look-through security exposure across the entire portfolio.
class LookThroughHolding {
  final String canonicalKey;
  final String ticker;
  final String name;
  final double effectiveWeight;
  final Map<String, double> fundContributions;
  final int fundCount;
  final bool isDuplicate;
  final bool isExpanded;
  final String? sector;
  final String? assetClass;

  const LookThroughHolding({
    required this.canonicalKey,
    required this.ticker,
    required this.name,
    required this.effectiveWeight,
    required this.fundContributions,
    required this.fundCount,
    required this.isDuplicate,
    required this.isExpanded,
    this.sector,
    this.assetClass,
  });
}

class _NormalizedConstituent {
  final String canonicalKey;
  final String ticker;
  final String name;
  final double weight;
  final String? sector;
  final String? assetClass;
  final double? modifiedDurationYears;
  final double? creditSpreadBps;

  const _NormalizedConstituent({
    required this.canonicalKey,
    required this.ticker,
    required this.name,
    required this.weight,
    this.sector,
    this.assetClass,
    this.modifiedDurationYears,
    this.creditSpreadBps,
  });
}

/// Stage-2 cached, weight-independent ETF / fund overlap plan.
///
/// Precomputes canonical ID matching (via ISIN / CUSIP / alias links),
/// per-fund coverage, and the symmetric pairwise overlap matrix once so
/// allocation slider changes only run the `O(constituent lines)` look-through
/// aggregation.
class HoldingsOverlapPlan {
  final List<String> fundTickers;
  final Map<String, FundCoverageInfo> coverageByFund;
  final List<List<double>> pairwiseOverlapMatrix;
  final List<FundPairOverlap> pairwiseOverlaps;
  final Map<String, Map<String, _NormalizedConstituent>> _holdingsByFund;
  final Map<String, double> _impliedDurationByFund;
  final Map<String, double> _impliedSpreadBpsByFund;

  const HoldingsOverlapPlan._({
    required this.fundTickers,
    required this.coverageByFund,
    required this.pairwiseOverlapMatrix,
    required this.pairwiseOverlaps,
    required this._holdingsByFund,
    required this._impliedDurationByFund,
    required this._impliedSpreadBpsByFund,
  });
}

/// Portfolio look-through holdings and duplicate-exposure analysis.
class HoldingsOverlapResult {
  final Map<String, double> normalizedWeights;
  final int nominalFundCount;
  final int totalDisclosedHoldingsCount;
  final double totalDisclosedWeight;
  final double totalUndisclosedWeight;
  final double duplicateExposureWeight;

  /// Duplicate exposure divided by total disclosed weight (`[0, 1]`).
  final double duplicateExposureRatio;

  /// Herfindahl-Hirschman Index computed on the renormalized disclosed sleeve.
  final double disclosedHhi;

  /// Effective number of holdings (`1 / disclosedHhi`) on the disclosed sleeve.
  final double disclosedEffectiveHoldings;
  final List<LookThroughHolding> lookThroughHoldings;
  final List<FundPairOverlap> topOverlappingPairs;
  final List<List<double>> pairwiseOverlapMatrix;
  final List<String> matrixFundTickers;
  final Map<String, FundCoverageInfo> coverageByFund;
  final Map<String, double> sectorWeights;
  final Map<String, double> assetClassWeights;
  final List<XrayFlag> flags;

  const HoldingsOverlapResult({
    required this.normalizedWeights,
    required this.nominalFundCount,
    required this.totalDisclosedHoldingsCount,
    required this.totalDisclosedWeight,
    required this.totalUndisclosedWeight,
    required this.duplicateExposureWeight,
    required this.duplicateExposureRatio,
    required this.disclosedHhi,
    required this.disclosedEffectiveHoldings,
    required this.lookThroughHoldings,
    required this.topOverlappingPairs,
    required this.pairwiseOverlapMatrix,
    required this.matrixFundTickers,
    required this.coverageByFund,
    required this.sectorWeights,
    required this.assetClassWeights,
    required this.flags,
  });
}

/// Active comparison between portfolio and benchmark X-ray outputs.
class ActiveXrayComparison {
  final Map<XrayFactorKind, double> activeFactorBetas;

  /// Look-through Active Share `0.5 * sum_h |w_{p,h} - w_{b,h}|` in `[0, 1]`.
  final double? activeShare;
  final bool isPartialCoverage;

  const ActiveXrayComparison({
    required this.activeFactorBetas,
    this.activeShare,
    this.isPartialCoverage = false,
  });
}

/// Combined factor X-ray + ETF overlap + optional benchmark comparison output.
class PortfolioXrayResult {
  final FactorXrayResult? factorResult;
  final HoldingsOverlapResult? overlapResult;
  final ActiveXrayComparison? benchmarkComparison;
  final List<XrayFlag> allFlags;

  const PortfolioXrayResult({
    this.factorResult,
    this.overlapResult,
    this.benchmarkComparison,
    required this.allFlags,
  });
}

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
// Stage 1: Cached Factor Regression Plan & Fast Weight Evaluator
// ---------------------------------------------------------------------------

/// Builds the weight-independent Stage-1 [FactorXrayPlan] across [funds] on
/// their shared aligned date window.
///
/// Optional [durationCreditSeries] enables `duration` and `credit` factors. If
/// omitted or lacking usable overlap, those factors are recorded in
/// [FactorXrayPlan.unavailableFactors] rather than filled with zeros.
FactorXrayPlan prepareFactorXrayPlan({
  required List<FactorFund> funds,
  required List<FactorObservation> factorSeries,
  List<DurationCreditObservation>? durationCreditSeries,
  double? durationProxyYears,
  double? creditSpreadDurationYears,
  bool includeInvestmentFactor = true,
  String? startDate,
  String? endDate,
  Map<String, FactorDefinition> definitions = const {},
}) {
  ToolValidation.validateDateRange(startDate, endDate);
  if (funds.isEmpty) {
    throw const ToolValidationException(
      code: ToolErrorCodes.insufficientAssets,
      field: 'funds',
      message: 'At least one fund is required for factor X-ray.',
    );
  }
  if (factorSeries.isEmpty) {
    throw const ToolValidationException(
      code: ToolErrorCodes.insufficientObservations,
      field: 'factorSeries',
      message: 'Factor return series must not be empty.',
    );
  }

  final seenTickers = <String>{};
  final tickers = <String>[];
  final fundRetMaps = <Map<String, double>>[];
  final originalCounts = <int>[];
  for (final f in funds) {
    final t = f.ticker.trim().toUpperCase();
    if (t.isEmpty) {
      throw const ToolValidationException(
        code: ToolErrorCodes.insufficientAssets,
        field: 'funds.ticker',
        message: 'Fund ticker must not be empty.',
      );
    }
    if (!seenTickers.add(t)) {
      throw ToolValidationException(
        code: ToolErrorCodes.invalidBounds,
        field: 'funds.$t',
        message: 'Duplicate fund ticker "$t" in prepareFactorXrayPlan.',
      );
    }
    tickers.add(t);
    fundRetMaps.add({for (final pt in f.returns) pt.date: pt.ret});
    originalCounts.add(f.returns.length);
  }

  final ffMap = <String, FactorObservation>{
    for (final f in factorSeries)
      if ((startDate == null || f.date.compareTo(startDate) >= 0) &&
          (endDate == null || f.date.compareTo(endDate) <= 0))
        f.date: f,
  };

  final dcMap = <String, DurationCreditObservation>{};
  bool hasAnyDuration = false;
  bool hasAnyCredit = false;
  if (durationCreditSeries != null) {
    for (final obs in durationCreditSeries) {
      if (startDate != null && obs.date.compareTo(startDate) < 0) continue;
      if (endDate != null && obs.date.compareTo(endDate) > 0) continue;
      dcMap[obs.date] = obs;
      if (obs.duration != null && obs.duration!.isFinite) hasAnyDuration = true;
      if (obs.credit != null && obs.credit!.isFinite) hasAnyCredit = true;
    }
  }

  final unavailable = <XrayFactorKind, FactorUnavailableReason>{};
  if (!hasAnyDuration) {
    unavailable[XrayFactorKind.duration] = FactorUnavailableReason.noSeries;
  }
  if (!hasAnyCredit) {
    unavailable[XrayFactorKind.credit] = FactorUnavailableReason.noSeries;
  }

  final candidateFactors = <XrayFactorKind>[
    XrayFactorKind.market,
    XrayFactorKind.size,
    XrayFactorKind.value,
    XrayFactorKind.quality,
    if (includeInvestmentFactor) XrayFactorKind.investment,
    XrayFactorKind.momentum,
  ];

  // Common dates shared by all funds and the Fama-French series.
  var baseDates = ffMap.keys
      .where((d) => fundRetMaps.every((m) => m.containsKey(d)))
      .toList()
    ..sort();

  // Include duration / credit only when non-null overlap preserves a valid sample.
  final activeFactors = List<XrayFactorKind>.from(candidateFactors);
  if (hasAnyDuration || hasAnyCredit) {
    final withBoth = (hasAnyDuration && hasAnyCredit)
        ? baseDates
            .where((d) =>
                dcMap[d]?.duration != null &&
                dcMap[d]!.duration!.isFinite &&
                dcMap[d]?.credit != null &&
                dcMap[d]!.credit!.isFinite)
            .toList()
        : null;

    if (withBoth != null && withBoth.length > candidateFactors.length + 4) {
      activeFactors
        ..add(XrayFactorKind.duration)
        ..add(XrayFactorKind.credit);
      baseDates = withBoth;
    } else {
      if (hasAnyDuration) {
        final withDur = baseDates
            .where((d) => dcMap[d]?.duration != null && dcMap[d]!.duration!.isFinite)
            .toList();
        if (withDur.length > activeFactors.length + 3) {
          activeFactors.add(XrayFactorKind.duration);
          baseDates = withDur;
        } else {
          unavailable[XrayFactorKind.duration] =
              FactorUnavailableReason.insufficientOverlap;
        }
      }
      if (hasAnyCredit) {
        final withCred = baseDates
            .where((d) => dcMap[d]?.credit != null && dcMap[d]!.credit!.isFinite)
            .toList();
        if (withCred.length > activeFactors.length + 3) {
          activeFactors.add(XrayFactorKind.credit);
          baseDates = withCred;
        } else {
          unavailable[XrayFactorKind.credit] =
              FactorUnavailableReason.insufficientOverlap;
        }
      }
    }
  }

  // Drop any factor that is strictly constant over the aligned window so
  // (X^T X) never blows up unnecessarily (e.g., flat credit spread).
  double factorValueAt(XrayFactorKind kind, String date) {
    switch (kind) {
      case XrayFactorKind.duration:
        return dcMap[date]!.duration!;
      case XrayFactorKind.credit:
        return dcMap[date]!.credit!;
      default:
        return ffMap[date]!.valueFor(kind.key);
    }
  }

  final finalFactors = <XrayFactorKind>[];
  for (final fk in activeFactors) {
    if (baseDates.isEmpty) break;
    final firstVal = factorValueAt(fk, baseDates.first);
    var varianceAccum = 0.0;
    for (final d in baseDates) {
      final diff = factorValueAt(fk, d) - firstVal;
      varianceAccum += diff * diff;
    }
    if (varianceAccum <= 1e-18) {
      unavailable[fk] = FactorUnavailableReason.constantFactor;
    } else {
      finalFactors.add(fk);
    }
  }

  final t = baseDates.length;
  final m = funds.length;
  final k = finalFactors.length;
  if (t <= k + 2) {
    throw ToolValidationException(
      code: ToolErrorCodes.insufficientObservations,
      field: 'funds',
      message:
          'Need > ${k + 2} overlapping months across funds and factors (found $t).',
    );
  }

  // Build X (T x (K+1)) and Y (T x M excess returns).
  final x = List.generate(t, (_) => List<double>.filled(k + 1, 0.0));
  final y = List.generate(t, (_) => List<double>.filled(m, 0.0));
  final fCols = List.generate(k, (_) => List<double>.filled(t, 0.0));
  final meanY = List<double>.filled(m, 0.0);

  for (int row = 0; row < t; row++) {
    final d = baseDates[row];
    final ff = ffMap[d]!;
    x[row][0] = 1.0;
    for (int j = 0; j < k; j++) {
      final v = factorValueAt(finalFactors[j], d);
      x[row][j + 1] = v;
      fCols[j][row] = v;
    }
    for (int i = 0; i < m; i++) {
      final ex = fundRetMaps[i][d]! - ff.rf;
      y[row][i] = ex;
      meanY[i] += ex;
    }
  }
  for (int i = 0; i < m; i++) {
    meanY[i] /= t;
  }

  final xt = matrixTranspose(x);
  final xtx = matrixMultiply(xt, x);
  late final List<List<double>> xtxInv;
  try {
    xtxInv = invertMatrix(xtx);
  } on StateError catch (e) {
    throw ToolValidationException(
      code: ToolErrorCodes.negativeVariance,
      field: 'factorSeries',
      message: 'Factor matrix is collinear or near-singular: ${e.message}',
    );
  }
  final xty = matrixMultiply(xt, y);
  final betaMat = matrixMultiply(xtxInv, xty); // (K+1) x M

  final alphaMonthlyByFund = List<double>.generate(m, (i) => betaMat[0][i]);
  final betasByFund = List.generate(
    m,
    (i) => List<double>.generate(k, (j) => betaMat[j + 1][i]),
  );

  // Residuals E = Y - X * B (T x M) and cross-products E^T E and C_y.
  final residuals = List.generate(t, (_) => List<double>.filled(m, 0.0));
  final centeredY = List.generate(t, (_) => List<double>.filled(m, 0.0));
  for (int row = 0; row < t; row++) {
    for (int i = 0; i < m; i++) {
      var yHat = betaMat[0][i];
      for (int j = 0; j < k; j++) {
        yHat += betaMat[j + 1][i] * x[row][j + 1];
      }
      residuals[row][i] = y[row][i] - yHat;
      centeredY[row][i] = y[row][i] - meanY[i];
    }
  }

  final ete = _symmetricCrossProduct(residuals, t, m);
  final centeredYty = _symmetricCrossProduct(centeredY, t, m);

  // Factor monthly means & sample covariance matrix Sigma_f (denom T - 1).
  final factorMeans = List<double>.filled(k, 0.0);
  for (int j = 0; j < k; j++) {
    factorMeans[j] = fCols[j].reduce((a, b) => a + b) / t;
  }
  final factorCov = List.generate(k, (_) => List<double>.filled(k, 0.0));
  final covDenom = math.max(1, t - 1);
  for (int j = 0; j < k; j++) {
    for (int l = j; l < k; l++) {
      var acc = 0.0;
      for (int row = 0; row < t; row++) {
        acc += (fCols[j][row] - factorMeans[j]) * (fCols[l][row] - factorMeans[l]);
      }
      final c = acc / covDenom;
      factorCov[j][l] = c;
      factorCov[l][j] = c;
    }
  }

  final df = t - k - 1;
  final fundSummaries = <FundFactorSummary>[];
  final planFlags = <XrayFlag>[];
  for (int i = 0; i < m; i++) {
    final rss = ete[i][i];
    final tss = centeredYty[i][i];
    final r2 = tss > 0 ? math.max(0.0, 1.0 - rss / tss) : 0.0;
    final rse = math.sqrt(math.max(0.0, rss / math.max(1, df)));
    final aMo = alphaMonthlyByFund[i];
    fundSummaries.add(FundFactorSummary(
      ticker: tickers[i],
      name: funds[i].name,
      originalMonths: originalCounts[i],
      commonMonths: t,
      alphaMonthly: aMo,
      alphaAnnualized: _annualizeMonthlyAlpha(aMo),
      rSquared: r2,
      residualStdErr: rse,
      betas: {
        for (int j = 0; j < k; j++) finalFactors[j]: betasByFund[i][j],
      },
    ));
    if (originalCounts[i] > 0 && t < originalCounts[i] * 0.75) {
      planFlags.add(XrayFlag(
        code: OverlapFlagCode.shortCommonWindow,
        severity: 'info',
        tickers: [tickers[i]],
        value: t.toDouble(),
        message:
            'Common window ($t mo) dropped ${originalCounts[i] - t} months from ${tickers[i]}.',
      ));
    }
  }
  if (t < 24) {
    planFlags.add(XrayFlag(
      code: OverlapFlagCode.shortCommonWindow,
      severity: 'warning',
      value: t.toDouble(),
      message:
          'Only $t common monthly observations (< 24); factor loadings may be noisy.',
    ));
  }
  for (final entry in unavailable.entries) {
    planFlags.add(XrayFlag(
      code: OverlapFlagCode.factorUnavailable,
      severity: 'info',
      message: '${entry.key.label} factor unavailable: ${entry.value.description}.',
    ));
  }

  return FactorXrayPlan._(
    tickers: tickers,
    tickerToIndex: {for (int i = 0; i < m; i++) tickers[i]: i},
    activeFactors: finalFactors,
    unavailableFactors: unavailable,
    definitions: definitions,
    sampleMonths: t,
    degreesOfFreedom: df,
    startDate: baseDates.first,
    endDate: baseDates.last,
    fundSummaries: fundSummaries,
    durationProxyYears: durationProxyYears,
    creditSpreadDurationYears: creditSpreadDurationYears,
    planFlags: planFlags,
    alphaMonthlyByFund: alphaMonthlyByFund,
    betasByFund: betasByFund,
    xtxInv: xtxInv,
    ete: ete,
    centeredYty: centeredYty,
    factorCov: factorCov,
    factorMeanMonthly: factorMeans,
  );
}

/// Evaluates portfolio factor tilts, exact OLS `t`-stats / `R²`, and Euler
/// variance decomposition for [weights] using a cached [FactorXrayPlan].
///
/// Runs in `O(M*K + K^2 + M^2)` with zero matrix inversions.
FactorXrayResult evaluateFactorXrayWeights(
  FactorXrayPlan plan,
  Map<String, double> weights, {
  bool normalizeWeights = false,
  Map<String, FundCharacteristics>? fundCharacteristics,
  HoldingsOverlapPlan? holdingsPlan,
}) {
  final normW = _validateAndPrepareWeights(weights, normalize: normalizeWeights);
  for (final t in normW.keys) {
    if (!plan.tickerToIndex.containsKey(t)) {
      throw ToolValidationException(
        code: ToolErrorCodes.insufficientAssets,
        field: 'weights.$t',
        message: 'Ticker "$t" is not present in the cached FactorXrayPlan.',
      );
    }
  }

  final m = plan.tickers.length;
  final k = plan.activeFactors.length;
  final wVec = List<double>.filled(m, 0.0);
  normW.forEach((ticker, w) {
    wVec[plan.tickerToIndex[ticker]!] = w;
  });

  // Exact OLS linearity: alpha_p = sum w_i alpha_i, beta_p = sum w_i beta_i.
  var alphaMonthly = 0.0;
  final betaP = List<double>.filled(k, 0.0);
  for (int i = 0; i < m; i++) {
    final wi = wVec[i];
    if (wi == 0.0) continue;
    alphaMonthly += wi * plan._alphaMonthlyByFund[i];
    final bi = plan._betasByFund[i];
    for (int j = 0; j < k; j++) {
      betaP[j] += wi * bi[j];
    }
  }

  // Exact quadratic forms: RSS_p = w^T (E^T E) w, TSS_p = w^T C_y w.
  final rss = math.max(0.0, _quadForm(plan._ete, wVec));
  final tss = math.max(0.0, _quadForm(plan._centeredYty, wVec));

  final n = plan.sampleMonths;
  final df = plan.degreesOfFreedom;
  final s2 = rss / math.max(1, df);
  final residualStdErr = math.sqrt(math.max(0.0, s2));
  final rSquared = tss > 1e-18 ? math.max(0.0, 1.0 - rss / tss) : 0.0;
  final adjRSquared = (tss > 1e-18 && df > 0 && n > 1)
      ? math.max(0.0, 1.0 - (rss / df) / (tss / (n - 1)))
      : 0.0;
  final fStat = (k > 0 && s2 > 1e-18 && tss > rss)
      ? ((tss - rss) / k) / s2
      : 0.0;

  final alphaAnnualized = _annualizeMonthlyAlpha(alphaMonthly);
  final alphaSe = math.sqrt(math.max(0.0, s2 * plan._xtxInv[0][0]));
  final alphaTStat = alphaSe > 1e-15 ? alphaMonthly / alphaSe : 0.0;
  final alphaPVal = alphaSe > 1e-15 ? tDistPValue(alphaTStat, df) : 1.0;

  // Sample variance identity (denom T - 1):
  //   Var(y_p) = beta_p^T Sigma_f beta_p + w^T (E^T E / (T - 1)) w
  final varDenom = math.max(1, n - 1);
  final totalVar = tss / varDenom;
  final idioVar = rss / varDenom;
  final sigmaFBeta = List<double>.filled(k, 0.0);
  var factorVar = 0.0;
  for (int j = 0; j < k; j++) {
    var acc = 0.0;
    for (int l = 0; l < k; l++) {
      acc += plan._factorCov[j][l] * betaP[l];
    }
    sigmaFBeta[j] = acc;
    factorVar += betaP[j] * acc;
  }

  final hasVariance = totalVar > 1e-18;
  final factorVarShare = hasVariance ? factorVar / totalVar : 0.0;
  final idioVarShare = hasVariance ? idioVar / totalVar : 0.0;

  // Build ordered exposure details covering all 8 canonical dimensions.
  final activeIndex = <XrayFactorKind, int>{
    for (int j = 0; j < k; j++) plan.activeFactors[j]: j,
  };
  final exposures = <FactorExposureDetail>[];
  for (final kind in XrayFactorKind.values) {
    final idx = activeIndex[kind];
    final def = plan.definitions[kind.key];
    if (idx == null) {
      exposures.add(FactorExposureDetail(
        kind: kind,
        key: kind.key,
        symbol: def?.symbol ?? kind.symbol,
        name: def?.name ?? kind.label,
        availability: FactorAvailability.unavailable,
        unavailableReason: plan.unavailableFactors[kind],
        tiltLabel: 'Unavailable',
      ));
      continue;
    }

    final b = betaP[idx];
    final se = math.sqrt(math.max(0.0, s2 * plan._xtxInv[idx + 1][idx + 1]));
    final tStat = se > 1e-15 ? b / se : 0.0;
    final pVal = se > 1e-15 ? tDistPValue(tStat, df) : 1.0;
    final annFacRet = plan._factorMeanMonthly[idx] * 12.0;
    final contrib = b * annFacRet;
    final varContrib = b * sigmaFBeta[idx];
    final varShare = hasVariance ? varContrib / totalVar : 0.0;

    exposures.add(FactorExposureDetail(
      kind: kind,
      key: kind.key,
      symbol: def?.symbol ?? kind.symbol,
      name: def?.name ?? kind.label,
      availability: FactorAvailability.available,
      beta: b,
      stdError: se,
      tStat: tStat,
      pVal: pVal,
      stars: getSignificanceStars(pVal),
      isStatisticallySignificant: pVal < 0.05,
      tiltLabel: _classifyTilt(kind, b),
      annualizedFactorReturn: annFacRet,
      annualizedReturnContribution: contrib,
      varianceContribution: varContrib,
      varianceShare: varShare,
    ));
  }

  final flags = List<XrayFlag>.from(plan.planFlags);
  final chars = _computeCharacteristicsSummary(
    normW,
    fundCharacteristics: fundCharacteristics,
    holdingsPlan: holdingsPlan,
    durationBeta: activeIndex.containsKey(XrayFactorKind.duration)
        ? betaP[activeIndex[XrayFactorKind.duration]!]
        : null,
    durationProxyYears: plan.durationProxyYears,
    flags: flags,
  );

  return FactorXrayResult(
    normalizedWeights: normW,
    sampleMonths: n,
    degreesOfFreedom: df,
    startDate: plan.startDate,
    endDate: plan.endDate,
    alphaMonthly: alphaMonthly,
    alphaAnnualized: alphaAnnualized,
    alphaStdError: alphaSe,
    alphaTStat: alphaTStat,
    alphaPVal: alphaPVal,
    alphaStars: getSignificanceStars(alphaPVal),
    rSquared: rSquared,
    adjRSquared: adjRSquared,
    fStat: fStat,
    residualStdErr: residualStdErr,
    annualizedResidualStdErr: residualStdErr * math.sqrt(12.0),
    totalExcessVarianceMonthly: totalVar,
    annualizedExcessVol: math.sqrt(math.max(0.0, totalVar)) * math.sqrt(12.0),
    factorVarianceMonthly: factorVar,
    idiosyncraticVarianceMonthly: idioVar,
    factorVarianceShare: factorVarShare,
    idiosyncraticVarianceShare: idioVarShare,
    exposures: exposures,
    characteristics: chars,
    flags: flags,
  );
}

// ---------------------------------------------------------------------------
// Stage 2: Cached ETF / Fund Holdings Overlap Plan & Look-Through Evaluator
// ---------------------------------------------------------------------------

/// Builds the weight-independent Stage-2 [HoldingsOverlapPlan] across
/// [fundTickers].
///
/// Constituents are matched across funds via shared ISIN, shared CUSIP, or
/// normalized uppercase ticker (with optional [tickerAliases]).
HoldingsOverlapPlan prepareHoldingsOverlapPlan({
  required List<String> fundTickers,
  required Map<String, FundHoldingsProfile> profiles,
  Map<String, String> tickerAliases = const {},
}) {
  if (fundTickers.isEmpty) {
    throw const ToolValidationException(
      code: ToolErrorCodes.insufficientAssets,
      field: 'fundTickers',
      message: 'At least one fund ticker is required for overlap analysis.',
    );
  }

  final normalizedFunds = <String>[];
  final seen = <String>{};
  for (final raw in fundTickers) {
    final t = raw.trim().toUpperCase();
    if (t.isNotEmpty && seen.add(t)) {
      normalizedFunds.add(t);
    }
  }
  final upperProfiles = <String, FundHoldingsProfile>{
    for (final e in profiles.entries) e.key.trim().toUpperCase(): e.value,
  };
  final upperAliases = <String, String>{
    for (final e in tickerAliases.entries)
      e.key.trim().toUpperCase(): e.value.trim().toUpperCase(),
  };

  // Canonicalize identifiers across all funds via ISIN / CUSIP / alias union-find.
  final idToCanonical = <String, String>{};
  final tickerCanonical = <String, String>{};

  String resolveKey(FundConstituent c) {
    final rawTicker = c.ticker.trim().toUpperCase();
    final aliasedTicker = upperAliases[rawTicker] ?? rawTicker;
    final isin = _cleanId(c.isin);
    final cusip = _cleanId(c.cusip);

    String? key;
    if (isin != null && idToCanonical.containsKey('ISIN:$isin')) {
      key = idToCanonical['ISIN:$isin'];
    } else if (cusip != null && idToCanonical.containsKey('CUSIP:$cusip')) {
      key = idToCanonical['CUSIP:$cusip'];
    } else if (aliasedTicker.isNotEmpty &&
        tickerCanonical.containsKey(aliasedTicker)) {
      key = tickerCanonical[aliasedTicker];
    }

    key ??= aliasedTicker.isNotEmpty
        ? aliasedTicker
        : (isin != null ? 'ISIN:$isin' : 'CUSIP:${cusip ?? 'UNKNOWN'}');

    if (isin != null) idToCanonical.putIfAbsent('ISIN:$isin', () => key!);
    if (cusip != null) idToCanonical.putIfAbsent('CUSIP:$cusip', () => key!);
    if (aliasedTicker.isNotEmpty) {
      tickerCanonical.putIfAbsent(aliasedTicker, () => key!);
    }
    return key;
  }

  final holdingsByFund = <String, Map<String, _NormalizedConstituent>>{};
  final coverageByFund = <String, FundCoverageInfo>{};
  final impliedDurationByFund = <String, double>{};
  final impliedSpreadBpsByFund = <String, double>{};

  for (final ft in normalizedFunds) {
    final profile = upperProfiles[ft];
    if (profile == null || profile.holdings.isEmpty) {
      holdingsByFund[ft] = const {};
      coverageByFund[ft] = FundCoverageInfo(
        fundTicker: ft,
        holdingCount: 0,
        disclosedWeight: 0.0,
        missingWeight: 1.0,
        isMissingProfile: true,
        isPartialDisclosure: false,
        isGrossExposureOver100: false,
        asOfDate: profile?.asOfDate,
        source: profile?.source,
      );
      continue;
    }

    final merged = <String, _NormalizedConstituent>{};
    var disclosed = 0.0;
    var durNum = 0.0;
    var durDen = 0.0;
    var sprNum = 0.0;
    var sprDen = 0.0;

    for (final c in profile.holdings) {
      if (!c.weight.isFinite || c.weight < 0) {
        throw ToolValidationException(
          code: ToolErrorCodes.weightsSumInvalid,
          field: 'profiles.$ft.${c.ticker}',
          message: 'Constituent weight must be finite and non-negative.',
        );
      }
      if (c.weight == 0.0) continue;
      final key = resolveKey(c);
      final dispTicker =
          (upperAliases[c.ticker.trim().toUpperCase()] ?? c.ticker.trim().toUpperCase());
      final existing = merged[key];
      if (existing == null) {
        merged[key] = _NormalizedConstituent(
          canonicalKey: key,
          ticker: dispTicker.isNotEmpty ? dispTicker : key,
          name: c.name,
          weight: c.weight,
          sector: c.sector,
          assetClass: c.assetClass,
          modifiedDurationYears: c.modifiedDurationYears,
          creditSpreadBps: c.creditSpreadBps,
        );
      } else {
        merged[key] = _NormalizedConstituent(
          canonicalKey: key,
          ticker: existing.ticker,
          name: existing.name.isNotEmpty ? existing.name : c.name,
          weight: existing.weight + c.weight,
          sector: existing.sector ?? c.sector,
          assetClass: existing.assetClass ?? c.assetClass,
          modifiedDurationYears:
              existing.modifiedDurationYears ?? c.modifiedDurationYears,
          creditSpreadBps: existing.creditSpreadBps ?? c.creditSpreadBps,
        );
      }
      disclosed += c.weight;
      if (c.modifiedDurationYears != null && c.modifiedDurationYears!.isFinite) {
        durNum += c.weight * c.modifiedDurationYears!;
        durDen += c.weight;
      }
      if (c.creditSpreadBps != null && c.creditSpreadBps!.isFinite) {
        sprNum += c.weight * c.creditSpreadBps!;
        sprDen += c.weight;
      }
    }

    if (durDen > 1e-12) impliedDurationByFund[ft] = durNum / durDen;
    if (sprDen > 1e-12) impliedSpreadBpsByFund[ft] = sprNum / sprDen;

    holdingsByFund[ft] = merged;
    coverageByFund[ft] = FundCoverageInfo(
      fundTicker: ft,
      holdingCount: merged.length,
      disclosedWeight: disclosed,
      missingWeight: math.max(0.0, 1.0 - disclosed),
      isMissingProfile: merged.isEmpty,
      isPartialDisclosure: merged.isNotEmpty && disclosed < 0.95,
      isGrossExposureOver100: disclosed > 1.05,
      asOfDate: profile.asOfDate,
      source: profile.source,
    );
  }

  // Pairwise fund-level overlap matrix (independent of portfolio weights).
  final n = normalizedFunds.length;
  final matrix = List.generate(n, (_) => List<double>.filled(n, 0.0));
  final pairs = <FundPairOverlap>[];

  for (int i = 0; i < n; i++) {
    final ftA = normalizedFunds[i];
    final mapA = holdingsByFund[ftA]!;
    matrix[i][i] = mapA.isEmpty ? 0.0 : 1.0;

    for (int j = i + 1; j < n; j++) {
      final ftB = normalizedFunds[j];
      final mapB = holdingsByFund[ftB]!;
      if (mapA.isEmpty || mapB.isEmpty) continue;

      final smaller = mapA.length <= mapB.length ? mapA : mapB;
      final larger = mapA.length <= mapB.length ? mapB : mapA;

      var weightedOverlap = 0.0;
      final shared = <SharedHoldingItem>[];
      for (final entry in smaller.entries) {
        final other = larger[entry.key];
        if (other == null) continue;
        final cA = mapA[entry.key]!;
        final cB = mapB[entry.key]!;
        final ov = math.min(cA.weight, cB.weight);
        weightedOverlap += ov;
        shared.add(SharedHoldingItem(
          canonicalKey: entry.key,
          ticker: cA.ticker.isNotEmpty ? cA.ticker : cB.ticker,
          name: cA.name.isNotEmpty ? cA.name : cB.name,
          weightInA: cA.weight,
          weightInB: cB.weight,
          overlapWeight: ov,
        ));
      }

      shared.sort((a, b) => b.overlapWeight.compareTo(a.overlapWeight));
      final unionCount = mapA.length + mapB.length - shared.length;
      final jaccard = unionCount > 0 ? shared.length / unionCount : 0.0;

      matrix[i][j] = weightedOverlap;
      matrix[j][i] = weightedOverlap;

      pairs.add(FundPairOverlap(
        fundA: ftA,
        fundB: ftB,
        weightedOverlap: weightedOverlap,
        jaccardOverlap: jaccard,
        sharedCount: shared.length,
        unionCount: unionCount,
        severity: OverlapSeverity.fromWeightedOverlap(weightedOverlap),
        topSharedHoldings: shared.take(10).toList(),
      ));
    }
  }

  pairs.sort((a, b) => b.weightedOverlap.compareTo(a.weightedOverlap));

  return HoldingsOverlapPlan._(
    fundTickers: normalizedFunds,
    coverageByFund: coverageByFund,
    pairwiseOverlapMatrix: matrix,
    pairwiseOverlaps: pairs,
    holdingsByFund: holdingsByFund,
    impliedDurationByFund: impliedDurationByFund,
    impliedSpreadBpsByFund: impliedSpreadBpsByFund,
  );
}

/// Evaluates look-through holdings, HHI / effective holdings, duplicate exposure,
/// sector/asset-class rollup, and overlap flags for portfolio [weights].
HoldingsOverlapResult evaluateHoldingsOverlap(
  HoldingsOverlapPlan plan,
  Map<String, double> weights, {
  bool normalizeWeights = false,
  double duplicateHoldingThreshold = 0.05,
  double concentrationThreshold = 0.10,
}) {
  final normW = _validateAndPrepareWeights(weights, normalize: normalizeWeights);
  final activeFunds = [
    for (final e in normW.entries)
      if (e.value > 0) e.key,
  ];

  // Aggregate look-through holdings across active funds.
  final aggWeight = <String, double>{};
  final aggContrib = <String, Map<String, double>>{};
  final aggMeta = <String, _NormalizedConstituent>{};
  final aggExpanded = <String, bool>{};
  final sectorWeights = <String, double>{};
  final assetClassWeights = <String, double>{};

  var totalDisclosed = 0.0;
  var totalUndisclosed = 0.0;
  var anyHasSector = false;
  var anyHasAssetClass = false;
  var unclassifiedSector = 0.0;
  var unclassifiedAssetClass = 0.0;

  final flags = <XrayFlag>[];

  for (final ft in activeFunds) {
    final wFund = normW[ft]!;
    final cov = plan.coverageByFund[ft];
    final constituents = plan._holdingsByFund[ft];

    if (cov == null || cov.isMissingProfile || constituents == null || constituents.isEmpty) {
      totalUndisclosed += wFund;
      final key = 'UNEXPANDED:$ft';
      aggWeight[key] = (aggWeight[key] ?? 0.0) + wFund;
      aggContrib.putIfAbsent(key, () => {})[ft] = wFund;
      aggMeta[key] = _NormalizedConstituent(
        canonicalKey: key,
        ticker: ft,
        name: '$ft (unexpanded)',
        weight: 1.0,
      );
      aggExpanded[key] = false;
      flags.add(XrayFlag(
        code: OverlapFlagCode.missingHoldings,
        severity: 'info',
        tickers: [ft],
        value: wFund,
        message: 'No constituent holdings profile supplied for $ft.',
      ));
      continue;
    }

    if (cov.isPartialDisclosure) {
      flags.add(XrayFlag(
        code: OverlapFlagCode.partialDisclosure,
        severity: 'warning',
        tickers: [ft],
        value: cov.disclosedWeight,
        message:
            '$ft discloses ${(cov.disclosedWeight * 100).toStringAsFixed(1)}% of holdings; overlap may be understated.',
      ));
    }
    if (cov.isGrossExposureOver100) {
      flags.add(XrayFlag(
        code: OverlapFlagCode.grossExposureOver100,
        severity: 'warning',
        tickers: [ft],
        value: cov.disclosedWeight,
        message:
            '$ft constituent weights sum to ${(cov.disclosedWeight * 100).toStringAsFixed(1)}% (> 105%, gross/leveraged).',
      ));
    }

    totalDisclosed += wFund * cov.disclosedWeight;
    totalUndisclosed += wFund * cov.missingWeight;

    for (final c in constituents.values) {
      final eff = wFund * c.weight;
      final key = c.canonicalKey;
      aggWeight[key] = (aggWeight[key] ?? 0.0) + eff;
      final contrib = aggContrib.putIfAbsent(key, () => {});
      contrib[ft] = (contrib[ft] ?? 0.0) + eff;
      aggExpanded[key] = true;
      aggMeta.putIfAbsent(key, () => c);

      final sec = c.sector?.trim();
      if (sec != null && sec.isNotEmpty) {
        anyHasSector = true;
        sectorWeights[sec] = (sectorWeights[sec] ?? 0.0) + eff;
      } else {
        unclassifiedSector += eff;
      }

      final ac = c.assetClass?.trim();
      if (ac != null && ac.isNotEmpty) {
        anyHasAssetClass = true;
        assetClassWeights[ac] = (assetClassWeights[ac] ?? 0.0) + eff;
      } else {
        unclassifiedAssetClass += eff;
      }
    }
  }

  if (anyHasSector && unclassifiedSector > 1e-12) {
    sectorWeights['Unclassified'] = unclassifiedSector;
  }
  if (anyHasAssetClass && unclassifiedAssetClass > 1e-12) {
    assetClassWeights['Unclassified'] = unclassifiedAssetClass;
  }

  final lookThrough = <LookThroughHolding>[];
  var duplicateExposureWeight = 0.0;
  var disclosedHhi = 0.0;
  var disclosedCount = 0;

  for (final entry in aggWeight.entries) {
    final key = entry.key;
    final eff = entry.value;
    final contrib = aggContrib[key]!;
    final meta = aggMeta[key]!;
    final isExpanded = aggExpanded[key] ?? false;
    final isDuplicate = isExpanded && contrib.length >= 2;
    if (isExpanded) {
      disclosedCount++;
      if (isDuplicate) duplicateExposureWeight += eff;
      if (totalDisclosed > 1e-12) {
        final share = eff / totalDisclosed;
        disclosedHhi += share * share;
      }
    }

    lookThrough.add(LookThroughHolding(
      canonicalKey: key,
      ticker: meta.ticker,
      name: meta.name,
      effectiveWeight: eff,
      fundContributions: contrib,
      fundCount: contrib.length,
      isDuplicate: isDuplicate,
      isExpanded: isExpanded,
      sector: meta.sector,
      assetClass: meta.assetClass,
    ));
  }

  lookThrough.sort((a, b) => b.effectiveWeight.compareTo(a.effectiveWeight));

  final disclosedEffectiveHoldings =
      disclosedHhi > 1e-12 ? 1.0 / disclosedHhi : 0.0;
  final duplicateRatio =
      totalDisclosed > 1e-12 ? duplicateExposureWeight / totalDisclosed : 0.0;

  // Decorate active pairwise overlaps with effective portfolio duplicate weight.
  final activePairs = <FundPairOverlap>[];
  for (final pair in plan.pairwiseOverlaps) {
    final wA = normW[pair.fundA] ?? 0.0;
    final wB = normW[pair.fundB] ?? 0.0;
    if (wA <= 0 || wB <= 0) continue;

    final mapA = plan._holdingsByFund[pair.fundA]!;
    final mapB = plan._holdingsByFund[pair.fundB]!;
    final smaller = mapA.length <= mapB.length ? mapA : mapB;
    final larger = mapA.length <= mapB.length ? mapB : mapA;
    var effPairOv = 0.0;
    for (final entry in smaller.entries) {
      if (!larger.containsKey(entry.key)) continue;
      effPairOv += math.min(
        wA * mapA[entry.key]!.weight,
        wB * mapB[entry.key]!.weight,
      );
    }

    final decorated = pair.withEffectivePortfolioOverlap(effPairOv);
    activePairs.add(decorated);

    if (decorated.severity == OverlapSeverity.redundant) {
      flags.add(XrayFlag(
        code: OverlapFlagCode.redundantFundPair,
        severity: 'critical',
        tickers: [pair.fundA, pair.fundB],
        value: pair.weightedOverlap,
        message:
            '${pair.fundA} and ${pair.fundB} overlap by ${(pair.weightedOverlap * 100).toStringAsFixed(1)}% (redundant).',
      ));
    } else if (decorated.severity == OverlapSeverity.high) {
      flags.add(XrayFlag(
        code: OverlapFlagCode.highOverlapPair,
        severity: 'warning',
        tickers: [pair.fundA, pair.fundB],
        value: pair.weightedOverlap,
        message:
            '${pair.fundA} and ${pair.fundB} overlap by ${(pair.weightedOverlap * 100).toStringAsFixed(1)}% (high).',
      ));
    }
  }

  // Flag concentrated and heavily duplicated look-through holdings.
  for (final h in lookThrough) {
    if (!h.isExpanded) continue;
    if (h.effectiveWeight >= concentrationThreshold) {
      flags.add(XrayFlag(
        code: OverlapFlagCode.hiddenConcentration,
        severity: h.isDuplicate ? 'warning' : 'info',
        tickers: [h.ticker, ...h.fundContributions.keys],
        value: h.effectiveWeight,
        message:
            '${h.ticker} represents ${(h.effectiveWeight * 100).toStringAsFixed(1)}% look-through weight across ${h.fundCount} fund(s).',
      ));
    }
    if (h.isDuplicate && h.effectiveWeight >= duplicateHoldingThreshold) {
      flags.add(XrayFlag(
        code: OverlapFlagCode.duplicateHolding,
        severity: 'info',
        tickers: [h.ticker, ...h.fundContributions.keys],
        value: h.effectiveWeight,
        message:
            '${h.ticker} is duplicated across ${h.fundCount} funds (${(h.effectiveWeight * 100).toStringAsFixed(1)}% total).',
      ));
    }
  }

  return HoldingsOverlapResult(
    normalizedWeights: normW,
    nominalFundCount: activeFunds.length,
    totalDisclosedHoldingsCount: disclosedCount,
    totalDisclosedWeight: totalDisclosed,
    totalUndisclosedWeight: totalUndisclosed,
    duplicateExposureWeight: duplicateExposureWeight,
    duplicateExposureRatio: duplicateRatio,
    disclosedHhi: disclosedHhi,
    disclosedEffectiveHoldings: disclosedEffectiveHoldings,
    lookThroughHoldings: lookThrough,
    topOverlappingPairs: activePairs,
    pairwiseOverlapMatrix: plan.pairwiseOverlapMatrix,
    matrixFundTickers: plan.fundTickers,
    coverageByFund: plan.coverageByFund,
    sectorWeights: sectorWeights,
    assetClassWeights: assetClassWeights,
    flags: flags,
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

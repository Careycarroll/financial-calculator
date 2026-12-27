part of 'factor_xray_engine.dart';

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


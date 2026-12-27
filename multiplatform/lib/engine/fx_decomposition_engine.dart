import 'dart:math' as math;

import '../models/tool_validation.dart';

/// Quote direction for spot FX series loaded from FRED or CSV (#299).
enum FxQuoteConvention {
  /// Spot = USD per 1 unit of foreign currency (e.g., `DEXUSEU`, `DEXUSUK`).
  usdPerForeign('USD per Foreign (e.g., DEXUSEU, DEXUSUK)'),

  /// Spot = Foreign currency units per 1 USD (e.g., `DEXJPUS`, `DEXCAUS`).
  foreignPerUsd('Foreign per USD (e.g., DEXJPUS, DEXCAUS)');

  final String label;

  const FxQuoteConvention(this.label);
}

/// Built-in FRED spot FX presets supported out of the box (#299).
class FxSeriesPreset {
  final String fredId;
  final String currencyCode;
  final String label;
  final FxQuoteConvention convention;

  const FxSeriesPreset({
    required this.fredId,
    required this.currencyCode,
    required this.label,
    required this.convention,
  });
}

const List<FxSeriesPreset> kFxSeriesPresets = [
  FxSeriesPreset(
    fredId: 'DEXUSEU',
    currencyCode: 'EUR',
    label: 'EUR/USD (DEXUSEU)',
    convention: FxQuoteConvention.usdPerForeign,
  ),
  FxSeriesPreset(
    fredId: 'DEXUSUK',
    currencyCode: 'GBP',
    label: 'GBP/USD (DEXUSUK)',
    convention: FxQuoteConvention.usdPerForeign,
  ),
  FxSeriesPreset(
    fredId: 'DEXJPUS',
    currencyCode: 'JPY',
    label: 'USD/JPY (DEXJPUS)',
    convention: FxQuoteConvention.foreignPerUsd,
  ),
  FxSeriesPreset(
    fredId: 'DEXCAUS',
    currencyCode: 'CAD',
    label: 'USD/CAD (DEXCAUS)',
    convention: FxQuoteConvention.foreignPerUsd,
  ),
];

FxSeriesPreset? findFxPreset(String fredId) {
  final clean = fredId.trim().toUpperCase();
  for (final p in kFxSeriesPresets) {
    if (p.fredId == clean) return p;
  }
  return null;
}

/// One period observation for FX decomposition.
class FxPeriodDecomposition {
  final String date;
  final double usdReturn;
  final double localReturn;
  final double fxReturn;
  final double crossTerm;
  final double hedgedReturn;
  final double hedgeCarry;

  const FxPeriodDecomposition({
    required this.date,
    required this.usdReturn,
    required this.localReturn,
    required this.fxReturn,
    required this.crossTerm,
    required this.hedgedReturn,
    required this.hedgeCarry,
  });

  Map<String, dynamic> toJson() => {
        'date': date,
        'usdReturn': usdReturn,
        'localReturn': localReturn,
        'fxReturn': fxReturn,
        'crossTerm': crossTerm,
        'hedgedReturn': hedgedReturn,
        'hedgeCarry': hedgeCarry,
      };
}

/// Aggregate summary returned by [decomposeFxReturns] (#299).
class FxDecompositionResult {
  final String fredPairId;
  final FxQuoteConvention convention;
  final double hedgeRatio;
  final double domesticRatePct;
  final double foreignRatePct;
  final int periods;
  final double cumulativeUsdReturn;
  final double cumulativeLocalReturn;
  final double cumulativeFxReturn;
  final double cumulativeCrossTerm;
  final double cumulativeHedgedReturn;
  final double annualizedUsdVol;
  final double annualizedLocalVol;
  final double annualizedFxVol;
  final double annualizedHedgedVol;
  final double hedgeVolatilityReductionPct;
  final List<FxPeriodDecomposition> rows;

  const FxDecompositionResult({
    required this.fredPairId,
    required this.convention,
    required this.hedgeRatio,
    required this.domesticRatePct,
    required this.foreignRatePct,
    required this.periods,
    required this.cumulativeUsdReturn,
    required this.cumulativeLocalReturn,
    required this.cumulativeFxReturn,
    required this.cumulativeCrossTerm,
    required this.cumulativeHedgedReturn,
    required this.annualizedUsdVol,
    required this.annualizedLocalVol,
    required this.annualizedFxVol,
    required this.annualizedHedgedVol,
    required this.hedgeVolatilityReductionPct,
    required this.rows,
  });

  Map<String, dynamic> toJson() => {
        'fredPairId': fredPairId,
        'convention': convention.name,
        'hedgeRatio': hedgeRatio,
        'domesticRatePct': domesticRatePct,
        'foreignRatePct': foreignRatePct,
        'periods': periods,
        'cumulativeUsdReturn': cumulativeUsdReturn,
        'cumulativeLocalReturn': cumulativeLocalReturn,
        'cumulativeFxReturn': cumulativeFxReturn,
        'cumulativeCrossTerm': cumulativeCrossTerm,
        'cumulativeHedgedReturn': cumulativeHedgedReturn,
        'annualizedUsdVol': annualizedUsdVol,
        'annualizedLocalVol': annualizedLocalVol,
        'annualizedFxVol': annualizedFxVol,
        'annualizedHedgedVol': annualizedHedgedVol,
        'hedgeVolatilityReductionPct': hedgeVolatilityReductionPct,
        'rows': [for (final r in rows) r.toJson()],
      };
}

/// Parses CSV rows (`date,spot`) into a map of `date -> positive spot rate`.
Map<String, double> parseFxSpotCsv(String rawCsv) {
  final out = <String, double>{};
  for (final rawLine in rawCsv.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final parts = line.split(',');
    if (parts.length < 2) continue;
    final date = parts[0].trim();
    final spot = double.tryParse(parts[1].trim());
    if (date.isEmpty || spot == null || !spot.isFinite || spot <= 0) continue;
    out[date] = spot;
  }
  return out;
}

/// Converts consecutive FX spot levels into USD-investor FX period returns.
List<({String date, double fxReturn})> fxReturnsFromSpotSeries(
  Map<String, double> spotByDate, {
  required FxQuoteConvention convention,
}) {
  final dates = spotByDate.keys.toList()..sort();
  if (dates.length < 2) return const [];
  final out = <({String date, double fxReturn})>[];
  for (int i = 1; i < dates.length; i++) {
    final prev = spotByDate[dates[i - 1]]!;
    final curr = spotByDate[dates[i]]!;
    if (prev <= 0 || curr <= 0) continue;
    final fxRet = convention == FxQuoteConvention.usdPerForeign
        ? (curr / prev) - 1.0
        : (prev / curr) - 1.0;
    out.add((date: dates[i], fxReturn: fxRet));
  }
  return out;
}

/// Performs exact multiplicative FX return decomposition:
/// `(1 + r_usd) = (1 + r_loc) * (1 + r_fx)` -> `r_usd = r_loc + r_fx + r_loc * r_fx`.
///
/// When [returnsAreUsd] is `true`, [assetReturns] are treated as USD returns
/// and local returns are backed out exactly. When `false`, [assetReturns] are
/// treated as local-currency returns.
FxDecompositionResult decomposeFxReturns({
  required List<({String date, double ret})> assetReturns,
  required List<({String date, double fxReturn})> fxReturns,
  String fredPairId = 'DEXUSEU',
  FxQuoteConvention convention = FxQuoteConvention.usdPerForeign,
  bool returnsAreUsd = true,
  double hedgeRatio = 1.0,
  double domesticRatePct = 4.5,
  double foreignRatePct = 2.5,
  int periodsPerYear = 12,
}) {
  if (assetReturns.isEmpty || fxReturns.isEmpty) {
    throw const ToolValidationException(
      code: ToolErrorCodes.insufficientObservations,
      field: 'assetReturns',
      message: 'Asset and FX return series must both be non-empty.',
    );
  }
  final h = hedgeRatio.clamp(0.0, 1.0);
  final ppy = math.max(1, periodsPerYear);
  final carryPerPeriod = ((domesticRatePct - foreignRatePct) / 100.0) / ppy;

  final fxByDate = <String, double>{for (final f in fxReturns) f.date: f.fxReturn};
  final rows = <FxPeriodDecomposition>[];

  double cumUsd = 1.0;
  double cumLoc = 1.0;
  double cumFx = 1.0;
  double cumHedged = 1.0;
  double sumCrossAdd = 0.0;

  for (final a in assetReturns) {
    final fx = fxByDate[a.date];
    if (fx == null || fx <= -0.999) continue;

    final double rUsd;
    final double rLoc;
    if (returnsAreUsd) {
      rUsd = a.ret;
      rLoc = ((1.0 + rUsd) / (1.0 + fx)) - 1.0;
    } else {
      rLoc = a.ret;
      rUsd = (1.0 + rLoc) * (1.0 + fx) - 1.0;
    }
    final cross = rLoc * fx;
    final hedgedFxPart = (1.0 - h) * fx + h * carryPerPeriod;
    final rHedged = (1.0 + rLoc) * (1.0 + hedgedFxPart) - 1.0;

    cumUsd *= 1.0 + rUsd;
    cumLoc *= 1.0 + rLoc;
    cumFx *= 1.0 + fx;
    cumHedged *= 1.0 + rHedged;
    sumCrossAdd += cross;

    rows.add(
      FxPeriodDecomposition(
        date: a.date,
        usdReturn: rUsd,
        localReturn: rLoc,
        fxReturn: fx,
        crossTerm: cross,
        hedgedReturn: rHedged,
        hedgeCarry: h * carryPerPeriod,
      ),
    );
  }

  if (rows.isEmpty) {
    throw const ToolValidationException(
      code: ToolErrorCodes.insufficientObservations,
      field: 'fxReturns',
      message: 'No overlapping dates found between asset and FX return series.',
    );
  }

  double annVol(Iterable<double> xs) {
    final list = xs.toList(growable: false);
    if (list.length < 2) return 0.0;
    final mean = list.reduce((a, b) => a + b) / list.length;
    double ss = 0.0;
    for (final x in list) {
      final d = x - mean;
      ss += d * d;
    }
    return math.sqrt(ss / (list.length - 1)) * math.sqrt(ppy);
  }

  final usdVol = annVol(rows.map((r) => r.usdReturn));
  final locVol = annVol(rows.map((r) => r.localReturn));
  final fxVol = annVol(rows.map((r) => r.fxReturn));
  final hedgedVol = annVol(rows.map((r) => r.hedgedReturn));
  final volReduction = usdVol > 1e-12 ? ((usdVol - hedgedVol) / usdVol) * 100.0 : 0.0;

  return FxDecompositionResult(
    fredPairId: fredPairId,
    convention: convention,
    hedgeRatio: h,
    domesticRatePct: domesticRatePct,
    foreignRatePct: foreignRatePct,
    periods: rows.length,
    cumulativeUsdReturn: cumUsd - 1.0,
    cumulativeLocalReturn: cumLoc - 1.0,
    cumulativeFxReturn: cumFx - 1.0,
    cumulativeCrossTerm: sumCrossAdd,
    cumulativeHedgedReturn: cumHedged - 1.0,
    annualizedUsdVol: usdVol,
    annualizedLocalVol: locVol,
    annualizedFxVol: fxVol,
    annualizedHedgedVol: hedgedVol,
    hedgeVolatilityReductionPct: volReduction,
    rows: rows,
  );
}

import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/services.dart' show rootBundle;
import '../models/series_provenance.dart';

class FactorDefinition {
  final String id;
  final String symbol;
  final String name;
  final String shortName;
  final String description;
  final String colorHex;

  const FactorDefinition({
    required this.id,
    required this.symbol,
    required this.name,
    required this.shortName,
    required this.description,
    required this.colorHex,
  });

  factory FactorDefinition.fromJson(Map<String, dynamic> json) {
    return FactorDefinition(
      id: json['id'] as String,
      symbol: (json['symbol'] as String?) ?? (json['id'] as String),
      name: (json['name'] as String?) ?? (json['id'] as String),
      shortName: (json['shortName'] as String?) ?? (json['id'] as String),
      description: (json['description'] as String?) ?? '',
      colorHex: (json['color'] as String?) ?? '#38bdf8',
    );
  }
}

class FactorModel {
  final String id;
  final String name;
  final String shortName;
  final List<String> factors;
  final String description;

  const FactorModel({
    required this.id,
    required this.name,
    required this.shortName,
    required this.factors,
    required this.description,
  });

  factory FactorModel.fromJson(Map<String, dynamic> json) {
    return FactorModel(
      id: json['id'] as String,
      name: json['name'] as String,
      shortName: json['shortName'] as String,
      factors: List<String>.from(json['factors'] as List),
      description: (json['description'] as String?) ?? '',
    );
  }
}

class MonthlyReturnPoint {
  final String date;
  final double ret;

  const MonthlyReturnPoint({required this.date, required this.ret});

  factory MonthlyReturnPoint.fromJson(Map<String, dynamic> json) {
    return MonthlyReturnPoint(
      date: json['date'] as String,
      ret: ((json['ret'] ?? json['return']) as num).toDouble(),
    );
  }
}

class FactorFund {
  final String ticker;
  final String name;
  final List<MonthlyReturnPoint> returns;
  final SeriesProvenance? provenance;

  const FactorFund({
    required this.ticker,
    required this.name,
    required this.returns,
    this.provenance,
  });

  factory FactorFund.fromJson(
    Map<String, dynamic> json, {
    SeriesProvenance? defaultProvenance,
  }) {
    final rawList = (json['data'] ?? json['returns']) as List;
    final rawReturns = rawList
        .map((e) => MonthlyReturnPoint.fromJson(e as Map<String, dynamic>))
        .toList();
    final rawProv = json['provenance'];
    final prov = rawProv is Map
        ? SeriesProvenance.fromJson(Map<String, dynamic>.from(rawProv))
        : defaultProvenance?.copyWith(
            firstDate: rawReturns.isNotEmpty ? rawReturns.first.date : null,
            lastDate: rawReturns.isNotEmpty ? rawReturns.last.date : null,
            observationCount: rawReturns.length,
          );
    return FactorFund(
      ticker: (json['ticker'] as String).toUpperCase(),
      name: (json['name'] as String?) ?? (json['ticker'] as String),
      returns: rawReturns,
      provenance: prov,
    );
  }
}

/// Returns [fund] with observations strictly trimmed to `<= asOfDate`
/// (`YYYY-MM` or `YYYY-MM-DD`). Returns [fund] unchanged when [asOfDate] is
/// null or empty.
FactorFund trimFactorFundAsOf(FactorFund fund, String? asOfDate) {
  final cutoff = normalizeAsOfYm(asOfDate);
  if (cutoff == null) return fund;
  final trimmed = fund.returns
      .where((p) => p.date.compareTo(cutoff) <= 0)
      .toList(growable: false);
  final baseProv = fund.provenance ??
      const SeriesProvenance(source: 'unknown');
  return FactorFund(
    ticker: fund.ticker,
    name: fund.name,
    returns: trimmed,
    provenance: baseProv.copyWith(
      asOfDate: cutoff,
      firstDate: trimmed.isNotEmpty ? trimmed.first.date : null,
      lastDate: trimmed.isNotEmpty ? trimmed.last.date : null,
      observationCount: trimmed.length,
    ),
  );
}

/// Trims every fund in [funds] strictly to `<= asOfDate`.
List<FactorFund> trimFactorFundsAsOf(List<FactorFund> funds, String? asOfDate) {
  final cutoff = normalizeAsOfYm(asOfDate);
  if (cutoff == null) return funds;
  return [for (final f in funds) trimFactorFundAsOf(f, cutoff)];
}

/// Trims Fama-French factor observations strictly to `<= asOfDate`.
List<FactorObservation> trimFactorSeriesAsOf(
  List<FactorObservation> series,
  String? asOfDate,
) {
  final cutoff = normalizeAsOfYm(asOfDate);
  if (cutoff == null) return series;
  return series
      .where((o) => o.date.compareTo(cutoff) <= 0)
      .toList(growable: false);
}

/// Builds a canonical provenance map across [funds] (and optional
/// [factorSeries]) suitable for `ToolIoEnvelope.provenance`.
Map<String, dynamic> buildFundsProvenanceSummary(
  List<FactorFund> funds, {
  List<FactorObservation>? factorSeries,
  String? asOfDate,
  PriceAdjustmentType? effectiveAdjustmentOverride,
  String? note,
}) {
  final cutoff = normalizeAsOfYm(asOfDate);
  final bySeries = <String, SeriesProvenance>{};
  for (final fund in funds) {
    final sym = fund.ticker.trim().toUpperCase();
    if (sym.isEmpty) continue;
    final base = fund.provenance ??
        const SeriesProvenance(
          source: 'unknown',
          adjustmentType: PriceAdjustmentType.unknown,
        );
    bySeries[sym] = base.copyWith(
      asOfDate: cutoff ?? base.asOfDate,
      firstDate: fund.returns.isNotEmpty ? fund.returns.first.date : base.firstDate,
      lastDate: fund.returns.isNotEmpty ? fund.returns.last.date : base.lastDate,
      observationCount: fund.returns.length,
    );
  }
  if (factorSeries != null && factorSeries.isNotEmpty) {
    bySeries['__FF_FACTORS__'] = SeriesProvenance(
      source: 'bundled_json',
      adjustmentType: PriceAdjustmentType.macroLevel,
      asOfDate: cutoff,
      firstDate: factorSeries.first.date,
      lastDate: factorSeries.last.date,
      observationCount: factorSeries.length,
      vintageStatus: DataVintageStatus.frozenSnapshot,
      note: 'Bundled Fama-French factor series',
    );
  }
  return SeriesProvenance.summarizeMap(
    bySeries,
    asOfDate: cutoff,
    effectiveAdjustmentOverride: effectiveAdjustmentOverride,
    note: note,
  );
}

class FactorObservation {
  final String date;
  final double mktRf;
  final double smb;
  final double hml;
  final double rmw;
  final double cma;
  final double mom;
  final double rf;

  const FactorObservation({
    required this.date,
    required this.mktRf,
    required this.smb,
    required this.hml,
    required this.rmw,
    required this.cma,
    required this.mom,
    required this.rf,
  });

  factory FactorObservation.fromJson(Map<String, dynamic> json) {
    return FactorObservation(
      date: json['date'] as String,
      mktRf: ((json['mkt_rf'] as num?) ?? 0).toDouble(),
      smb: ((json['smb'] as num?) ?? 0).toDouble(),
      hml: ((json['hml'] as num?) ?? 0).toDouble(),
      rmw: ((json['rmw'] as num?) ?? 0).toDouble(),
      cma: ((json['cma'] as num?) ?? 0).toDouble(),
      mom: ((json['mom'] as num?) ?? 0).toDouble(),
      rf: ((json['rf'] as num?) ?? 0).toDouble(),
    );
  }

  double valueFor(String key) {
    switch (key) {
      case 'mkt_rf':
        return mktRf;
      case 'smb':
        return smb;
      case 'hml':
        return hml;
      case 'rmw':
        return rmw;
      case 'cma':
        return cma;
      case 'mom':
        return mom;
      case 'rf':
        return rf;
      default:
        return 0.0;
    }
  }
}

class AlignedFactorPoint {
  final String date;
  final double fundReturn;
  final double rf;
  final double fundExcess;
  final FactorObservation factors;

  const AlignedFactorPoint({
    required this.date,
    required this.fundReturn,
    required this.rf,
    required this.fundExcess,
    required this.factors,
  });

  double factorValue(String key) => factors.valueFor(key);
}

class AlphaResult {
  final double monthly;
  final double annualized;
  final double stdError;
  final double annualizedStdError;
  final double tStat;
  final double pVal;
  final String stars;

  const AlphaResult({
    required this.monthly,
    required this.annualized,
    required this.stdError,
    required this.annualizedStdError,
    required this.tStat,
    required this.pVal,
    required this.stars,
  });
}

class FactorLoadingResult {
  final String key;
  final String symbol;
  final String name;
  final String colorHex;
  final double beta;
  final double stdError;
  final double tStat;
  final double pVal;
  final String stars;

  const FactorLoadingResult({
    required this.key,
    required this.symbol,
    required this.name,
    required this.colorHex,
    required this.beta,
    required this.stdError,
    required this.tStat,
    required this.pVal,
    required this.stars,
  });
}

class RegressionResult {
  final int sampleSize;
  final int degreesOfFreedom;
  final double rSquared;
  final double adjRSquared;
  final double fStat;
  final double residualStdErr;
  final double annualizedResidualStdErr;
  final double durbinWatson;
  final AlphaResult alpha;
  final List<FactorLoadingResult> loadings;
  final List<String> dates;
  final List<double> actualExcess;
  final List<double> fitted;
  final List<double> residuals;

  const RegressionResult({
    required this.sampleSize,
    required this.degreesOfFreedom,
    required this.rSquared,
    required this.adjRSquared,
    required this.fStat,
    required this.residualStdErr,
    required this.annualizedResidualStdErr,
    required this.durbinWatson,
    required this.alpha,
    required this.loadings,
    required this.dates,
    required this.actualExcess,
    required this.fitted,
    required this.residuals,
  });
}

class RollingRegressionPoint {
  final String date;
  final double alphaAnnualized;
  final double rSquared;
  final Map<String, double> loadings;

  const RollingRegressionPoint({
    required this.date,
    required this.alphaAnnualized,
    required this.rSquared,
    required this.loadings,
  });
}

class FactorAttributionItem {
  final String key;
  final String symbol;
  final String name;
  final String colorHex;
  final double beta;
  final double annualizedFactorReturn;
  final double contribution;

  const FactorAttributionItem({
    required this.key,
    required this.symbol,
    required this.name,
    required this.colorHex,
    required this.beta,
    required this.annualizedFactorReturn,
    required this.contribution,
  });
}

class FactorAttributionResult {
  final double alphaContribution;
  final List<FactorAttributionItem> factors;
  final double totalExplainedAnnualizedReturn;

  const FactorAttributionResult({
    required this.alphaContribution,
    required this.factors,
    required this.totalExplainedAnnualizedReturn,
  });
}

class FactorDataset {
  final Map<String, FactorDefinition> definitions;
  final List<FactorModel> models;
  final List<FactorFund> preloadedFunds;
  final List<FactorObservation> factorSeries;

  const FactorDataset({
    required this.definitions,
    required this.models,
    required this.preloadedFunds,
    required this.factorSeries,
  });

  factory FactorDataset.fromJson(Map<String, dynamic> json) {
    final rawDefs = json['FACTOR_DEFINITIONS'] as Map<String, dynamic>;
    final defs = rawDefs.map(
      (k, v) => MapEntry(k, FactorDefinition.fromJson(v as Map<String, dynamic>)),
    );
    final models = (json['FACTOR_MODELS'] as List)
        .map((e) => FactorModel.fromJson(e as Map<String, dynamic>))
        .toList();
    const bundledProv = SeriesProvenance(
      source: 'bundled_json',
      adjustmentType: PriceAdjustmentType.totalReturnAdj,
      vintageStatus: DataVintageStatus.frozenSnapshot,
      note: 'Bundled historical asset snapshot (monthly adjClose)',
    );
    final funds = (json['PRELOADED_FACTOR_FUNDS'] as List)
        .map(
          (e) => FactorFund.fromJson(
            e as Map<String, dynamic>,
            defaultProvenance: bundledProv,
          ),
        )
        .toList();
    final series = (json['FAMA_FRENCH_FACTORS'] as List)
        .map((e) => FactorObservation.fromJson(e as Map<String, dynamic>))
        .toList();

    return FactorDataset(
      definitions: defs,
      models: models,
      preloadedFunds: funds,
      factorSeries: series,
    );
  }

  static FactorDataset? _cached;

  static Future<FactorDataset> loadFromAssets() async {
    if (_cached != null) return _cached!;
    final raw = await rootBundle.loadString('assets/data/factor_data.json');
    _cached = FactorDataset.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    return _cached!;
  }
}

// -------------------------------------------------------------------
// Matrix Mathematics & Econometric Functions
// -------------------------------------------------------------------

List<List<double>> matrixTranspose(List<List<double>> a) {
  final rows = a.length;
  final cols = a[0].length;
  final result = List.generate(cols, (_) => List<double>.filled(rows, 0.0));
  for (int r = 0; r < rows; r++) {
    for (int c = 0; c < cols; c++) {
      result[c][r] = a[r][c];
    }
  }
  return result;
}

List<List<double>> matrixMultiply(List<List<double>> a, List<List<double>> b) {
  final m = a.length;
  final n = a[0].length;
  final p = b[0].length;
  final result = List.generate(m, (_) => List<double>.filled(p, 0.0));

  for (int i = 0; i < m; i++) {
    for (int k = 0; k < n; k++) {
      final aik = a[i][k];
      for (int j = 0; j < p; j++) {
        result[i][j] += aik * b[k][j];
      }
    }
  }
  return result;
}

List<List<double>> invertMatrix(List<List<double>> a) {
  final n = a.length;
  final m = List.generate(n, (i) {
    final row = List<double>.filled(2 * n, 0.0);
    for (int j = 0; j < n; j++) {
      row[j] = a[i][j];
    }
    row[n + i] = 1.0;
    return row;
  });

  for (int i = 0; i < n; i++) {
    int maxRow = i;
    for (int k = i + 1; k < n; k++) {
      if (m[k][i].abs() > m[maxRow][i].abs()) {
        maxRow = k;
      }
    }
    final temp = m[i];
    m[i] = m[maxRow];
    m[maxRow] = temp;

    final pivot = m[i][i];
    if (pivot.abs() < 1e-12) {
      throw StateError('Matrix is singular or near-singular at pivot row $i');
    }

    final invPivot = 1.0 / pivot;
    for (int j = 0; j < 2 * n; j++) {
      m[i][j] *= invPivot;
    }

    for (int k = 0; k < n; k++) {
      if (k != i) {
        final factor = m[k][i];
        if (factor != 0) {
          for (int j = 0; j < 2 * n; j++) {
            m[k][j] -= factor * m[i][j];
          }
        }
      }
    }
  }

  return m.map((row) => row.sublist(n)).toList();
}

double normalCdf(double x) {
  const a1 = 0.254829592;
  const a2 = -0.284496736;
  const a3 = 1.421413741;
  const a4 = -1.453152027;
  const a5 = 1.061405429;
  const p = 0.3275911;

  final sign = x < 0 ? -1.0 : 1.0;
  final absX = x.abs() / math.sqrt2;
  final t = 1.0 / (1.0 + p * absX);
  final erf = 1.0 -
      (((((a5 * t + a4) * t) + a3) * t + a2) * t + a1) *
          t *
          math.exp(-absX * absX);
  return 0.5 * (1.0 + sign * erf);
}

double tDistPValue(double t, int df) {
  final absT = t.abs();
  if (absT.isNaN || df <= 0) return 1.0;
  final z = absT * (1.0 - 1.0 / (4.0 * math.max(1, df)));
  final p = 2.0 * (1.0 - normalCdf(z));
  return p.clamp(0.0, 1.0);
}

String getSignificanceStars(double pVal) {
  if (pVal < 0.001) return '***';
  if (pVal < 0.01) return '**';
  if (pVal < 0.05) return '*';
  if (pVal < 0.10) return '•';
  return '';
}

List<AlignedFactorPoint> alignFundWithFactors(
  List<MonthlyReturnPoint> fundReturns,
  List<FactorObservation> factorSeries, {
  String? startDate,
  String? endDate,
}) {
  final factorMap = <String, FactorObservation>{};
  for (final f in factorSeries) {
    factorMap[f.date] = f;
  }

  final aligned = <AlignedFactorPoint>[];
  for (final pt in fundReturns) {
    if (startDate != null && pt.date.compareTo(startDate) < 0) continue;
    if (endDate != null && pt.date.compareTo(endDate) > 0) continue;

    final f = factorMap[pt.date];
    if (f != null) {
      aligned.add(
        AlignedFactorPoint(
          date: pt.date,
          fundReturn: pt.ret,
          rf: f.rf,
          fundExcess: pt.ret - f.rf,
          factors: f,
        ),
      );
    }
  }
  return aligned;
}

RegressionResult runMultivariateRegression(
  List<AlignedFactorPoint> alignedData,
  List<String> factorKeys, {
  Map<String, FactorDefinition> definitions = const {},
}) {
  final n = alignedData.length;
  final k = factorKeys.length;

  if (n <= k + 2) {
    throw StateError(
      'Insufficient sample size: $n points for $k factor variables.',
    );
  }

  final x = List.generate(n, (_) => List<double>.filled(k + 1, 0.0));
  final y = List.generate(n, (_) => List<double>.filled(1, 0.0));

  double sumY = 0.0;
  for (int i = 0; i < n; i++) {
    final pt = alignedData[i];
    x[i][0] = 1.0;
    for (int j = 0; j < k; j++) {
      x[i][j + 1] = pt.factorValue(factorKeys[j]);
    }
    y[i][0] = pt.fundExcess;
    sumY += pt.fundExcess;
  }

  final meanY = sumY / n;
  final xt = matrixTranspose(x);
  final xtx = matrixMultiply(xt, x);
  final xtxInv = invertMatrix(xtx);
  final xty = matrixMultiply(xt, y);
  final beta = matrixMultiply(xtxInv, xty);

  double rss = 0.0;
  double tss = 0.0;
  final dates = <String>[];
  final actualList = <double>[];
  final fittedList = <double>[];
  final residualList = <double>[];

  for (int i = 0; i < n; i++) {
    double yHat = beta[0][0];
    for (int j = 0; j < k; j++) {
      yHat += beta[j + 1][0] * x[i][j + 1];
    }
    final err = y[i][0] - yHat;
    dates.add(alignedData[i].date);
    actualList.add(y[i][0]);
    fittedList.add(yHat);
    residualList.add(err);
    rss += err * err;
    final diff = y[i][0] - meanY;
    tss += diff * diff;
  }

  double dwNum = 0.0;
  for (int i = 1; i < n; i++) {
    final d = residualList[i] - residualList[i - 1];
    dwNum += d * d;
  }
  final durbinWatson = rss > 1e-12 ? dwNum / rss : 2.0;

  final df = n - k - 1;
  final s2 = rss / math.max(1, df);
  final residualStdErr = math.sqrt(s2);
  final rSquared = tss > 0 ? math.max(0.0, 1.0 - rss / tss) : 0.0;
  final adjRSquared =
      tss > 0 ? math.max(0.0, 1.0 - (rss / df) / (tss / (n - 1))) : 0.0;
  final fStat = k > 0 && s2 > 0 ? ((tss - rss) / k) / s2 : 0.0;

  final alphaMonthly = beta[0][0];
  final alphaAnnualized = alphaMonthly.abs() > 0.5
      ? alphaMonthly * 12.0
      : (math.pow(math.max(1e-4, 1.0 + alphaMonthly), 12).toDouble() - 1.0);
  final alphaSe = math.sqrt(math.max(0.0, s2 * xtxInv[0][0]));
  final alphaAnnualSe = alphaSe * math.sqrt(12);
  final alphaTStat = alphaSe > 0 ? alphaMonthly / alphaSe : 0.0;
  final alphaPVal = tDistPValue(alphaTStat, df);

  final loadings = <FactorLoadingResult>[];
  for (int j = 0; j < k; j++) {
    final fKey = factorKeys[j];
    final b = beta[j + 1][0];
    final se = math.sqrt(math.max(0.0, s2 * xtxInv[j + 1][j + 1]));
    final tStat = se > 0 ? b / se : 0.0;
    final pVal = tDistPValue(tStat, df);
    final def = definitions[fKey];

    loadings.add(
      FactorLoadingResult(
        key: fKey,
        symbol: def?.symbol ?? fKey.toUpperCase(),
        name: def?.name ?? fKey,
        colorHex: def?.colorHex ?? '#38bdf8',
        beta: b,
        stdError: se,
        tStat: tStat,
        pVal: pVal,
        stars: getSignificanceStars(pVal),
      ),
    );
  }

  return RegressionResult(
    sampleSize: n,
    degreesOfFreedom: df,
    rSquared: rSquared,
    adjRSquared: adjRSquared,
    fStat: fStat,
    residualStdErr: residualStdErr,
    annualizedResidualStdErr: residualStdErr * math.sqrt(12),
    durbinWatson: durbinWatson,
    alpha: AlphaResult(
      monthly: alphaMonthly,
      annualized: alphaAnnualized,
      stdError: alphaSe,
      annualizedStdError: alphaAnnualSe,
      tStat: alphaTStat,
      pVal: alphaPVal,
      stars: getSignificanceStars(alphaPVal),
    ),
    loadings: loadings,
    dates: dates,
    actualExcess: actualList,
    fitted: fittedList,
    residuals: residualList,
  );
}

List<RollingRegressionPoint> runRollingFactorRegression(
  List<AlignedFactorPoint> alignedData,
  List<String> factorKeys, {
  int windowMonths = 36,
  Map<String, FactorDefinition> definitions = const {},
}) {
  if (alignedData.length < windowMonths) return [];

  final results = <RollingRegressionPoint>[];
  for (int i = windowMonths; i <= alignedData.length; i++) {
    final slice = alignedData.sublist(i - windowMonths, i);
    final currentDate = slice.last.date;
    try {
      final reg = runMultivariateRegression(
        slice,
        factorKeys,
        definitions: definitions,
      );
      if (!reg.alpha.annualized.isFinite ||
          reg.alpha.annualized.abs() > 1.5 ||
          reg.loadings.any((l) => !l.beta.isFinite || l.beta.abs() > 10.0)) {
        continue;
      }
      final loadingsMap = <String, double>{
        for (final l in reg.loadings) l.key: l.beta,
      };
      results.add(
        RollingRegressionPoint(
          date: currentDate,
          alphaAnnualized: reg.alpha.annualized,
          rSquared: reg.rSquared,
          loadings: loadingsMap,
        ),
      );
    } catch (_) {
      // Skip singular rolling window
    }
  }
  return results;
}

FactorAttributionResult computeFactorAttribution(
  List<AlignedFactorPoint> alignedData,
  RegressionResult regressionResult,
  List<String> factorKeys,
) {
  final n = alignedData.length;
  if (n == 0) {
    return const FactorAttributionResult(
      alphaContribution: 0,
      factors: [],
      totalExplainedAnnualizedReturn: 0,
    );
  }

  final factorMeans = <String, double>{};
  for (final k in factorKeys) {
    final sum = alignedData.fold<double>(0.0, (acc, pt) => acc + pt.factorValue(k));
    factorMeans[k] = (sum / n) * 12.0;
  }

  final attribution = <FactorAttributionItem>[];
  double totalExplained = regressionResult.alpha.annualized;

  for (final l in regressionResult.loadings) {
    final fMean = factorMeans[l.key] ?? 0.0;
    final contribution = l.beta * fMean;
    totalExplained += contribution;
    attribution.add(
      FactorAttributionItem(
        key: l.key,
        symbol: l.symbol,
        name: l.name,
        colorHex: l.colorHex,
        beta: l.beta,
        annualizedFactorReturn: fMean,
        contribution: contribution,
      ),
    );
  }

  return FactorAttributionResult(
    alphaContribution: regressionResult.alpha.annualized,
    factors: attribution,
    totalExplainedAnnualizedReturn: totalExplained,
  );
}

class FactorStatRow {
  final String key;
  final String symbol;
  final double annualizedReturn;
  final double annualizedVol;
  final double sharpeRatio;

  const FactorStatRow({
    required this.key,
    required this.symbol,
    required this.annualizedReturn,
    required this.annualizedVol,
    required this.sharpeRatio,
  });
}

class FactorStatsResult {
  final int sampleMonths;
  final String startDate;
  final String endDate;
  final List<FactorStatRow> rows;
  final List<List<double>> correlationMatrix;

  const FactorStatsResult({
    required this.sampleMonths,
    required this.startDate,
    required this.endDate,
    required this.rows,
    required this.correlationMatrix,
  });
}

FactorStatsResult? computeFactorStatistics(
  List<FactorObservation> factorSeries,
  List<String> factorKeys, {
  Map<String, FactorDefinition> definitions = const {},
  int? maxMonths,
}) {
  if (factorSeries.length < 2 || factorKeys.isEmpty) return null;
  final filtered = (maxMonths != null && factorSeries.length > maxMonths)
      ? factorSeries.sublist(factorSeries.length - maxMonths)
      : factorSeries;
  final n = filtered.length;
  final k = factorKeys.length;

  final seriesByFactor = <List<double>>[];
  final means = <double>[];
  final rows = <FactorStatRow>[];

  for (final fk in factorKeys) {
    final vals = [for (final f in filtered) f.valueFor(fk)];
    final meanMo = vals.reduce((a, b) => a + b) / n;
    final variance = vals.fold<double>(0.0, (s, v) => s + (v - meanMo) * (v - meanMo)) / (n - 1);
    final annRet = math.pow(1.0 + meanMo, 12).toDouble() - 1.0;
    final annVol = math.sqrt(math.max(0.0, variance)) * math.sqrt(12.0);
    final sharpe = annVol > 1e-6 ? annRet / annVol : 0.0;

    seriesByFactor.add(vals);
    means.add(meanMo);
    rows.add(FactorStatRow(
      key: fk,
      symbol: definitions[fk]?.symbol ?? fk.toUpperCase(),
      annualizedReturn: annRet,
      annualizedVol: annVol,
      sharpeRatio: sharpe,
    ));
  }

  final matrix = List.generate(k, (_) => List<double>.filled(k, 0.0));
  for (int i = 0; i < k; i++) {
    for (int j = i; j < k; j++) {
      if (i == j) {
        matrix[i][j] = 1.0;
      } else {
        double cov = 0.0;
        double v1 = 0.0;
        double v2 = 0.0;
        for (int t = 0; t < n; t++) {
          final d1 = seriesByFactor[i][t] - means[i];
          final d2 = seriesByFactor[j][t] - means[j];
          cov += d1 * d2;
          v1 += d1 * d1;
          v2 += d2 * d2;
        }
        final denom = math.sqrt(v1 * v2);
        final corr = denom > 1e-12 ? (cov / denom).clamp(-1.0, 1.0) : 0.0;
        matrix[i][j] = corr;
        matrix[j][i] = corr;
      }
    }
  }

  return FactorStatsResult(
    sampleMonths: n,
    startDate: filtered.first.date,
    endDate: filtered.last.date,
    rows: rows,
    correlationMatrix: matrix,
  );
}

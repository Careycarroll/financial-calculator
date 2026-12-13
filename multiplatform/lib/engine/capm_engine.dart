import 'dart:math' as math;
import 'factor_engine.dart';

class AlignedReturnPair {
  final String date;
  final double rFund;
  final double rBench;

  const AlignedReturnPair({
    required this.date,
    required this.rFund,
    required this.rBench,
  });
}

class CapmRegressionStats {
  final int n;
  final double beta;
  final double monthlyAlpha;
  final double annualizedAlpha;
  final double rSquared;
  final double correlation;
  final double stdError;
  final double trackingError;

  const CapmRegressionStats({
    required this.n,
    required this.beta,
    required this.monthlyAlpha,
    required this.annualizedAlpha,
    required this.rSquared,
    required this.correlation,
    required this.stdError,
    required this.trackingError,
  });
}

class RiskMetricsResult {
  final double cagr;
  final double annualVolatility;
  final double sharpeRatio;
  final double sortinoRatio;
  final double treynorRatio;
  final double calmarRatio;
  final double maxDrawdown;

  const RiskMetricsResult({
    required this.cagr,
    required this.annualVolatility,
    required this.sharpeRatio,
    required this.sortinoRatio,
    required this.treynorRatio,
    required this.calmarRatio,
    required this.maxDrawdown,
  });
}

class DualBetaCaptureResult {
  final double upCapture;
  final double downCapture;
  final double captureRatio;
  final double upBeta;
  final double downBeta;

  const DualBetaCaptureResult({
    required this.upCapture,
    required this.downCapture,
    required this.captureRatio,
    required this.upBeta,
    required this.downBeta,
  });
}

class FundCapmAnalysis {
  final FactorFund fund;
  final CapmRegressionStats capm;
  final RiskMetricsResult risk;
  final DualBetaCaptureResult capture;

  const FundCapmAnalysis({
    required this.fund,
    required this.capm,
    required this.risk,
    required this.capture,
  });
}

List<AlignedReturnPair> alignFundAndBenchmark(
  List<MonthlyReturnPoint> fundReturns,
  List<MonthlyReturnPoint> benchReturns, {
  int? maxMonths,
}) {
  final benchMap = <String, double>{
    for (final b in benchReturns) b.date: b.ret,
  };

  final pairs = <AlignedReturnPair>[];
  for (final f in fundReturns) {
    final bRet = benchMap[f.date];
    if (bRet != null) {
      pairs.add(AlignedReturnPair(date: f.date, rFund: f.ret, rBench: bRet));
    }
  }
  pairs.sort((a, b) => a.date.compareTo(b.date));
  if (maxMonths != null && pairs.length > maxMonths) {
    return pairs.sublist(pairs.length - maxMonths);
  }
  return pairs;
}

CapmRegressionStats runCapmRegression(
  List<AlignedReturnPair> pairs, {
  double annualRf = 0.0,
}) {
  final n = pairs.length;
  if (n < 3) {
    return CapmRegressionStats(
      n: n,
      beta: 0,
      monthlyAlpha: 0,
      annualizedAlpha: 0,
      rSquared: 0,
      correlation: 0,
      stdError: 0,
      trackingError: 0,
    );
  }

  final monthlyRf = annualRf / 12.0;
  final xVals = <double>[];
  final yVals = <double>[];
  double sumX = 0.0;
  double sumY = 0.0;

  for (final p in pairs) {
    final x = p.rBench - monthlyRf;
    final y = p.rFund - monthlyRf;
    xVals.add(x);
    yVals.add(y);
    sumX += x;
    sumY += y;
  }

  final meanX = sumX / n;
  final meanY = sumY / n;

  double covXY = 0.0;
  double varX = 0.0;
  double varY = 0.0;
  for (int i = 0; i < n; i++) {
    final dx = xVals[i] - meanX;
    final dy = yVals[i] - meanY;
    covXY += dx * dy;
    varX += dx * dx;
    varY += dy * dy;
  }

  final beta = varX > 1e-12 ? covXY / varX : 0.0;
  final monthlyAlpha = meanY - beta * meanX;
  final annualizedAlpha = math.pow(1.0 + monthlyAlpha, 12).toDouble() - 1.0;

  final denom = math.sqrt(varX * varY);
  final correlation = denom > 1e-12 ? (covXY / denom).clamp(-1.0, 1.0) : 0.0;
  final rSquared = correlation * correlation;

  double sse = 0.0;
  for (int i = 0; i < n; i++) {
    final predictedY = monthlyAlpha + beta * xVals[i];
    final res = yVals[i] - predictedY;
    sse += res * res;
  }
  final df = math.max(1, n - 2);
  final stdError = math.sqrt(sse / df) * math.sqrt(12.0);

  double diffSum = 0.0;
  double diffSqSum = 0.0;
  for (final p in pairs) {
    final d = p.rFund - p.rBench;
    diffSum += d;
    diffSqSum += d * d;
  }
  final meanDiff = diffSum / n;
  final varDiff = n > 1 ? (diffSqSum - n * meanDiff * meanDiff) / (n - 1) : 0.0;
  final trackingError = math.sqrt(math.max(0.0, varDiff)) * math.sqrt(12.0);

  return CapmRegressionStats(
    n: n,
    beta: beta,
    monthlyAlpha: monthlyAlpha,
    annualizedAlpha: annualizedAlpha,
    rSquared: rSquared,
    correlation: correlation,
    stdError: stdError,
    trackingError: trackingError,
  );
}

RiskMetricsResult computeRiskMetrics(
  List<double> returns, {
  double annualRf = 0.0,
  double beta = 1.0,
}) {
  final n = returns.length;
  if (n < 2) {
    return const RiskMetricsResult(
      cagr: 0,
      annualVolatility: 0,
      sharpeRatio: 0,
      sortinoRatio: 0,
      treynorRatio: 0,
      calmarRatio: 0,
      maxDrawdown: 0,
    );
  }

  final monthlyRf = annualRf / 12.0;
  double compound = 1.0;
  for (final r in returns) {
    compound *= (1.0 + r);
  }
  final years = n / 12.0;
  final cagr = years > 0 ? math.pow(math.max(1e-9, compound), 1.0 / years).toDouble() - 1.0 : 0.0;

  final meanR = returns.reduce((a, b) => a + b) / n;
  final variance = returns.fold<double>(0.0, (acc, r) => acc + math.pow(r - meanR, 2)) / (n - 1);
  final annualVolatility = math.sqrt(math.max(0.0, variance)) * math.sqrt(12.0);

  final excessReturn = cagr - annualRf;
  final sharpeRatio = annualVolatility > 1e-6 ? excessReturn / annualVolatility : 0.0;

  final downsideVariance = returns.fold<double>(0.0, (acc, r) {
        final d = math.min(0.0, r - monthlyRf);
        return acc + d * d;
      }) /
      n;
  final downsideDev = math.sqrt(downsideVariance) * math.sqrt(12.0);
  final sortinoRatio = downsideDev > 1e-6 ? excessReturn / downsideDev : 0.0;
  final treynorRatio = beta.abs() > 1e-4 ? excessReturn / beta : 0.0;

  double peak = 1.0;
  double currentVal = 1.0;
  double maxDrawdown = 0.0;
  for (final r in returns) {
    currentVal *= (1.0 + r);
    if (currentVal > peak) peak = currentVal;
    final dd = (currentVal - peak) / peak;
    if (dd < maxDrawdown) maxDrawdown = dd;
  }

  final calmarRatio = maxDrawdown.abs() > 1e-4 ? excessReturn / maxDrawdown.abs() : 0.0;

  return RiskMetricsResult(
    cagr: cagr,
    annualVolatility: annualVolatility,
    sharpeRatio: sharpeRatio,
    sortinoRatio: sortinoRatio,
    treynorRatio: treynorRatio,
    calmarRatio: calmarRatio,
    maxDrawdown: maxDrawdown,
  );
}

DualBetaCaptureResult computeDualBetaAndCapture(List<AlignedReturnPair> pairs) {
  final upPairs = pairs.where((p) => p.rBench > 0).toList();
  final downPairs = pairs.where((p) => p.rBench < 0).toList();

  double compoundGeo(List<double> rets) {
    if (rets.isEmpty) return 0.0;
    double c = 1.0;
    for (final r in rets) {
      c *= (1.0 + r);
    }
    return math.pow(math.max(1e-9, c), 12.0 / rets.length).toDouble() - 1.0;
  }

  double upCapture = 0.0;
  if (upPairs.isNotEmpty) {
    final fUp = compoundGeo(upPairs.map((p) => p.rFund).toList());
    final bUp = compoundGeo(upPairs.map((p) => p.rBench).toList());
    if (bUp.abs() > 1e-6) upCapture = (fUp / bUp) * 100.0;
  }

  double downCapture = 0.0;
  if (downPairs.isNotEmpty) {
    final fDown = compoundGeo(downPairs.map((p) => p.rFund).toList());
    final bDown = compoundGeo(downPairs.map((p) => p.rBench).toList());
    if (bDown.abs() > 1e-6) downCapture = (fDown / bDown) * 100.0;
  }

  final captureRatio = downCapture.abs() > 1e-4 ? upCapture / downCapture : 0.0;
  final upBeta = upPairs.length >= 3 ? runCapmRegression(upPairs).beta : 0.0;
  final downBeta = downPairs.length >= 3 ? runCapmRegression(downPairs).beta : 0.0;

  return DualBetaCaptureResult(
    upCapture: upCapture,
    downCapture: downCapture,
    captureRatio: captureRatio,
    upBeta: upBeta,
    downBeta: downBeta,
  );
}

FundCapmAnalysis? analyzeFundCapm(
  FactorFund fund,
  FactorFund benchmark, {
  double annualRf = 0.03,
  int? maxMonths,
}) {
  final pairs = alignFundAndBenchmark(
    fund.returns,
    benchmark.returns,
    maxMonths: maxMonths,
  );
  if (pairs.length < 3) return null;

  final capm = runCapmRegression(pairs, annualRf: annualRf);
  final risk = computeRiskMetrics(
    pairs.map((p) => p.rFund).toList(),
    annualRf: annualRf,
    beta: capm.beta,
  );
  final capture = computeDualBetaAndCapture(pairs);

  return FundCapmAnalysis(
    fund: fund,
    capm: capm,
    risk: risk,
    capture: capture,
  );
}

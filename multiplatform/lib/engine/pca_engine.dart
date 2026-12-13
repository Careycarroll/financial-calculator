import 'dart:math' as math;
import 'factor_engine.dart';

enum PcaMatrixMode { correlation, covariance }

class PcaResult {
  final PcaMatrixMode mode;
  final List<String> tickers;
  final int sampleMonths;
  final List<List<double>> covMatrix;
  final List<List<double>> corrMatrix;
  final List<double> eigenvalues;
  final List<List<double>> eigenvectors;
  final List<double> varianceRatios;
  final List<double> cumulativeRatios;
  final List<List<double>> loadings;
  final int kaiserCount;

  const PcaResult({
    required this.mode,
    required this.tickers,
    required this.sampleMonths,
    required this.covMatrix,
    required this.corrMatrix,
    required this.eigenvalues,
    required this.eigenvectors,
    required this.varianceRatios,
    required this.cumulativeRatios,
    required this.loadings,
    required this.kaiserCount,
  });

  double get pc1Pct => varianceRatios.isNotEmpty ? varianceRatios[0] * 100 : 0;
  double get pc2Pct => varianceRatios.length > 1 ? varianceRatios[1] * 100 : 0;
  double get top3Pct {
    if (cumulativeRatios.isEmpty) return 0;
    return cumulativeRatios[math.min(cumulativeRatios.length - 1, 2)] * 100;
  }
}

class JacobiResult {
  final List<double> eigenvalues;
  final List<List<double>> eigenvectors;

  const JacobiResult({required this.eigenvalues, required this.eigenvectors});
}

JacobiResult jacobiEigenvalues(
  List<List<double>> a, {
  int maxSweeps = 50,
  double tol = 1e-12,
}) {
  final k = a.length;
  if (k == 0) return const JacobiResult(eigenvalues: [], eigenvectors: []);
  if (k == 1) {
    return JacobiResult(
      eigenvalues: [a[0][0]],
      eigenvectors: [
        [1.0],
      ],
    );
  }

  final s = [for (final row in a) List<double>.from(row)];
  final v = List.generate(
    k,
    (r) => List.generate(k, (c) => r == c ? 1.0 : 0.0),
  );

  for (int sweep = 0; sweep < maxSweeps; sweep++) {
    double maxOffDiag = 0.0;
    for (int i = 0; i < k - 1; i++) {
      for (int j = i + 1; j < k; j++) {
        maxOffDiag = math.max(maxOffDiag, s[i][j].abs());
      }
    }
    if (maxOffDiag < tol) break;

    for (int p = 0; p < k - 1; p++) {
      for (int q = p + 1; q < k; q++) {
        final spq = s[p][q];
        if (spq.abs() < tol) continue;

        final spp = s[p][p];
        final sqq = s[q][q];
        final theta = (sqq - spp) / (2.0 * spq);
        final signTheta = theta >= 0 ? 1.0 : -1.0;
        final t = signTheta / (theta.abs() + math.sqrt(theta * theta + 1.0));
        final c = 1.0 / math.sqrt(t * t + 1.0);
        final sinVal = t * c;
        final tau = sinVal / (1.0 + c);

        s[p][p] = spp - t * spq;
        s[q][q] = sqq + t * spq;
        s[p][q] = 0.0;
        s[q][p] = 0.0;

        for (int i = 0; i < k; i++) {
          if (i != p && i != q) {
            final sip = s[i][p];
            final siq = s[i][q];
            s[i][p] = sip - sinVal * (siq + tau * sip);
            s[p][i] = s[i][p];
            s[i][q] = siq + sinVal * (sip - tau * siq);
            s[q][i] = s[i][q];
          }
        }

        for (int i = 0; i < k; i++) {
          final vip = v[i][p];
          final viq = v[i][q];
          v[i][p] = vip - sinVal * (viq + tau * vip);
          v[i][q] = viq + sinVal * (vip - tau * viq);
        }
      }
    }
  }

  final rawEvals = [for (int i = 0; i < k; i++) math.max(0.0, s[i][i])];
  final indices = List.generate(k, (i) => i)
    ..sort((x, y) => rawEvals[y].compareTo(rawEvals[x]));

  final sortedEvals = [for (final idx in indices) rawEvals[idx]];
  final sortedEvecs = List.generate(k, (_) => List<double>.filled(k, 0.0));
  for (int col = 0; col < k; col++) {
    final orig = indices[col];
    for (int row = 0; row < k; row++) {
      sortedEvecs[row][col] = v[row][orig];
    }
  }

  // Consistent sign convention: largest magnitude element in each eigenvector is positive
  for (int col = 0; col < k; col++) {
    double maxAbs = 0.0;
    double sign = 1.0;
    for (int row = 0; row < k; row++) {
      final absVal = sortedEvecs[row][col].abs();
      if (absVal > maxAbs) {
        maxAbs = absVal;
        sign = sortedEvecs[row][col] >= 0 ? 1.0 : -1.0;
      }
    }
    if (sign < 0) {
      for (int row = 0; row < k; row++) {
        sortedEvecs[row][col] = -sortedEvecs[row][col];
      }
    }
  }

  return JacobiResult(eigenvalues: sortedEvals, eigenvectors: sortedEvecs);
}

PcaResult runPrincipalComponentAnalysis(
  List<FactorFund> funds, {
  PcaMatrixMode mode = PcaMatrixMode.correlation,
  int? maxMonths,
}) {
  if (funds.length < 2) {
    throw StateError('PCA requires at least 2 active funds.');
  }

  // Align on common dates
  final maps = [
    for (final f in funds) {for (final r in f.returns) r.date: r.ret},
  ];
  var commonDates = maps.first.keys
      .where((d) => maps.every((m) => m.containsKey(d)))
      .toList()
    ..sort();

  if (maxMonths != null && commonDates.length > maxMonths) {
    commonDates = commonDates.sublist(commonDates.length - maxMonths);
  }

  final t = commonDates.length;
  final k = funds.length;
  if (t < 6) {
    throw StateError('Need at least 6 overlapping months across selected funds (found $t).');
  }

  final series = [
    for (int i = 0; i < k; i++) [for (final d in commonDates) maps[i][d]!],
  ];
  final means = [
    for (final s in series) s.reduce((a, b) => a + b) / t,
  ];

  final cov = List.generate(k, (_) => List<double>.filled(k, 0.0));
  final stdDevs = List<double>.filled(k, 0.0);

  for (int i = 0; i < k; i++) {
    for (int j = i; j < k; j++) {
      double sum = 0.0;
      for (int m = 0; m < t; m++) {
        sum += (series[i][m] - means[i]) * (series[j][m] - means[j]);
      }
      final val = sum / (t - 1);
      cov[i][j] = val;
      cov[j][i] = val;
    }
    stdDevs[i] = math.sqrt(math.max(0.0, cov[i][i]));
  }

  final corr = List.generate(k, (_) => List<double>.filled(k, 0.0));
  for (int i = 0; i < k; i++) {
    for (int j = 0; j < k; j++) {
      if (i == j) {
        corr[i][j] = 1.0;
      } else {
        final denom = stdDevs[i] * stdDevs[j];
        corr[i][j] = denom > 1e-12 ? (cov[i][j] / denom).clamp(-1.0, 1.0) : 0.0;
      }
    }
  }

  final target = mode == PcaMatrixMode.correlation ? corr : cov;
  final jacobi = jacobiEigenvalues(target);

  final totalVar = jacobi.eigenvalues.fold<double>(0.0, (a, b) => a + b);
  final varRatios = <double>[];
  final cumRatios = <double>[];
  double cum = 0.0;
  for (final ev in jacobi.eigenvalues) {
    final r = totalVar > 0 ? ev / totalVar : 1.0 / k;
    cum += r;
    varRatios.add(r);
    cumRatios.add(math.min(1.0, cum));
  }

  final loadings = List.generate(k, (_) => List<double>.filled(k, 0.0));
  for (int i = 0; i < k; i++) {
    for (int pc = 0; pc < k; pc++) {
      final val = jacobi.eigenvectors[i][pc] * math.sqrt(math.max(0.0, jacobi.eigenvalues[pc]));
      loadings[i][pc] = mode == PcaMatrixMode.correlation ? val.clamp(-1.0, 1.0) : val;
    }
  }

  final kaiser = mode == PcaMatrixMode.correlation
      ? jacobi.eigenvalues.where((e) => e >= 1.0).length
      : varRatios.where((r) => r >= 1.0 / k).length;

  return PcaResult(
    mode: mode,
    tickers: [for (final f in funds) f.ticker],
    sampleMonths: t,
    covMatrix: cov,
    corrMatrix: corr,
    eigenvalues: jacobi.eigenvalues,
    eigenvectors: jacobi.eigenvectors,
    varianceRatios: varRatios,
    cumulativeRatios: cumRatios,
    loadings: loadings,
    kaiserCount: math.max(1, kaiser),
  );
}

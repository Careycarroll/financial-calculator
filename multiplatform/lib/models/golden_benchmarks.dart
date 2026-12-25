/// A built-in reference dataset with independently verifiable expected metrics
/// for validating calculation engines (#251).
class GoldenBenchmark {
  final String id;
  final String name;
  final String description;
  final String source;
  final Map<String, dynamic> inputs;
  final Map<String, double> expectedMetrics;
  final Map<String, double> tolerances;

  const GoldenBenchmark({
    required this.id,
    required this.name,
    required this.description,
    required this.source,
    required this.inputs,
    required this.expectedMetrics,
    required this.tolerances,
  });

  /// Verifies [actualMetrics] against [expectedMetrics] within [tolerances].
  /// Returns a map of metric names that failed with human-readable details.
  Map<String, String> verify(Map<String, double> actualMetrics) {
    final failures = <String, String>{};
    for (final entry in expectedMetrics.entries) {
      final metric = entry.key;
      final expected = entry.value;
      final tol = tolerances[metric] ?? 0.005;
      final actual = actualMetrics[metric];
      if (actual == null) {
        failures[metric] = 'Missing metric "$metric" (expected $expected).';
        continue;
      }
      if (!actual.isFinite || (actual - expected).abs() > tol) {
        failures[metric] =
            'Expected $expected (±$tol), got $actual (|Δ|=${(actual - expected).abs()}).';
      }
    }
    return failures;
  }
}

/// Collection of built-in textbook and reference benchmark datasets (#251).
abstract final class GoldenBenchmarks {
  /// Exact-fit single-factor CAPM dataset (`beta = 1.2`, `alpha = 0.0`, `R² = 1.0`).
  static const GoldenBenchmark textbookCapm = GoldenBenchmark(
    id: 'textbook_capm_exact',
    name: 'Textbook CAPM (Exact Fit)',
    description:
        'Synthetic 6-period excess return series with exact linear relationship '
        'Rp - Rf = 1.2 * (Rm - Rf) so CAPM/regression engines must recover '
        'beta=1.20, alpha=0.00, rSquared=1.00.',
    source: 'Internal textbook identity',
    inputs: {
      'riskFreeRate': 0.02,
      'marketExcessReturns': [-0.05, -0.02, 0.01, 0.03, 0.06, 0.09],
      'portfolioExcessReturns': [-0.06, -0.024, 0.012, 0.036, 0.072, 0.108],
    },
    expectedMetrics: {
      'beta': 1.2,
      'alpha': 0.0,
      'rSquared': 1.0,
    },
    tolerances: {
      'beta': 1e-6,
      'alpha': 1e-6,
      'rSquared': 1e-6,
    },
  );

  /// Compact 3-factor textbook table for independent multi-factor checks.
  static const GoldenBenchmark famaFrenchMini = GoldenBenchmark(
    id: 'fama_french_3f_mini',
    name: 'Fama-French 3-Factor (Miniature)',
    description:
        'Synthetic 6-period factor return matrix where portfolio excess return '
        '= 1.0*MktRF + 0.5*SMB - 0.3*HML with zero residual.',
    source: 'Fama & French (1993) factor model identity',
    inputs: {
      'mktRf': [0.02, -0.03, 0.04, 0.01, -0.01, 0.05],
      'smb': [0.01, 0.02, -0.01, 0.00, 0.03, -0.02],
      'hml': [-0.01, 0.01, 0.02, -0.02, 0.01, 0.00],
      'portfolioExcessReturns': [0.028, -0.023, 0.029, 0.016, 0.002, 0.04],
    },
    expectedMetrics: {
      'betaMkt': 1.0,
      'betaSmb': 0.5,
      'betaHml': -0.3,
      'alpha': 0.0,
    },
    tolerances: {
      'betaMkt': 1e-6,
      'betaSmb': 1e-6,
      'betaHml': 1e-6,
      'alpha': 1e-6,
    },
  );

  /// Equal-volatility two-asset correlation identity for portfolio math checks.
  static const GoldenBenchmark twoAssetZeroCorr = GoldenBenchmark(
    id: 'two_asset_50_50_zero_corr',
    name: '50/50 Two-Asset (Zero Correlation)',
    description:
        'Two assets with 10% expected return, 20% volatility, and 0.0 correlation '
        'at 50/50 weights produce 10.0% return and 14.1421% portfolio volatility '
        '(0.20 / sqrt(2)).',
    source: 'Markowitz (1952) portfolio variance identity',
    inputs: {
      'weights': [0.5, 0.5],
      'expectedReturns': [0.10, 0.10],
      'volatilities': [0.20, 0.20],
      'correlation': 0.0,
      'riskFreeRate': 0.02,
    },
    expectedMetrics: {
      'annualReturn': 0.10,
      'volatility': 0.141421356,
      'sharpe': 0.565685425,
    },
    tolerances: {
      'annualReturn': 1e-6,
      'volatility': 1e-6,
      'sharpe': 1e-5,
    },
  );

  static const List<GoldenBenchmark> all = [
    textbookCapm,
    famaFrenchMini,
    twoAssetZeroCorr,
  ];

  static GoldenBenchmark? byId(String id) {
    for (final b in all) {
      if (b.id == id) return b;
    }
    return null;
  }
}

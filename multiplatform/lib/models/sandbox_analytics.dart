import 'dart:math' as math;

import 'assumption_auditor.dart';
import 'what_if_sandbox.dart';

/// Result of evaluating a [ScenarioPolicy] against a single [SandboxBranch].
class PolicyEvaluation {
  final String policyId;
  final String label;
  final String branchId;
  final bool passed;
  final String detail;

  const PolicyEvaluation({
    required this.policyId,
    required this.label,
    required this.branchId,
    required this.passed,
    required this.detail,
  });

  Map<String, dynamic> toJson() => {
        'policyId': policyId,
        'label': label,
        'branchId': branchId,
        'passed': passed,
        'detail': detail,
      };
}

/// Automated investment-committee guardrail rule checked across sandbox branches.
class ScenarioPolicy {
  final String id;
  final String label;
  final String? metric;
  final double? minValue;
  final double? maxValue;
  final bool requireSafeForAutomation;

  const ScenarioPolicy({
    required this.id,
    required this.label,
    this.metric,
    this.minValue,
    this.maxValue,
    this.requireSafeForAutomation = false,
  });

  PolicyEvaluation evaluate(SandboxBranch branch) {
    if (requireSafeForAutomation) {
      final audit = AssumptionAuditor.audit(branch.envelope);
      if (!audit.safeForAutomation) {
        return PolicyEvaluation(
          policyId: id,
          label: label,
          branchId: branch.id,
          passed: false,
          detail: 'Blocked by critical AssumptionAuditor flag(s).',
        );
      }
      if (metric == null) {
        return PolicyEvaluation(
          policyId: id,
          label: label,
          branchId: branch.id,
          passed: true,
          detail: 'No critical audit flags.',
        );
      }
    }

    final raw = branch.envelope.outputs?[metric];
    if (raw is! num || !raw.isFinite) {
      return PolicyEvaluation(
        policyId: id,
        label: label,
        branchId: branch.id,
        passed: false,
        detail: 'Missing or non-finite output "$metric".',
      );
    }

    final value = raw.toDouble();
    if (minValue != null && value < minValue!) {
      return PolicyEvaluation(
        policyId: id,
        label: label,
        branchId: branch.id,
        passed: false,
        detail: '$metric=${value.toStringAsFixed(4)} < min $minValue.',
      );
    }
    if (maxValue != null && value > maxValue!) {
      return PolicyEvaluation(
        policyId: id,
        label: label,
        branchId: branch.id,
        passed: false,
        detail: '$metric=${value.toStringAsFixed(4)} > max $maxValue.',
      );
    }
    return PolicyEvaluation(
      policyId: id,
      label: label,
      branchId: branch.id,
      passed: true,
      detail: '$metric=${value.toStringAsFixed(4)} within bounds.',
    );
  }
}

/// Probability-weighted outcome matrix computed across [WhatIfSandbox] branches.
class WeightedScenarioReport {
  final String metric;
  final double expectedValue;
  final double weightedStdDev;
  final double minOutcome;
  final double maxOutcome;
  final Map<String, double> normalizedWeights;
  final Map<String, double> regretByBranch;

  const WeightedScenarioReport({
    required this.metric,
    required this.expectedValue,
    required this.weightedStdDev,
    required this.minOutcome,
    required this.maxOutcome,
    required this.normalizedWeights,
    required this.regretByBranch,
  });

  /// Computes probability-weighted statistics for [metric] using
  /// [branchWeights] (automatically normalized to sum to 1.0).
  static WeightedScenarioReport compute(
    WhatIfSandbox sandbox, {
    required String metric,
    required Map<String, double> branchWeights,
  }) {
    final active = <({SandboxBranch branch, double weight, double value})>[];
    var totalWeight = 0.0;

    for (final entry in branchWeights.entries) {
      if (entry.value <= 0) continue;
      final branch = sandbox.byId(entry.key);
      if (branch == null) continue;
      final raw = branch.envelope.outputs?[metric];
      if (raw is! num || !raw.isFinite) continue;
      active.add((
        branch: branch,
        weight: entry.value,
        value: raw.toDouble(),
      ));
      totalWeight += entry.value;
    }

    if (active.isEmpty || totalWeight <= 0) {
      throw StateError(
        'No weighted branches have finite output "$metric".',
      );
    }

    final normWeights = <String, double>{};
    var expected = 0.0;
    var minVal = double.infinity;
    var maxVal = double.negativeInfinity;

    for (final item in active) {
      final w = item.weight / totalWeight;
      normWeights[item.branch.id] = w;
      expected += w * item.value;
      if (item.value < minVal) minVal = item.value;
      if (item.value > maxVal) maxVal = item.value;
    }

    var variance = 0.0;
    final regret = <String, double>{};
    for (final item in active) {
      final w = normWeights[item.branch.id]!;
      final diff = item.value - expected;
      variance += w * diff * diff;
      regret[item.branch.id] = maxVal - item.value;
    }

    return WeightedScenarioReport(
      metric: metric,
      expectedValue: expected,
      weightedStdDev: math.sqrt(variance),
      minOutcome: minVal,
      maxOutcome: maxVal,
      normalizedWeights: normWeights,
      regretByBranch: regret,
    );
  }
}

/// Named macro/historical shock preset that applies coordinated input overrides
/// when forking a [WhatIfSandbox] branch.
class RegimeShockPreset {
  final String id;
  final String name;
  final String description;
  final Map<String, dynamic> inputOverrides;

  const RegimeShockPreset({
    required this.id,
    required this.name,
    required this.description,
    required this.inputOverrides,
  });
}

abstract final class RegimeShockPresets {
  static const gfc2008 = RegimeShockPreset(
    id: 'gfc_2008',
    name: '2008 GFC Stress',
    description: 'Severe equity drawdown with elevated volatility.',
    inputOverrides: {
      'expectedReturn': -0.02,
      'annualVolatility': 0.32,
      'fixedInflationRate': 0.015,
    },
  );

  static const rateShock2022 = RegimeShockPreset(
    id: 'rate_shock_2022',
    name: '2022 Rate Shock',
    description: 'High inflation with tighter financial conditions.',
    inputOverrides: {
      'expectedReturn': 0.04,
      'annualVolatility': 0.22,
      'fixedInflationRate': 0.06,
    },
  );

  static const stagflation1970s = RegimeShockPreset(
    id: 'stagflation_1970s',
    name: '1970s Stagflation',
    description: 'Persistent high inflation and muted real growth.',
    inputOverrides: {
      'expectedReturn': 0.05,
      'annualVolatility': 0.24,
      'fixedInflationRate': 0.075,
    },
  );

  static const lostDecade = RegimeShockPreset(
    id: 'lost_decade',
    name: 'Lost Decade (Flat)',
    description: 'Prolonged low-return environment with moderate volatility.',
    inputOverrides: {
      'expectedReturn': 0.01,
      'annualVolatility': 0.20,
      'fixedInflationRate': 0.025,
    },
  );

  static const List<RegimeShockPreset> all = [
    gfc2008,
    rateShock2022,
    stagflation1970s,
    lostDecade,
  ];
}

/// Pure-Dart bisection solver that finds the input breakpoint where a metric
/// crosses [threshold] ("What breaks this plan?").
abstract final class BreakpointSolver {
  static double? solve({
    required double low,
    required double high,
    required double threshold,
    required double Function(double input) evaluate,
    double tolerance = 1e-4,
    int maxIterations = 60,
  }) {
    var lo = low;
    var hi = high;
    final fLo = evaluate(lo) - threshold;
    final fHi = evaluate(hi) - threshold;
    if (!fLo.isFinite || !fHi.isFinite) return null;
    if (fLo == 0) return lo;
    if (fHi == 0) return hi;
    if ((fLo > 0 && fHi > 0) || (fLo < 0 && fHi < 0)) return null;

    for (var i = 0; i < maxIterations; i++) {
      final mid = (lo + hi) / 2.0;
      final fMid = evaluate(mid) - threshold;
      if (!fMid.isFinite) return null;
      if (fMid.abs() <= tolerance || (hi - lo).abs() <= tolerance) {
        return mid;
      }
      if ((fLo > 0 && fMid > 0) || (fLo < 0 && fMid < 0)) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return (lo + hi) / 2.0;
  }
}

import 'package:flutter_test/flutter_test.dart';

import 'package:financial_calculator/models/sandbox_analytics.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:financial_calculator/models/what_if_sandbox.dart';

void main() {
  group('SandboxAnalytics', () {
    test('computes probability-weighted expected value, spread, and regret', () {
      final base = ToolIoEnvelope.now(
        tool: 'monte_carlo',
        seed: 1,
        inputs: const {'expectedReturn': 0.07},
        outputs: const {'medianEndingBalance': 100.0},
      );
      final sandbox = WhatIfSandbox.fromBase(base);
      final bear = sandbox.fork(
        name: 'Bear',
        inputOverrides: RegimeShockPresets.gfc2008.inputOverrides,
      );
      final bull = sandbox.fork(
        name: 'Bull',
        inputOverrides: const {'expectedReturn': 0.10},
      );
      sandbox.updateBranchOutputs(bear.id, const {'medianEndingBalance': 50.0});
      sandbox.updateBranchOutputs(bull.id, const {'medianEndingBalance': 150.0});

      final report = WeightedScenarioReport.compute(
        sandbox,
        metric: 'medianEndingBalance',
        branchWeights: {
          sandbox.baseBranch.id: 0.6,
          bear.id: 0.2,
          bull.id: 0.2,
        },
      );

      expect(report.expectedValue, closeTo(100.0, 1e-9));
      expect(report.minOutcome, 50.0);
      expect(report.maxOutcome, 150.0);
      expect(report.regretByBranch[bear.id], 100.0);
      expect(report.regretByBranch[bull.id], 0.0);
    });

    test('evaluates IC policies including audit safety and metric bounds', () {
      final env = ToolIoEnvelope.now(
        tool: 'monte_carlo',
        seed: 42,
        inputs: const {'expectedReturn': 0.07},
        outputs: const {'maxDrawdown': -0.32},
      );
      final sandbox = WhatIfSandbox.fromBase(env);

      const ddPolicy = ScenarioPolicy(
        id: 'max_dd',
        label: 'Drawdown >= -25%',
        metric: 'maxDrawdown',
        minValue: -0.25,
      );
      const safePolicy = ScenarioPolicy(
        id: 'automation_safe',
        label: 'Safe for automation',
        requireSafeForAutomation: true,
      );

      expect(ddPolicy.evaluate(sandbox.baseBranch).passed, isFalse);
      expect(safePolicy.evaluate(sandbox.baseBranch).passed, isTrue);
    });

    test('solves scalar breakpoint with BreakpointSolver', () {
      // f(x) = 2x - 10 crosses threshold 0 at x = 5.0
      final root = BreakpointSolver.solve(
        low: 0.0,
        high: 10.0,
        threshold: 0.0,
        evaluate: (x) => 2 * x - 10,
      );
      expect(root, closeTo(5.0, 1e-3));

      // No sign change returns null.
      expect(
        BreakpointSolver.solve(
          low: 6.0,
          high: 10.0,
          threshold: 0.0,
          evaluate: (x) => 2 * x - 10,
        ),
        isNull,
      );
    });
  });
}

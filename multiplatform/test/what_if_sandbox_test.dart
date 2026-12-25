import 'package:flutter_test/flutter_test.dart';

import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:financial_calculator/models/what_if_sandbox.dart';

void main() {
  group('WhatIfSandbox', () {
    test('forks non-destructively and preserves base branch inputs', () {
      final base = ToolIoEnvelope.now(
        tool: 'monte_carlo',
        seed: 42,
        inputs: {'expectedReturn': 0.07, 'horizonYears': 30},
        outputs: {'medianEndingBalance': 800000.0},
      );
      final sandbox = WhatIfSandbox.fromBase(base);

      final bear = sandbox.fork(
        name: 'Bear Case',
        inputOverrides: {'expectedReturn': 0.04},
      );

      expect(sandbox.branches.length, 2);
      expect(sandbox.baseBranch.envelope.inputs['expectedReturn'], 0.07);
      expect(bear.envelope.inputs['expectedReturn'], 0.04);
      expect(bear.envelope.inputs['horizonYears'], 30);
      expect(bear.envelope.outputs, isNull);
      expect(bear.envelope.runId, isNot(equals(base.runId)));
    });

    test('computes diff and comparison memo against base branch', () {
      final base = ToolIoEnvelope.now(
        tool: 'monte_carlo',
        seed: 42,
        inputs: {'expectedReturn': 0.07},
        outputs: {'medianEndingBalance': 800000.0},
      );
      final sandbox = WhatIfSandbox.fromBase(base);
      final early = sandbox.fork(
        name: 'Early Retirement',
        inputOverrides: {'expectedReturn': 0.06},
      );
      sandbox.updateBranchOutputs(
        early.id,
        {'medianEndingBalance': 620000.0},
      );

      final diff = sandbox.diffFromBase(early.id);
      expect(diff.inputChanges.length, 1);
      expect(diff.outputChanges.length, 1);
      expect(diff.outputChanges.first.numericDelta, -180000.0);

      final memo = sandbox.comparisonMemo(early.id, thesis: 'Stress test');
      expect(memo, contains('# Base Case vs Early Retirement'));
      expect(memo, contains('> Stress test'));
      expect(memo, contains('-180000.0000'));
    });

    test('refuses to remove the base branch', () {
      final base = ToolIoEnvelope.now(tool: 'dca', inputs: const {});
      final sandbox = WhatIfSandbox.fromBase(base);
      final alt = sandbox.fork(name: 'Alt');

      expect(sandbox.removeBranch(sandbox.baseBranch.id), isFalse);
      expect(sandbox.removeBranch(alt.id), isTrue);
      expect(sandbox.branches.length, 1);
    });
  });
}

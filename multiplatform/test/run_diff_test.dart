import 'package:flutter_test/flutter_test.dart';

import 'package:financial_calculator/models/run_diff.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';

void main() {
  test('RunDiff detects input, output numeric delta, and warning diffs', () {
    final a = ToolIoEnvelope.now(
      tool: 'monte_carlo',
      inputs: {'annualRf': 0.03, 'years': 10},
      outputs: {'medianEnd': 150000.0, 'probLoss': 0.12},
      warnings: const [],
      seed: 42,
    );
    final b = ToolIoEnvelope.now(
      tool: 'monte_carlo',
      inputs: {'annualRf': 0.045, 'years': 10},
      outputs: {'medianEnd': 162500.0, 'probLoss': 0.10},
      warnings: const [
        ToolWarning(
          code: ToolWarningCodes.shortSample,
          message: 'Short sample.',
        ),
      ],
      seed: 42,
    );

    final diff = RunDiff.compare(a, b);
    expect(diff.hasChanges, isTrue);
    expect(diff.inputChanges.length, equals(1));
    expect(diff.inputChanges.first.key, equals('annualRf'));
    expect(diff.inputChanges.first.numericDelta, closeTo(0.015, 1e-12));
    expect(diff.outputChanges.length, equals(2));
    expect(diff.warningsAdded, equals([ToolWarningCodes.shortSample]));
    expect(diff.warningsRemoved, isEmpty);
  });
}

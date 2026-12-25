import 'package:financial_calculator/engine/adapters/monte_carlo_json_adapter.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('monte_carlo_json_adapter', () {
    test('produces bit-for-bit identical output for the same seed', () {
      final input = ToolIoEnvelope.now(
        tool: 'monte_carlo',
        seed: 1234,
        inputs: {
          'initialBalance': 100000.0,
          'horizonYears': 10,
          'numSimulations': 200,
          'model': 'parameterized',
          'expectedAnnualReturn': 0.08,
          'annualVolatility': 0.14,
          'computeSwrTargets': false,
        },
      );

      final outA = runMonteCarloFromEnvelope(input);
      final outB = runMonteCarloFromEnvelope(input);

      expect(outA.outputs?['medianFinalReal'], outB.outputs?['medianFinalReal']);
      expect(outA.outputs?['p10FinalReal'], outB.outputs?['p10FinalReal']);
      expect(outA.outputs?['p90FinalReal'], outB.outputs?['p90FinalReal']);
      expect(outA.warnings, isEmpty);
    });

    test('emits warning on unknown model fallback', () {
      final input = ToolIoEnvelope.now(
        tool: 'monte_carlo',
        seed: 42,
        inputs: {
          'initialBalance': 50000.0,
          'horizonYears': 5,
          'numSimulations': 50,
          'model': 'nonexistent_model',
          'computeSwrTargets': false,
        },
      );

      final out = runMonteCarloFromEnvelope(input);
      expect(out.warnings.any((w) => w.code == 'unknown_model_fallback'), isTrue);
    });
  });
}

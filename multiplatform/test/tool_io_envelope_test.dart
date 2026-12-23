import 'package:flutter_test/flutter_test.dart';

import 'package:financial_calculator/models/tool_io_envelope.dart';

void main() {
  group('ToolIoEnvelope', () {
    test('round-trips full envelope through pretty JSON', () {
      final original = ToolIoEnvelope(
        tool: 'monte_carlo',
        timestamp: '2026-12-23T14:00:00.000Z',
        dataSnapshotId: 'snap-2026-12',
        seed: 42,
        inputs: {'horizonYears': 30, 'initialBalance': 100000.0},
        outputs: {'medianEndingBalance': 842500.0},
        warnings: const [
          ToolWarning(
            code: 'truncated_lookback',
            message: 'Series started in 2018 instead of 2005.',
            field: 'tickers',
          ),
        ],
        errors: const [],
      );

      final encoded = original.toPrettyJson();
      final decoded = ToolIoEnvelope.parse(encoded);

      expect(decoded.schemaVersion, ToolIoEnvelope.currentSchemaVersion);
      expect(decoded.tool, 'monte_carlo');
      expect(decoded.dataSnapshotId, 'snap-2026-12');
      expect(decoded.seed, 42);
      expect(decoded.inputs['horizonYears'], 30);
      expect(decoded.outputs?['medianEndingBalance'], 842500.0);
      expect(decoded.warnings.length, 1);
      expect(decoded.warnings.first.code, 'truncated_lookback');
      expect(decoded.warnings.first.field, 'tickers');
    });

    test('rejects missing required fields and unsupported version', () {
      expect(
        () => ToolIoEnvelope.parse('{"tool":"dca","inputs":{}}'),
        throwsFormatException,
      );
      expect(
        () => ToolIoEnvelope.parse(
          '{"schemaVersion":99,"tool":"dca","inputs":{}}',
        ),
        throwsFormatException,
      );
      expect(
        () => ToolIoEnvelope.parse('{"schemaVersion":1,"inputs":{}}'),
        throwsFormatException,
      );
      expect(
        () => ToolIoEnvelope.parse('{"schemaVersion":1,"tool":"dca"}'),
        throwsFormatException,
      );
    });
  });
}

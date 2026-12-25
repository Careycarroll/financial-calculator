import 'package:flutter_test/flutter_test.dart';

import 'package:financial_calculator/models/formula_trace.dart';

void main() {
  group('FormulaTrace & FormulaCatalog', () {
    test('builds catalog trace for known metric and serializes to JSON/MD', () {
      final trace = FormulaCatalog.fromCatalog(
        metric: 'sharpe',
        value: '0.57',
        dataWindow: '2016-01-01 to 2025-12-31',
        terms: {'R_p': '10.0%', 'R_f': '2.0%', 'sigma_p': '14.1%'},
        steps: const [
          CalculationStep(
            label: 'Excess Return',
            expression: '10.0% - 2.0%',
            result: '8.0%',
          ),
          CalculationStep(
            label: 'Sharpe Ratio',
            expression: '8.0% / 14.1%',
            result: '0.567',
            isMajor: true,
          ),
        ],
      );

      expect(trace, isNotNull);
      expect(trace!.label, 'Sharpe Ratio');
      expect(trace.formula, '(R_p - R_f) / sigma_p');
      expect(trace.steps.length, 2);

      final json = trace.toJson();
      expect(json['metric'], 'sharpe');
      expect(json['dataWindow'], '2016-01-01 to 2025-12-31');
      expect((json['steps'] as List).length, 2);

      final md = trace.toMarkdown();
      expect(md, contains('### Sharpe Ratio: `0.57`'));
      expect(md, contains('`R_p` = `10.0%`'));
      expect(md, contains('**[KEY]** Sharpe Ratio'));
    });

    test('returns null for unknown metric', () {
      expect(
        FormulaCatalog.fromCatalog(
          metric: 'unknown_metric',
          value: '1.0',
          terms: const {},
        ),
        isNull,
      );
    });
  });
}

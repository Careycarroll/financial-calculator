import 'package:financial_calculator/models/formula_trace.dart';
import 'package:financial_calculator/widgets/studio_templates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('ScorecardGrid invokes traceBuilder lazily on tap and opens FormulaInspectorDialog (#283)', (tester) async {
    var traceCalls = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScorecardGrid(
            metrics: [
              ScorecardMetric(
                title: 'Portfolio CAGR',
                value: '11.20%',
                subtitle: 'Benchmark: 9.80%',
                traceBuilder: () {
                  traceCalls++;
                  return FormulaCatalog.fromCatalog(
                    metric: 'cagr',
                    value: '11.20%',
                    terms: const {'V_start': '\$10000', 'V_end': '\$18000', 'years': '5.50'},
                  )!;
                },
              ),
            ],
          ),
        ),
      ),
    );

    // Zero eager allocation during build.
    expect(traceCalls, 0);

    await tester.tap(find.byTooltip('Show your work'));
    await tester.pumpAndSettle();

    expect(traceCalls, 1);
    expect(find.textContaining('(V_end / V_start)^(1 / years) - 1'), findsOneWidget);
  });
}

/// A single step in a "Show Your Work" calculation trace.
class CalculationStep {
  final String label;
  final String expression;
  final String result;
  final bool isMajor;
  final String? note;

  const CalculationStep({
    required this.label,
    required this.expression,
    required this.result,
    this.isMajor = false,
    this.note,
  });

  Map<String, dynamic> toJson() => {
        'label': label,
        'expression': expression,
        'result': result,
        if (isMajor) 'isMajor': true,
        if (note != null) 'note': note,
      };
}

/// Machine-readable "Show Your Work" breakdown for any computed output metric
/// (#249). Captures the exact formula, intermediate terms, optional
/// step-by-step calculation [steps], and data window used to produce [value].
class FormulaTrace {
  final String metric;
  final String label;
  final String value;
  final String formula;
  final Map<String, String> terms;
  final List<CalculationStep> steps;
  final String? dataWindow;
  final String? note;

  const FormulaTrace({
    required this.metric,
    required this.label,
    required this.value,
    required this.formula,
    required this.terms,
    this.steps = const [],
    this.dataWindow,
    this.note,
  });

  Map<String, dynamic> toJson() => {
        'metric': metric,
        'label': label,
        'value': value,
        'formula': formula,
        'terms': terms,
        if (steps.isNotEmpty) 'steps': steps.map((s) => s.toJson()).toList(),
        if (dataWindow != null) 'dataWindow': dataWindow,
        if (note != null) 'note': note,
      };

  /// Renders this trace as a compact Markdown snippet suitable for memos.
  String toMarkdown() {
    final buf = StringBuffer();
    buf.writeln('### $label: `$value`');
    buf.writeln('- **Formula:** `$formula`');
    if (dataWindow != null) {
      buf.writeln('- **Data Window:** `$dataWindow`');
    }
    if (terms.isNotEmpty) {
      buf.writeln('- **Terms:**');
      for (final entry in terms.entries) {
        buf.writeln('  - `${entry.key}` = `${entry.value}`');
      }
    }
    if (steps.isNotEmpty) {
      buf.writeln('- **Steps:**');
      for (var i = 0; i < steps.length; i++) {
        final s = steps[i];
        final marker = s.isMajor ? '**[KEY]** ' : '';
        buf.writeln('  ${i + 1}. $marker${s.label}: `${s.expression}` = `${s.result}`');
        if (s.note != null) {
          buf.writeln('     - *${s.note}*');
        }
      }
    }
    if (note != null) {
      buf.writeln('- *Note:* $note');
    }
    return buf.toString();
  }
}

/// Canonical formula definitions for core financial metrics.
abstract final class FormulaCatalog {
  static const Map<String, ({String label, String formula, String note})>
      definitions = {
    'sharpe': (
      label: 'Sharpe Ratio',
      formula: '(R_p - R_f) / sigma_p',
      note: 'Annualized excess return per unit of total volatility.',
    ),
    'sortino': (
      label: 'Sortino Ratio',
      formula: '(R_p - R_f) / sigma_downside',
      note: 'Penalizes only downside volatility below the target return.',
    ),
    'beta': (
      label: 'CAPM Beta',
      formula: 'Cov(R_p - R_f, R_m - R_f) / Var(R_m - R_f)',
      note: 'Sensitivity of portfolio excess return to market excess return.',
    ),
    'alpha': (
      label: 'Jensen Alpha',
      formula: '(R_p - R_f) - beta * (R_m - R_f)',
      note: 'Excess return not explained by market exposure.',
    ),
    'maxDrawdown': (
      label: 'Max Drawdown',
      formula: 'min_t((V_t - max_{s<=t} V_s) / max_{s<=t} V_s)',
      note: 'Largest peak-to-trough percentage decline over the window.',
    ),
    'cagr': (
      label: 'CAGR',
      formula: '(V_end / V_start)^(1 / years) - 1',
      note: 'Compound annual growth rate assuming reinvestment.',
    ),
    'volatility': (
      label: 'Annualized Volatility',
      formula: 'std(r) * sqrt(periodsPerYear)',
      note: 'Sample standard deviation scaled to an annual basis.',
    ),
    'var95': (
      label: 'VaR (95%)',
      formula: '-quantile(returns, 0.05)',
      note: 'Loss threshold exceeded in the worst 5% of periods.',
    ),
    'rSquared': (
      label: 'Coefficient of Determination (R²)',
      formula: '1 - SS_res / SS_tot',
      note: 'Fraction of return variance explained by the regression model.',
    ),
    'modifiedDuration': (
      label: 'Modified Duration',
      formula: 'D_mac / (1 + y / k)',
      note: 'Approximate percentage price change per 100 bps parallel yield shift.',
    ),
    'convexity': (
      label: 'Convexity',
      formula: '(1 / (P * (1 + y/k)^2)) * sum(t*(t+1)*CF_t / (1 + y/k)^t)',
      note: 'Second-order price curvature adjustment for larger yield moves.',
    ),
    'dcf': (
      label: 'DCF Intrinsic Value',
      formula: 'sum(FCF_t / (1 + WACC)^t) + TV / (1 + WACC)^n',
      note: 'Present value of projected free cash flows plus discounted terminal value.',
    ),
    'grahamNumber': (
      label: 'Graham Number',
      formula: 'sqrt(22.5 * EPS * BVPS)',
      note: 'Defensive fair-value ceiling assuming P/E <= 15 and P/B <= 1.5.',
    ),
  };

  /// Builds a [FormulaTrace] from the catalog definition and runtime [terms].
  static FormulaTrace? fromCatalog({
    required String metric,
    required String value,
    required Map<String, String> terms,
    List<CalculationStep> steps = const [],
    String? dataWindow,
  }) {
    final def = definitions[metric];
    if (def == null) return null;
    return FormulaTrace(
      metric: metric,
      label: def.label,
      value: value,
      formula: def.formula,
      terms: terms,
      steps: steps,
      dataWindow: dataWindow,
      note: def.note,
    );
  }
}

class ConceptEntry {
  final String title;
  final String domain;
  final String summary;
  final String? formula;

  const ConceptEntry({
    required this.title,
    required this.domain,
    required this.summary,
    this.formula,
  });
}

const Map<String, ConceptEntry> conceptGuide = {
  'momentum_risk': ConceptEntry(
    title: 'Momentum & Risk Metrics',
    domain: 'Investments',
    formula: 'Sharpe = (Return − Risk-Free Rate) / Volatility',
    summary:
        'Trailing returns (1M–1Y) and % vs. 200D MA measure trend strength. '
        'Annualized Volatility measures how bumpy the ride is, Max Drawdown shows the worst peak-to-trough drop, '
        'and Sharpe measures how much excess return you earned per unit of risk taken.',
  ),
  'style_box': ConceptEntry(
    title: 'Morningstar-Style Box',
    domain: 'Investments',
    summary:
        'Classifies an asset across two axes: Market Cap (Large ≥ \$10B, Mid \$2B–\$10B, Small < \$2B) '
        'and Valuation Style (Value < 15× P/E, Blend 15–25×, Growth > 25×). '
        'Useful for spotting unintended concentration in one corner of the market.',
  ),
  'rsi': ConceptEntry(
    title: 'Relative Strength Index (RSI 14)',
    domain: 'Technical Analysis',
    formula: 'RSI = 100 − [100 / (1 + AvgGain / AvgLoss)]',
    summary:
        'A 0–100 momentum oscillator comparing recent up days vs. down days over 14 bars. '
        'Readings above 70 suggest stretched/overbought conditions; below 30 suggest oversold washouts. '
        'In strong trends, assets can stay overbought or oversold longer than expected.',
  ),
  'correlation': ConceptEntry(
    title: 'Pairwise Correlation',
    domain: 'Risk Management',
    formula: 'ρ ∈ [−1.0, +1.0]',
    summary:
        'Measures how closely two assets move together day-to-day. '
        '+1.0 moves in lockstep (no diversification benefit), 0.0 moves independently, '
        'and −1.0 moves oppositely (offsets drawdowns). True diversifiers keep correlations low during sell-offs.',
  ),
  'stress_backtest': ConceptEntry(
    title: 'Backtest & Rebalancing',
    domain: 'Portfolio Construction',
    formula: 'CAGR = (Final / Contributed)^(1 / Years) − 1',
    summary:
        'Compares Buy & Hold (winners drift larger), Annual Rebalance (trims winners, buys laggards to control risk), '
        'and Monthly DCA (adds fresh capital consistently across highs and lows). '
        'Always weigh CAGR alongside Max Drawdown and Sharpe — a smoother ride is easier to stick with.',
  ),
  'wacc': ConceptEntry(
    title: 'Weighted Average Cost of Capital (WACC)',
    domain: 'Corporate Finance',
    formula: 'WACC = (E/V)·Re + (D/V)·Rd·(1 − T)',
    summary:
        'The blended minimum return a company must earn on its assets to satisfy both equity holders and lenders. '
        'If Return on Capital exceeds WACC, the business creates value; if below, growth actually destroys value.',
  ),
};

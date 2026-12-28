/// A single term/metric definition shown inside a studio's educational guide.
class GuideMetricEntry {
  final String term;
  final String meaning;
  final String? formula;

  const GuideMetricEntry({
    required this.term,
    required this.meaning,
    this.formula,
  });
}

/// Pure-Dart educational guide content shared across Flutter studios (#223).
class StudioGuideContent {
  final String toolId;
  final String title;
  final String summary;
  final List<String> quickSteps;
  final List<String> nextToolIds;
  final List<String> howToRead;
  final List<GuideMetricEntry> keyMetrics;
  final List<String> pitfalls;
  final String? limitations;

  const StudioGuideContent({
    required this.toolId,
    required this.title,
    required this.summary,
    this.quickSteps = const [],
    this.nextToolIds = const [],
    this.howToRead = const [],
    this.keyMetrics = const [],
    this.pitfalls = const [],
    this.limitations,
  });

  /// Returns the 3 concise inline steps for the expandable `ⓘ` info strip,
  /// falling back to [howToRead] for guides without explicit [quickSteps].
  List<String> get effectiveQuickSteps =>
      quickSteps.isNotEmpty ? quickSteps : howToRead.take(3).toList();

  /// Renders this guide as clean shareable Markdown.
  String toMarkdown() {
    final buf = StringBuffer()
      ..writeln('# $title — Guide')
      ..writeln()
      ..writeln(summary)
      ..writeln();
    if (howToRead.isNotEmpty) {
      buf.writeln('## How to Read It');
      for (final h in howToRead) {
        buf.writeln('- $h');
      }
      buf.writeln();
    }
    if (keyMetrics.isNotEmpty) {
      buf.writeln('## Key Metrics & Terms');
      for (final m in keyMetrics) {
        final f = m.formula == null ? '' : ' (`${m.formula}`)';
        buf.writeln('- **${m.term}**$f: ${m.meaning}');
      }
      buf.writeln();
    }
    if (pitfalls.isNotEmpty) {
      buf.writeln('## Common Pitfalls');
      for (final p in pitfalls) {
        buf.writeln('- $p');
      }
      buf.writeln();
    }
    if (limitations != null && limitations!.isNotEmpty) {
      buf.writeln('## Data & Model Limits');
      buf.writeln(limitations);
    }
    return buf.toString().trimRight();
  }
}

/// Canonical educational guides keyed by studio `toolId` / `guideId` (#223).
const Map<String, StudioGuideContent> kStudioGuides = {
  'portfolio_optimizer': StudioGuideContent(
    toolId: 'portfolio_optimizer',
    title: 'Portfolio Optimization Studio',
    summary:
        'Solves for optimal asset weights under multiple mandates (Max Sharpe, Min Vol, Risk Parity, HRP, Min CVaR, Utility) using Ledoit-Wolf shrinkage or sample covariance.',
    quickSteps: [
      'Select your asset basket and covariance estimator (Ledoit-Wolf or HRP for stability).',
      'Compare Provided vs. Optimal weights, Sharpe, CVaR, and condition number.',
      'Send weights to Backtest or Factor X-Ray, or pin the run to Journal.',
    ],
    nextToolIds: ['portfolio_backtest', 'factor_xray', 'tail_risk'],
    howToRead: [
      'Compare Provided vs. Optimal weights side-by-side to see where risk concentrates.',
      'Check condition number (κ): high κ signals unstable covariance inversion — prefer Ledoit-Wolf or HRP.',
      'Inspect FF6 Factor Exposure Check to confirm optimal weights do not load accidentally on unintended factors.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Ledoit-Wolf Shrinkage',
        meaning: 'Blends sample covariance with a structured target to cut estimation error and extreme corner weights.',
      ),
      GuideMetricEntry(
        term: 'HRP (Hierarchical Risk Parity)',
        meaning: 'Clusters correlated assets into a tree and allocates risk top-down without inverting the covariance matrix.',
      ),
      GuideMetricEntry(
        term: 'ENB (Effective Number of Bets)',
        meaning: 'Entropy-based count of truly independent risk sources; closer to asset count means better diversification.',
      ),
      GuideMetricEntry(
        term: 'CVaR 95%',
        meaning: 'Average loss inside the worst 5% of monthly outcomes (Expected Shortfall).',
      ),
    ],
    pitfalls: [
      'Unconstrained Max Sharpe heavily overfits historical winners ("error maximization").',
      'Ignoring turnover and trading costs overstates real-world rebalancing benefit.',
    ],
    limitations:
        'Optimization inputs are historical monthly returns; live Market DB series remain retroactively adjusted and survivorship-biased.',
  ),
  'efficient_frontier': StudioGuideContent(
    toolId: 'efficient_frontier',
    title: 'Efficient Frontier',
    summary:
        'Maps the highest expected return attainable at each portfolio volatility level (Markowitz frontier) alongside the Capital Allocation Line, Tangency, GMV, and Risk Parity portfolios.',
    howToRead: [
      'Points strictly inside the curve are dominated by portfolios with higher return for the same risk.',
      'The Tangency portfolio maximizes excess return per unit of volatility relative to Rf.',
      'Use Robust (Resampled) mode to soften sensitivity to noisy mean-return estimates.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Sharpe Ratio',
        formula: '(Rp − Rf) / σp',
        meaning: 'Excess annualized return earned per unit of total volatility.',
      ),
      GuideMetricEntry(
        term: 'GMV (Global Min Variance)',
        meaning: 'Lowest-volatility fully invested portfolio on the left edge of the frontier (ignores expected return noise).',
      ),
      GuideMetricEntry(
        term: 'Risk Parity',
        meaning: 'Weights chosen so each asset contributes an equal share of total portfolio volatility.',
      ),
    ],
    pitfalls: [
      'Expected returns drive frontier weights far more than variances — small estimate errors swing allocations dramatically.',
      'Short lookbacks (< 5 years) miss full interest-rate and equity regimes.',
    ],
    limitations:
        'Assumes return means and covariances are stationary across the chosen window.',
  ),
  'black_litterman': StudioGuideContent(
    toolId: 'black_litterman',
    title: 'Black-Litterman & Rolling Optimization',
    summary:
        'Blends equilibrium market-implied returns (reverse-optimized from prior weights) with explicit investor or factor views weighted by confidence.',
    howToRead: [
      'With zero views, posterior weights stay anchored at your prior instead of snapping to corner solutions.',
      'Adjust τ to control uncertainty in the equilibrium prior and δ for market risk aversion.',
      'Inspect the confidence and return sweeps to verify weights move smoothly rather than jumping abruptly.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Implied Return (Π)',
        formula: 'Π = δ · Σ · w_prior',
        meaning: 'Expected return vector consistent with holding the prior weights at risk aversion δ.',
      ),
      GuideMetricEntry(
        term: 'Tau (τ)',
        meaning: 'Scalar expressing uncertainty of the prior return mean relative to asset covariance (commonly 0.01–0.05).',
      ),
      GuideMetricEntry(
        term: 'Tracking Error vs. Prior',
        meaning: 'Annualized standard deviation of active return differences introduced by your views.',
      ),
    ],
    pitfalls: [
      'High-confidence absolute views override diversification and behave like unconstrained Markowitz optimization.',
      'Conflicting relative views without checking matrix conditioning can produce counter-intuitive tilts.',
    ],
  ),
  'portfolio_backtest': StudioGuideContent(
    toolId: 'portfolio_backtest',
    title: 'Portfolio Backtest Studio',
    summary:
        'Simulates historical portfolio wealth paths with configurable rebalancing rules, cashflows, leverage, expense ratio, per-ticker half-spreads, regime breakdowns, and factor attribution.',
    quickSteps: [
      'Pick holdings, weights, benchmark, and rebalancing cadence.',
      'Review CAGR alongside Max Drawdown, Sortino, and friction-adjusted returns.',
      'Check Factor X-Ray or Tail Risk next, then pin the run.',
    ],
    nextToolIds: ['factor_xray', 'tail_risk', 'portfolio_optimizer'],
    howToRead: [
      'Evaluate CAGR together with Max Drawdown, Sortino, and underwater duration — not ending balance alone.',
      'Toggle per-ticker half-spreads to test whether rebalancing benefits survive real bid-ask friction.',
      'Check Regime Performance and Crisis Replay to see if diversification held during drawdowns.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'CAGR',
        formula: '(Final / Initial)^(1 / Years) − 1',
        meaning: 'Compound annual growth rate smoothing volatile periods into a steady yearly rate.',
      ),
      GuideMetricEntry(
        term: 'Sortino Ratio',
        formula: '(Rp − Rf) / σ_downside',
        meaning: 'Excess return per unit of downside deviation (ignores upside swings).',
      ),
      GuideMetricEntry(
        term: 'Calmar Ratio',
        formula: 'CAGR / |Max Drawdown|',
        meaning: 'Return earned per unit of worst historical peak-to-trough loss.',
      ),
    ],
    pitfalls: [
      'Disabling DRIP subtracts a synthetic estimated yield rather than using true price-only bars.',
      'Backtesting surviving ETFs/stocks without a point-in-time universe introduces survivorship bias.',
    ],
    limitations:
        'Enable the top-bar PIT As-Of cutoff to prevent future months from leaking into exploratory runs.',
  ),
  'tactical_allocation': StudioGuideContent(
    toolId: 'tactical_allocation',
    title: 'Tactical Asset Allocation',
    summary:
        'Tests rule-based trend and momentum rotation models (Dual Momentum, Moving Averages, Adaptive Allocation, Target Volatility) shifting between risk assets and a safe haven.',
    howToRead: [
      'Compare risk-adjusted metrics (Sharpe, Max DD) vs. static buy-and-hold rather than raw bull-market CAGR.',
      'Inspect the weight-allocation timeline to spot whipsaws during choppy sideways markets.',
      'Stress-test transaction cost bps — fast lookbacks trade frequently.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Absolute Momentum',
        meaning: 'Time-series filter exiting to cash/T-bills when an asset trails the risk-free rate or its moving average.',
      ),
      GuideMetricEntry(
        term: 'Relative Momentum',
        meaning: 'Cross-sectional ranking selecting the top-N strongest assets over the lookback window.',
      ),
      GuideMetricEntry(
        term: 'Target Volatility',
        meaning: 'Scales gross exposure inversely to realized volatility to stabilize risk through regimes.',
      ),
    ],
    pitfalls: [
      'Tuning lookback months until the historical equity curve looks smoothest creates severe overfitting.',
      'Monthly-close signals ignore intra-month gaps and tax drag in taxable accounts.',
    ],
  ),
  'factor_regression': StudioGuideContent(
    toolId: 'factor_regression',
    title: 'Factor Regression & Style Analysis',
    summary:
        'Decomposes excess fund returns via multivariate OLS against Kenneth French risk factors (CAPM, FF3, Carhart 4, FF5, FF6) to separate systematic beta tilts from residual alpha.',
    howToRead: [
      'Focus on loadings with |t-stat| ≥ 2.0 (p ≤ 0.05) before trusting factor tilts.',
      'High R² (> 0.85) means factor exposures explain most return variance — low R² hints at idiosyncratic risk.',
      'Watch rolling factor loadings to detect style drift over time.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Annualized Alpha (α)',
        meaning: 'Average excess return left unexplained after adjusting for all factor betas.',
      ),
      GuideMetricEntry(
        term: 'Adjusted R²',
        meaning: 'Share of excess return variance explained by the model, penalized for extra factors.',
      ),
      GuideMetricEntry(
        term: 'Durbin-Watson',
        meaning: 'Tests residual autocorrelation (~2.0 = none; < 1.5 suggests serial correlation inflating t-stats).',
      ),
    ],
    pitfalls: [
      'Short samples (< 36 months) yield wide standard errors and unstable alpha claims.',
      'A high-fee active fund may simply replicate cheap small/value/profitability ETF tilts.',
    ],
  ),
  'capm': StudioGuideContent(
    toolId: 'capm',
    title: 'CAPM & Security Market Line',
    summary:
        'Measures each fund’s single-factor sensitivity (beta) and Jensen’s alpha relative to a chosen benchmark and risk-free rate.',
    howToRead: [
      'Assets plotted above the Security Market Line earned positive risk-adjusted alpha over the sample.',
      'Beta = 1.0 moves roughly 1-for-1 with the benchmark; < 1.0 is defensive, > 1.0 amplifies swings.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Beta (β)',
        formula: 'Cov(Ri, Rm) / Var(Rm)',
        meaning: 'Slope of excess fund returns regressed on excess benchmark returns.',
      ),
      GuideMetricEntry(
        term: 'Jensen’s Alpha',
        formula: 'E[Ri] − [Rf + β(E[Rm] − Rf)]',
        meaning: 'Annualized return above or below what market beta alone predicts.',
      ),
      GuideMetricEntry(
        term: 'Tracking Error',
        meaning: 'Annualized standard deviation of active return minus benchmark return.',
      ),
    ],
    pitfalls: [
      'Comparing a bond or commodity ETF to an equity benchmark produces low R² and uninformative beta.',
    ],
  ),
  'pca': StudioGuideContent(
    toolId: 'pca',
    title: 'PCA & Eigen-Portfolios',
    summary:
        'Uses Jacobi eigendecomposition to extract uncorrelated principal components (independent risk drivers) from the asset correlation or covariance matrix.',
    howToRead: [
      'Check the Scree Plot to see how many components explain ~80–90% of total variance.',
      'PC1 typically represents broad market direction; PC2+ often reveal rate, sector, or style spreads.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Explained Variance %',
        meaning: 'Fraction of total matrix variance captured by each orthogonal eigenvector.',
      ),
      GuideMetricEntry(
        term: 'Correlation vs. Covariance Mode',
        meaning: 'Correlation treats all assets with equal variance; Covariance gives high-volatility assets greater influence.',
      ),
    ],
    pitfalls: [
      'Component signs (+/−) are arbitrary up to flipping all loadings together.',
      'Eigen-portfolios can shift sharply out-of-sample when regimes alter correlations.',
    ],
  ),
  'manager_performance': StudioGuideContent(
    toolId: 'manager_performance',
    title: 'Manager Performance & Factor Matching',
    summary:
        'Evaluates an active manager against a benchmark (excess return, tracking error, information ratio, tail risk) and solves for factor-matching ETF weights.',
    howToRead: [
      'Check Diverging Bar mode on annual returns to spot streaks of under/outperformance.',
      'Use Factor Matching to ask whether a blend of low-cost ETFs reproduces the manager’s FF3 tilts.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Information Ratio',
        formula: 'Active Return / Tracking Error',
        meaning: 'Consistency of benchmark outperformance per unit of active risk taken.',
      ),
      GuideMetricEntry(
        term: 'Active Return',
        meaning: 'Annualized return spread between the focus fund and its benchmark.',
      ),
    ],
    pitfalls: [
      'A high Information Ratio over a single 1–2 year style cycle often reflects factor luck, not durable skill.',
    ],
  ),
  'asset_analytics': StudioGuideContent(
    toolId: 'asset_analytics',
    title: 'Time-Series & Tail-Risk Workbench',
    summary:
        'Examines single- and multi-asset return distributions, fat tails (skewness/kurtosis), drawdowns, Omega ratio, Ulcer Index, and rolling risk metrics.',
    howToRead: [
      'Negative skewness + high excess kurtosis mean rare crashes hit harder than a bell curve predicts.',
      'Use rolling return/Sharpe panels to check whether performance was concentrated in one brief burst.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Excess Kurtosis',
        meaning: 'Measures fat tails relative to a normal distribution (0 = Gaussian; > 3 = heavy tails).',
      ),
      GuideMetricEntry(
        term: 'Ulcer Index',
        meaning: 'Root-mean-square depth of drawdowns — penalizes prolonged pain more than brief dips.',
      ),
      GuideMetricEntry(
        term: 'Omega Ratio',
        meaning: 'Ratio of probability-weighted gains above a threshold to losses below it.',
      ),
    ],
    pitfalls: [
      'Historical 95% VaR/CVaR can underestimate unprecedented liquidity crises.',
    ],
  ),
  'asset_correlation': StudioGuideContent(
    toolId: 'asset_correlation',
    title: 'Asset Correlation Matrix',
    summary:
        'Quantifies pairwise linear co-movement across normal, stress/drawdown, and rally regimes, plus hierarchical clustering and Effective Number of Bets (ENB).',
    howToRead: [
      'Switch regimes to check whether diversification disappears during equity sell-offs (correlation → +1).',
      'Groupings clustered along the diagonal behave like a single risk bet even across multiple tickers.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Pairwise Correlation (ρ)',
        formula: 'ρ ∈ [−1, +1]',
        meaning: '+1 moves in lockstep, 0 independently, −1 inversely (offsets drawdowns).',
      ),
      GuideMetricEntry(
        term: 'ENB',
        meaning: 'Effective number of uncorrelated bets inside the active universe.',
      ),
    ],
    pitfalls: [
      'Monthly correlations miss sharp intraday or multi-day liquidity contagion spikes.',
    ],
  ),
  'fund_screener': StudioGuideContent(
    toolId: 'fund_screener',
    title: 'Fund Screener & Rankings',
    summary:
        'Filters and ranks loaded tickers across risk-adjusted ratios (Sharpe, Sortino, Calmar, Max DD, volatility, sample length) against a shared benchmark.',
    howToRead: [
      'Filter by minimum months first so newly launched ETFs do not top rankings from one lucky year.',
      'Sort by Calmar or Sortino alongside Sharpe to guard against downside tail risk.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Max Drawdown',
        meaning: 'Largest peak-to-trough percentage decline over the selected window.',
      ),
      GuideMetricEntry(
        term: 'Sharpe / Sortino / Calmar',
        meaning: 'Complementary return-per-unit-risk scores using total vol, downside vol, or max drawdown.',
      ),
    ],
    pitfalls: [
      'Chasing top historical screeners without checking factor/sector overlap leads to hidden concentration.',
    ],
  ),
  'portfolio_drift': StudioGuideContent(
    toolId: 'portfolio_drift',
    title: 'Portfolio Drift & Regime Alerts',
    summary:
        'Monitors live weight drift against target bands, drawdown/correlation breaches, buy-only cashflow rebalancing, and estimated taxable capital-gains drag.',
    howToRead: [
      'Amber/red banners flag threshold breaches and expose Log Rebalance Check to record decisions in Journal.',
      'Switch to Buy-Only mode when adding cash to rebalance without triggering taxable sales.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Drift Band (±%)',
        meaning: 'Maximum absolute deviation from target weight before generating a rebalance ticket.',
      ),
      GuideMetricEntry(
        term: r'Est. Tax Drag ($)',
        meaning: 'Approximate federal + state tax owed on realized gains from proposed taxable SELL legs.',
      ),
    ],
    pitfalls: [
      'Rebalancing strictly on calendar dates can trade unnecessarily during low-drift periods or miss brief spikes.',
    ],
  ),
  'monte_carlo': StudioGuideContent(
    toolId: 'monte_carlo',
    title: 'Monte Carlo & Financial Goals',
    summary:
        'Simulates thousands of stochastic nominal and inflation-adjusted wealth trajectories using parameterized or historical block-bootstrap returns, glide paths, withdrawal rules, and goals.',
    quickSteps: [
      'Set starting balance, contributions, horizon, and return/volatility inputs.',
      'Check P10/P25 outcomes and goal success rates — not just the median.',
      'Test Dynamic Withdrawals or stress-test regimes, then pin the run.',
    ],
    nextToolIds: ['dynamic_withdrawal', 'retirement_fire', 'regime_switching'],
    howToRead: [
      'Plan against conservative percentiles (P10/P25), not just the median (P50) path.',
      'Check max SWR 90%/95% targets to test spending flexibility during adverse sequences.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Success Rate %',
        meaning: 'Share of simulated paths ending with non-negative portfolio balance through the full horizon.',
      ),
      GuideMetricEntry(
        term: 'Funded Ratio (P50)',
        meaning: 'Median ending portfolio value divided by discounted goal/liability obligations.',
      ),
      GuideMetricEntry(
        term: 'PRNG Seed',
        meaning: 'Fixes random sampling so identical inputs reproduce the exact same simulation outputs.',
      ),
    ],
    pitfalls: [
      'Small changes in expected return or inflation compound massively over 30+ years.',
      'Pure Gaussian/normal assumptions understate multi-sigma crash tails.',
    ],
  ),
  'dca': StudioGuideContent(
    toolId: 'dca',
    title: 'DCA vs. Lump Sum Comparator',
    summary:
        'Compares investing cash all at once (Lump Sum) against spreading deployment evenly over N months (Dollar-Cost Averaging), optionally earning Rf on uninvested cash.',
    howToRead: [
      'Check the rolling win-rate — Lump Sum wins ~2/3 of upward-drifting windows, while DCA trims regret in drawdowns.',
      'Toggle cashEarnsRf to reflect Treasury-bill interest while waiting to deploy.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: r'LS Advantage ($ / %)',
        meaning: 'Ending wealth difference of Lump Sum minus Dollar-Cost Averaging over the window.',
      ),
      GuideMetricEntry(
        term: 'Deployment Window',
        meaning: 'Number of months over which capital phases into the target portfolio.',
      ),
    ],
    pitfalls: [
      'Extending DCA beyond 12–18 months mostly turns a risk-management choice into unintentional market timing.',
    ],
  ),
  'fixed_income': StudioGuideContent(
    toolId: 'fixed_income',
    title: 'Fixed Income & Bond Analytics',
    summary:
        'Computes bond pricing, Yield to Maturity (YTM), Macaulay/Modified duration, convexity, spot/forward yield curves, and Key Rate Duration (KRD) sensitivities.',
    quickSteps: [
      'Enter coupon, maturity, yield/price, and shock assumptions.',
      'Inspect duration, convexity, and KRD bars for rate-curve sensitivity.',
      'Continue to TIPS Ladder or Portfolio Backtest to integrate fixed income.',
    ],
    nextToolIds: ['tips_ladder', 'portfolio_backtest'],
    howToRead: [
      'Estimate first-order price shock as ΔP/P ≈ −ModDur·Δy + 0.5·Conv·(Δy)².',
      'Inspect KRD bars to see whether a bond is exposed to front-end Fed policy or long-end inflation expectations.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Modified Duration',
        meaning: 'Approximate percentage price change for a +100 bps (+1%) parallel shift in yield.',
      ),
      GuideMetricEntry(
        term: 'Convexity',
        meaning: 'Curvature adjustment capturing why bond prices rise slightly more when yields drop than they fall when yields rise.',
      ),
      GuideMetricEntry(
        term: 'Key Rate Duration (KRD)',
        meaning: 'Sensitivity to a local shock at one maturity node while holding the rest of the curve flat.',
      ),
    ],
    pitfalls: [
      'Duration assumes small parallel curve shifts; non-parallel twists require KRD analysis.',
    ],
  ),
  'retirement_fire': StudioGuideContent(
    toolId: 'retirement_fire',
    title: 'Retirement, FIRE & Projections',
    summary:
        'Projects Lean, Regular, Fat, and Coast FIRE milestones, savings-rate timelines, compounding paths, and guardrail drawdown sustainability.',
    quickSteps: [
      'Enter age, savings, contributions, spending, and real return/inflation assumptions.',
      'Review FIRE milestones and safe withdrawal sensitivity in real dollars.',
      'Stress-test spending rules in Dynamic Withdrawals or Monte Carlo.',
    ],
    nextToolIds: ['monte_carlo', 'dynamic_withdrawal', 'social_security'],
    howToRead: [
      'Use real (inflation-adjusted) dollars to avoid overstating purchasing power decades ahead.',
      'Compare spending guardrails to test how flexible withdrawals raise safe retirement age.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'FIRE Number',
        formula: 'Annual Spending / SWR',
        meaning: 'Target investable portfolio required to sustain spending at your chosen Safe Withdrawal Rate.',
      ),
      GuideMetricEntry(
        term: 'Coast FIRE',
        meaning: r'Amount already saved today that compounds to your FIRE target by retirement age with $0 new contributions.',
      ),
    ],
    pitfalls: [
      'Sequence-of-returns risk hits hardest in the 5 years right before and after retiring.',
    ],
  ),
  'retirement_guided': StudioGuideContent(
    toolId: 'retirement_guided',
    title: 'Retirement Guided Flow',
    summary:
        'Four-step planning wizard covering goals, savings fan projection, Social Security timing bridge, and stress-testing.',
    howToRead: [
      'Walk step-by-step; earlier inputs carry forward cleanly across every stage.',
      'Inspect the bridge years between retirement and Social Security start age for liquidity gaps.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Social Security Bridge',
        meaning: 'Extra portfolio withdrawals needed before delayed claiming benefits begin.',
      ),
      GuideMetricEntry(
        term: 'Delayed Claiming Credit',
        meaning: 'Higher inflation-indexed lifetime income earned by deferring claiming past early eligibility.',
      ),
    ],
    pitfalls: [
      'Underestimating healthcare costs or ignoring taxable vs. Roth withdrawal sequencing distorts net cashflow.',
    ],
  ),
  'roth_traditional': StudioGuideContent(
    toolId: 'roth_traditional',
    title: 'Roth vs. Traditional Tax Analyzer',
    summary:
        'Compares after-tax retirement wealth of Roth vs. Traditional contributions across current and future marginal tax rates, horizons, and contribution limits.',
    howToRead: [
      'Roth wins when future marginal tax rate exceeds current marginal tax rate (and vice versa).',
      'Always compare on an equal after-tax dollar outlay (Traditional tax savings invested separately).',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Break-Even Tax Rate',
        meaning: 'Retirement marginal tax rate where Roth and Traditional deliver identical after-tax wealth.',
      ),
    ],
    pitfalls: [
      'Comparing pre-tax Traditional dollars directly against post-tax Roth dollars biases the result toward Roth.',
    ],
  ),
  'tvm_loan': StudioGuideContent(
    toolId: 'tvm_loan',
    title: 'TVM, Cash Flow & Loan Studio',
    summary:
        'Solves present/future value (PV/FV), uneven cashflow metrics (NPV, IRR, payback), extra-payment amortization schedules, and refinance break-even comparisons.',
    howToRead: [
      'Check NPV alongside IRR — IRR can be misleading or multiple-valued on alternating cashflow signs.',
      'On refinance comparisons, verify break-even months fit inside your expected holding period.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'NPV (Net Present Value)',
        meaning: 'Discounted sum of future cash inflows minus initial outlay at your hurdle rate.',
      ),
      GuideMetricEntry(
        term: 'IRR',
        meaning: 'Discount rate that sets NPV exactly to zero.',
      ),
    ],
    pitfalls: [
      'Mixing nominal cashflows with real discount rates (or annual rates with monthly periods) breaks compounding math.',
    ],
  ),
  'options_stress': StudioGuideContent(
    toolId: 'options_stress',
    title: 'Options & Market Stress Lab',
    summary:
        'Models Black-Scholes pricing, Greeks, multi-leg payoff diagrams, implied volatility solving, put-call parity checks, and historical crash stress replays.',
    howToRead: [
      'Inspect expiry payoff AND T+0 theoretical curve — time value decays nonlinearly near expiration.',
      'Check net Delta, Gamma, Theta, and Vega together to avoid hidden directional or vol-crush bets.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Delta (Δ) / Gamma (Γ)',
        meaning: r'First- and second-order price sensitivity to a $1 move in the underlying.',
      ),
      GuideMetricEntry(
        term: 'Theta (Θ) / Vega (ν)',
        meaning: 'Sensitivity to one day of time decay and a +1% implied volatility shift.',
      ),
      GuideMetricEntry(
        term: 'Implied Volatility (IV)',
        meaning: 'Market-implied annualized volatility backed out of the observed option price.',
      ),
    ],
    pitfalls: [
      'Black-Scholes assumes constant volatility and continuous trading — real markets exhibit skew and overnight gaps.',
    ],
  ),
  'valuation': StudioGuideContent(
    toolId: 'valuation',
    title: 'Equity Valuation & 10-K Analyzer',
    summary:
        'Combines multi-stage DCF intrinsic value, Graham Number, 5-stage DuPont ROE decomposition, and Altman Z-Score distress screening.',
    howToRead: [
      'Check sensitivity to WACC and terminal growth — terminal value often drives 60–80% of DCF equity value.',
      'Use DuPont to verify whether high ROE stems from margins/efficiency or elevated financial leverage.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'WACC',
        meaning: 'Blended after-tax cost of debt and equity capital used to discount free cash flows.',
      ),
      GuideMetricEntry(
        term: 'DuPont ROE (5-Stage)',
        meaning: 'Breaks ROE into tax burden, interest burden, EBIT margin, asset turnover, and leverage.',
      ),
      GuideMetricEntry(
        term: 'Altman Z-Score',
        meaning: 'Balance-sheet distress score (< 1.81 distress zone, 1.81–2.99 grey, > 2.99 safe for manufacturers).',
      ),
    ],
    pitfalls: [
      'Altman Z-Score thresholds vary sharply for banks, REITs, and asset-light software businesses.',
    ],
  ),
  'econ_cost': StudioGuideContent(
    toolId: 'econ_cost',
    title: 'Econ & Managerial Cost Studio',
    summary:
        'Interactive microeconomics and cost-volume-profit tools covering break-even analysis, supply/demand equilibrium with deadweight loss, and consumer utility.',
    howToRead: [
      'Watch contribution margin per unit relative to fixed costs to gauge operating leverage.',
      'Deadweight loss grows with the square of a tax or price-wedge distortion.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Contribution Margin',
        formula: 'Price − Variable Cost',
        meaning: 'Dollars per unit available to cover fixed costs and generate operating profit.',
      ),
      GuideMetricEntry(
        term: 'Deadweight Loss (DWL)',
        meaning: 'Lost total surplus from trades prevented by taxes, tariffs, or price controls.',
      ),
    ],
    pitfalls: [
      'Linear CVP models ignore capacity cliffs, volume discounts, and step-fixed costs.',
    ],
  ),
  'sensitivity_heatmap': StudioGuideContent(
    toolId: 'sensitivity_heatmap',
    title: 'Sensitivity Heatmaps',
    summary:
        'Sweeps two assumptions simultaneously (e.g., return vs. volatility or spending vs. inflation) across a 2D grid to expose fragile pass/fail cliffs.',
    howToRead: [
      'Import your base case from Monte Carlo, then look for wide green plateaus rather than razor-thin optimal edges.',
      'Use danger zones to identify which single assumption poses the biggest failure risk.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Stability Plateau',
        meaning: 'Broad region where nearby parameter perturbations keep plan outcomes acceptable.',
      ),
    ],
    pitfalls: [
      '2D sweeps hold all other inputs fixed — correlated shocks (e.g., stagflation) require the What-If Sandbox.',
    ],
  ),
  'what_if_sandbox': StudioGuideContent(
    toolId: 'what_if_sandbox',
    title: 'What-If Sandbox',
    summary:
        'Non-destructive scenario branching engine that lets you fork macro shocks off a pinned BASE envelope, assign probabilities, and inspect policy scorecards.',
    howToRead: [
      'The BASE branch stays immutable so every fork compares apples-to-apples against the same snapshot.',
      'Review probability-weighted outcomes alongside the worst individual branch.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Branch Probability',
        meaning: 'Assigned scenario weight used to compute expected outcomes across mutually exclusive futures.',
      ),
      GuideMetricEntry(
        term: 'IC Policy Scorecard',
        meaning: 'Side-by-side summary of pass/fail guardrails and audit flags across branches.',
      ),
    ],
    pitfalls: [
      'Over-weighting a single optimistic branch hides severe tail losses in stress branches.',
    ],
  ),
  'factor_xray': StudioGuideContent(
    toolId: 'factor_xray',
    title: 'Factor X-Ray & ETF Overlap',
    summary:
        'Combines return-based multi-factor OLS decomposition with look-through ETF constituent overlap, duplicate exposure flags, and effective holdings (1 / HHI).',
    quickSteps: [
      'Load your portfolio tickers (or paste custom ETF constituent holdings).',
      'Inspect factor betas, pairwise overlap >= 60%, and effective holdings.',
      'Re-check weights in Optimizer or inspect tail co-exceedance next.',
    ],
    nextToolIds: ['portfolio_optimizer', 'factor_regression', 'tail_risk'],
    howToRead: [
      'Factor beta bars show portfolio excess-return sensitivity and variance contribution alongside statistical significance (* / ** / ***).',
      'Weighted overlap measures the sum of min(w_A, w_B) across shared holdings; >= 60% flags redundant fund pairs.',
      'Use "Paste Custom Holdings" to replace built-in illustrative sample ETF disclosures with exact CSV/JSON constituents.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Weighted Overlap',
        formula: 'sum min(w_A,i, w_B,i)',
        meaning: 'Fraction of two funds invested in identical underlying securities at the same weights.',
      ),
      GuideMetricEntry(
        term: 'Effective Holdings (1 / HHI)',
        meaning: 'Diversification-adjusted count of underlying stocks; falls quickly when funds share mega-cap weights.',
      ),
      GuideMetricEntry(
        term: 'Factor Variance Share',
        meaning: 'Share of excess-return variance explained by active Fama-French/Carhart factors vs. idiosyncratic residual risk.',
      ),
    ],
    pitfalls: [
      'Holding 3–4 broad US ETFs often looks diversified by fund count while concentrating heavily in the same top 10 stocks.',
      'Built-in sample ETF profiles are illustrative approximations until replaced with live or pasted constituent disclosures.',
    ],
    limitations:
        'Return regressions require aligned monthly history; missing duration/credit factor series are marked unavailable instead of zero-filled.',
  ),
  'hypothesis_journal': StudioGuideContent(
    toolId: 'hypothesis_journal',
    title: 'Hypothesis Journal & Calibration',
    summary:
        'Structured investment decision log capturing pre-registered theses, invalidation levels, snapshot hashes (`snap_...`), counterfactual benchmarks, calibration metrics, and reproducible IC memos.',
    howToRead: [
      'Record theses and confidence (1–5) *before* outcomes are known to defeat hindsight bias.',
      'Review calibration buckets to spot overconfidence (stated confidence >> realized hit rate).',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Brier Score',
        formula: 'mean((p − outcome)²)',
        meaning: 'Proper scoring rule measuring probabilistic accuracy (0 = perfect; 0.25 = coin flip at 50%).',
      ),
      GuideMetricEntry(
        term: 'Overconfidence Gap',
        meaning: 'Average stated probability minus actual hit rate across reviewed theses.',
      ),
      GuideMetricEntry(
        term: 'Counterfactual Benchmark',
        meaning: 'Alternative holding (e.g., SGOV) used to test whether a swap beat doing nothing or holding cash.',
      ),
    ],
    pitfalls: [
      'Editing thesis reasoning after outcomes arrive invalidates calibration statistics — append post-mortem reviews instead.',
    ],
  ),
  'tax_location': StudioGuideContent(
    toolId: 'tax_location',
    title: 'Asset Location Optimizer',
    summary:
        'Places asset classes across Roth, Traditional, and Taxable accounts to minimize lifetime tax drag relative to a pro-rata baseline.',
    howToRead: [
      'Compare optimized after-tax wealth against pro-rata placement over your chosen horizon.',
      'Check NIIT and state tax assumptions before shifting high-yield bonds or REITs into taxable.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Tax Drag',
        meaning: 'Annualized compounding loss from taxes on dividends, interest, and realized capital gains.',
      ),
      GuideMetricEntry(
        term: 'Location Alpha',
        meaning: 'After-tax ending-wealth advantage of optimal placement over holding identical weights in every account.',
      ),
    ],
    pitfalls: [
      'Ignoring future RMD tax rates can over-allocate high-growth equities to Traditional rather than Roth space.',
    ],
  ),
  'tax_phase2': StudioGuideContent(
    toolId: 'tax_phase2',
    title: 'Roth Conversion & TLH Simulator',
    summary:
        'Models multi-year Roth conversion ladders during low-income gap years and Tax-Loss Harvesting with IRS \$3k ordinary-income caps and loss carryforwards.',
    howToRead: [
      'Check breakeven tax-rate spread: conversions add value when conversion marginal rate is below future RMD rate.',
      'Track harvested loss carryforwards separately from immediate \$3k ordinary-income deductions.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Conversion Spread',
        meaning: 'Difference between future expected RMD tax rate and current Roth conversion tax rate.',
      ),
      GuideMetricEntry(
        term: 'Carryforward Loss',
        meaning: 'Realized capital losses exceeding annual gains plus the \$3k ordinary-income deduction, carried forward indefinitely.',
      ),
    ],
    pitfalls: [
      'Tax-Loss Harvesting defers taxes by lowering cost basis — it is not a permanent tax forgiveness if liquidated at higher rates later.',
    ],
  ),
  'trading_friction': StudioGuideContent(
    toolId: 'trading_friction',
    title: 'Trading Friction & Swap Evaluator',
    summary:
        'Estimates real-world execution costs (half-spreads, market-impact slippage, commissions) and optional taxable gain drag for swap-vs-hold and rebalance decisions.',
    howToRead: [
      'Compare total friction in basis points against expected gross edge over your holding horizon.',
      'Treat "Marginal" verdicts cautiously: estimation noise often exceeds a thin net cushion.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'One-Way Friction (bps)',
        formula: 'halfSpreadBps + slippageBps',
        meaning: 'Proportional execution cost incurred on each side (buy or sell) of a trade.',
      ),
      GuideMetricEntry(
        term: 'Breakeven Edge',
        meaning: 'Minimum cumulative gross outperformance required to recoup execution and realized capital gains drag.',
      ),
    ],
    pitfalls: [
      'Forgetting taxable unrealized gains on appreciated positions routinely turns a seemingly attractive factor swap negative.',
    ],
  ),
  'dynamic_withdrawal': StudioGuideContent(
    toolId: 'dynamic_withdrawal',
    title: 'Dynamic Retirement Withdrawals',
    summary:
        'Compares Fixed Real, Guyton-Klinger guardrails, Variable Percentage Withdrawal (VPW), and CAPE-based spending rules across identical fat-tailed return paths with Gompertz-Makeham mortality-weighted survival.',
    quickSteps: [
      'Set portfolio balance, initial spending, retirement age, and return model.',
      'Compare survival probabilities vs. spending volatility across all 4 strategies.',
      'Pair with Social Security or TIPS Ladder to lock in a spending floor.',
    ],
    nextToolIds: ['social_security', 'tips_ladder', 'monte_carlo'],
    howToRead: [
      'Compare mortality-weighted survival alongside fixed-horizon survival to reflect actual longevity probabilities.',
      'Weigh higher survival rates against spending volatility and worst-5% annual spending.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Mortality-Weighted Survival',
        meaning: 'Probability that the portfolio remains funded until death under the chosen SSA-style mortality curve.',
      ),
      GuideMetricEntry(
        term: 'VPW (Variable Percentage Withdrawal)',
        meaning: 'Annuity-due payout rate recalculated each year from remaining horizon and expected real return.',
      ),
    ],
    pitfalls: [
      'Flexible spending rules protect portfolios from ruin by shifting market risk onto retiree lifestyle volatility.',
    ],
  ),
  'regime_switching': StudioGuideContent(
    toolId: 'regime_switching',
    title: 'Markov Regime-Switching Stress',
    summary:
        'Simulates correlated equity, bond, and cash returns across four persistent macro regimes (Disinflation, Zero-Rate Melt-Up, Stagflation, Liquidity Crunch) with Student-t fat tails and a single-Gaussian baseline.',
    howToRead: [
      'Check regime tail penalty: positive values show how much deeper crisis losses run compared to a stationary normal model.',
      'Inspect stationary shares and expected sojourn durations to verify transition matrix realism.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Regime Tail Penalty',
        meaning: 'Difference between Gaussian baseline 95% terminal VaR and regime-switching 95% terminal VaR.',
      ),
      GuideMetricEntry(
        term: 'Expected Duration',
        formula: '1 / (1 − P_ii)',
        meaning: 'Average consecutive months spent inside a macro regime before transitioning.',
      ),
    ],
    pitfalls: [
      'Equity-bond correlations flip positive during stagflation, eroding traditional 60/40 diversification.',
    ],
  ),
  'tail_risk': StudioGuideContent(
    toolId: 'tail_risk',
    title: 'Tail Risk & Copula Diagnostics',
    summary:
        'Compares Gaussian, Cornish-Fisher, historical, IID bootstrap, and circular block bootstrap VaR/CVaR alongside Gaussian vs. Student-t copula joint crash co-exceedance.',
    quickSteps: [
      'Select 2+ tickers and choose confidence level (95% or 99%).',
      'Compare Gaussian vs. Cornish-Fisher vs. bootstrap VaR/CVaR and copula stress.',
      'Run Regime Switching or adjust weights in Optimizer if tails cluster.',
    ],
    nextToolIds: ['regime_switching', 'portfolio_optimizer', 'factor_xray'],
    howToRead: [
      'Watch for Cornish-Fisher non-monotonicity warnings when skewness or excess kurtosis is extreme; prefer historical or bootstrap CVaR.',
      'Compare IID vs. block bootstrap cumulative tails to detect volatility clustering.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Non-Normal Tail Penalty',
        meaning: 'Gap between Gaussian VaR and Cornish-Fisher modified VaR caused by skewness and fat tails.',
      ),
      GuideMetricEntry(
        term: 'Lower-Tail Co-Exceedance (5%)',
        meaning: 'Average empirical probability that two assets simultaneously fall inside their worst 5% tail.',
      ),
    ],
    pitfalls: [
      'Bootstrap estimates remain bounded by historical extremes observed in the sample window.',
    ],
  ),
  'synthetic_benchmark': StudioGuideContent(
    toolId: 'synthetic_benchmark',
    title: 'Synthetic Benchmark Builder',
    summary:
        'Constructs custom benchmarks — weighted baskets (including Mag-7 exclusions), CPI/inflation + spread, risk-free + spread, or composite blends — net of rebalance costs and annual fees.',
    howToRead: [
      'Check dynamicAvailable vs. commonWindow policy warnings when constituents have staggered inception dates.',
      'Track totalCostDrag and totalFeeDrag alongside annualized turnover to confirm implementability.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'One-Way Turnover',
        formula: '0.5 · Σ |w_target − w_pre|',
        meaning: 'Fraction of portfolio value traded per rebalance event.',
      ),
      GuideMetricEntry(
        term: 'Cost & Fee Drag',
        meaning: 'Cumulative multiplicative return reduction from rebalance transaction bps and annual fees.',
      ),
    ],
    pitfalls: [
      'Equal-weight exclusions renormalize remaining constituents and can introduce unintended small-cap or sector tilts.',
    ],
  ),
  'social_security': StudioGuideContent(
    toolId: 'social_security',
    title: 'Social Security & TIPS Ladder',
    summary:
        'Coordinates Social Security claiming ages (62–70) for single or married couples using SSA-style mortality weighting, and builds a cash-flow-matched real TIPS ladder covering the net spending gap.',
    howToRead: [
      'Compare PV Lifetime Benefit at your chosen real discount rate — break-even age alone ignores time value of money and mortality risk.',
      'For married couples, delaying the higher earner often maximizes joint survivor protection even when break-even exceeds 80.',
      'In the TIPS ladder, longer-dated rungs pay coupons that reduce the par needed in earlier years via backward induction.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Monthly Factor',
        meaning: 'Early reduction (−5/9% first 36 mo, −5/12% thereafter) or delayed retirement credit (+8%/yr past FRA 67).',
      ),
      GuideMetricEntry(
        term: 'Survivor Step-Up',
        meaning: 'When one spouse passes away, the survivor keeps the larger of the two household benefits.',
      ),
      GuideMetricEntry(
        term: 'Funding Ratio',
        formula: 'Portfolio ÷ Ladder Real Cost',
        meaning: 'Values ≥ 1.0 indicate current assets can fully lock in the target real floor.',
      ),
    ],
    pitfalls: [
      'Ignoring taxes on up to 85% of Social Security benefits overstates net after-tax income.',
      'Modeling a flat real yield hides curve slope risk; verify against current Treasury real yields.',
    ],
    limitations:
        'Uses Gompertz-Makeham SSA-style period survival curves from dynamic_withdrawal_engine.dart; excludes WEP/GPO edge cases and future legislative benefit adjustments.',
  ),
  'tips_ladder': StudioGuideContent(
    toolId: 'tips_ladder',
    title: 'TIPS Ladder Builder',
    summary:
        'Computes exact annual TIPS rung par values and real market costs matching a target real spending floor net of Social Security or pension offsets.',
    howToRead: [
      'Check remainingPortfolioAfterLadder to size the growth sleeve left for discretionary spending and longevity.',
      'Inspect modified duration to gauge sensitivity if you sell rungs prior to maturity.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Par Needed',
        meaning: 'Face value in today’s real dollars maturing each year after subtracting coupons from longer-dated rungs.',
      ),
      GuideMetricEntry(
        term: 'Real Cost',
        meaning: 'Estimated purchase price today discounting principal and coupons at each rung’s real yield.',
      ),
    ],
    pitfalls: [
      'Annual-coupon math slightly approximates Treasury semi-annual cash flows.',
      'Real-yield taxation of phantom CPI inflation adjustments applies inside taxable accounts.',
    ],
  ),
  'balance_sheet': StudioGuideContent(
    toolId: 'balance_sheet',
    title: 'Personal Balance Sheet',
    summary:
        'Aggregates liquid investments, real estate/mortgages, unvested RSUs, ISOs (simplified AMT exposure), pensions, Social Security PV (via the shared claiming engine), and discounted human capital.',
    howToRead: [
      'Distinguish Liquid Net Worth (spendable near term) from Tangible Net Worth (includes home equity) and Comprehensive Net Worth (adds equity comp, pension/SS PV, and human capital).',
      'Watch real estate LTV (>80%), illiquidity share (>70%), and simplified ISO AMT warnings.',
      'Compare Selected vs. Optimal Social Security PV to see claiming-age upside without duplicating calculations.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Human Capital PV',
        meaning: 'Present value of remaining after-tax working earnings discounted at realEarningsGrowth vs realDiscountRate.',
      ),
      GuideMetricEntry(
        term: 'ISO Bargain Element',
        formula: 'shares · max(0, FMV − strike)',
        meaning: 'Spread subject to AMT preference adjustment when exercising ISOs and holding past year-end.',
      ),
      GuideMetricEntry(
        term: 'Monthly Debt Service',
        meaning: 'Sum of amortizing mortgage P&I payments plus monthly non-mortgage debt obligations.',
      ),
    ],
    pitfalls: [
      'Simplified AMT assumes a single flat exemption and 28% rate; verify tax projections with a CPA before exercising ISOs.',
      'Human capital depends on job stability and career growth correlation with equity markets.',
    ],
  ),
  'fx_decomposition': StudioGuideContent(
    toolId: 'fx_decomposition',
    title: 'FX Return Decomposition & Hedging',
    summary:
        'Splits unhedged USD returns exactly into local-currency return, FX move, and multiplicative cross-term, and models hedged carry from short-rate differentials.',
    howToRead: [
      'Confirm quote convention: DEXUSEU/DEXUSUK quote USD per foreign unit, while DEXJPUS/DEXCAUS quote foreign units per USD.',
      'Compare unhedged vs hedged annualized volatility to see whether currency risk adds diversification or noise.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Cross-Term',
        formula: 'r_local × r_fx',
        meaning: 'Exact interaction term ensuring local + FX + cross equals USD return identically.',
      ),
      GuideMetricEntry(
        term: 'Hedge Carry',
        formula: '(r_dom − r_for) / periodsPerYear',
        meaning: 'Approximates forward points earned or paid when hedging FX exposure.',
      ),
    ],
    pitfalls: [
      'Historical spot FX series exclude forward-contract roll slippage and ETF hedge fees.',
    ],
  ),
  'tax_loss_harvesting': StudioGuideContent(
    toolId: 'tax_loss_harvesting',
    title: 'Tax-Loss Harvesting & Wash-Sale Tracker',
    summary:
        'Scans taxable lots for harvestable unrealized losses, enforces ±30-day wash-sale checks across accounts and substantially-identical ETF groups, and ranks substitute ETFs net of trading friction.',
    quickSteps: [
      'Add or import taxable lots plus any recent buys across taxable/IRA accounts.',
      'Review flagged ±30-day wash-sale conflicts and ranked substitute ETFs.',
      'Confirm net tax alpha exceeds friction, then export or review tax location.',
    ],
    nextToolIds: ['tax_location', 'trading_friction', 'balance_sheet'],
    howToRead: [
      'Resolve any flagged wash-sale rows (including DRIP/IRA buys within ±30 calendar days) before placing trades.',
      'Focus on Net Tax Alpha = Gross Tax Savings − Round-Trip Spread/Slippage Friction.',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: '30-Day Wash-Sale Window',
        meaning: 'Checks 30 days before and after the sale date inclusively across taxable and tax-advantaged accounts.',
      ),
      GuideMetricEntry(
        term: 'Net Tax Alpha',
        meaning: 'Estimated ST/LT federal + state tax savings minus bid/ask and slippage friction.',
      ),
    ],
    pitfalls: [
      'IRS rules on substantially-identical funds are qualitative; review borderline index pairs with a tax advisor.',
      'Remember tax deferral lowers basis on the replacement lot — long-term benefit depends on future tax rates and compounding.',
    ],
  ),
  'pipeline_studio': StudioGuideContent(
    toolId: 'pipeline_studio',
    title: 'Visual Pipeline Canvas',
    summary:
        'Visual DAG editor over the pure-Dart pipeline_runner recipe schema (schemaVersion: 1). Chain calculation engines and utility audits using \$ref bindings, deterministic seeds, asOfDate cutoffs, and combined RunMemoExporter Markdown.',
    quickSteps: [
      'Pick a starter template or paste a JSON recipe from your external AI.',
      'Inspect node inputs, \$ref bindings, and dependency edges.',
      'Click Run Pipeline and copy the combined Markdown memo or replay token.',
    ],
    nextToolIds: ['portfolio_backtest', 'factor_xray', 'monte_carlo'],
    howToRead: [
      'Solid accent arrows represent \$ref output-to-input data bindings; dashed arrows represent dependsOn ordering links.',
      'Click any node to edit dependencies, \$ref bindings, or raw inputs JSON; drag nodes to organize the layout.',
      'Run Pipeline executes strictly through PipelineDagEngine and halts immediately when AssumptionAuditor raises a critical flag (if enabled).',
    ],
    keyMetrics: [
      GuideMetricEntry(
        term: 'Execution Order',
        meaning: 'Deterministic topological sort computed from dependsOn and \$ref dependencies.',
      ),
      GuideMetricEntry(
        term: 'z1: Replay Token',
        meaning: 'Lossless compressed token encoding the canonical recipe so CLI, MCP, and UI reproduce the exact same runIds.',
      ),
    ],
    pitfalls: [
      'Series-backed tools inside Pipeline Studio resolve bundled factor_data.json tickers (IJS, IWN, RZV, VBR, IWM, VTV, VUG, MKT) or inlineSeries; use the headless CLI for full Market DB SQLite lookups.',
      'Circular dependencies or dangling \$ref step IDs block execution until resolved.',
    ],
  ),
};

import 'package:material_ui/material_ui.dart';

import '../features/investment_db/investment_db_studio_launcher.dart';
import '../features/investment_db/ui/screens/econ_reports_screen.dart';
import '../features/investment_db/ui/screens/fred_calendar_view.dart';
import '../features/investment_db/ui/screens/markets_screen.dart';
import '../features/investment_db/ui/screens/spike_attribution_screen.dart';
import '../features/investment_db/ui/screens/stress_lab_screen.dart';
import '../screens/asset_analytics_screen.dart';
import '../screens/dev_inspector_screen.dart';
import '../screens/portfolio_drift_screen.dart';
import '../screens/sensitivity_heatmap_screen.dart';
import '../screens/what_if_sandbox_screen.dart';
import '../screens/asset_correlation_screen.dart';
import '../screens/balance_sheet_screen.dart';
import '../screens/black_litterman_screen.dart';
import '../screens/capm_regression_screen.dart';
import '../screens/dca_comparator_screen.dart';
import '../screens/econ_cost_screen.dart';
import '../screens/efficient_frontier_screen.dart';
import '../screens/factor_regression_screen.dart';
import '../screens/factor_xray_screen.dart';
import '../screens/fixed_income_screen.dart';
import '../screens/fund_screener_screen.dart';
import '../screens/hypothesis_journal_screen.dart';
import '../screens/manager_performance_screen.dart';
import '../screens/monte_carlo_screen.dart';
import '../screens/options_stress_screen.dart';
import '../screens/pca_screen.dart';
import '../screens/pipeline_canvas_screen.dart';
import '../screens/portfolio_backtest_screen.dart';
import '../screens/portfolio_optimizer_screen.dart';
import '../screens/retirement_fire_screen.dart';
import '../screens/retirement_guided_screen.dart';
import '../screens/retirement_income_screen.dart';
import '../screens/roth_traditional_screen.dart';
import '../screens/tactical_allocation_screen.dart';
import '../screens/tax_loss_harvesting_screen.dart';
import '../screens/template_gallery_screen.dart';
import '../screens/tvm_loan_screen.dart';
import '../screens/valuation_screen.dart';

enum StudioDomain {
  home,
  markets,
  factors,
  portfolios,
  simulation,
  screener,
  journal,
}

class StudioDomainMeta {
  final StudioDomain domain;
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  const StudioDomainMeta({
    required this.domain,
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });
}

class StudioTool {
  final String id;
  final String title;
  final String shortTitle;
  final String description;
  final StudioDomain domain;
  final String milestone;
  final bool isReady;
  final WidgetBuilder builder;

  const StudioTool({
    required this.id,
    required this.title,
    required this.shortTitle,
    required this.description,
    required this.domain,
    required this.milestone,
    required this.isReady,
    required this.builder,
  });
}

const studioDomains = [
  StudioDomainMeta(
    domain: StudioDomain.home,
    label: 'Home',
    icon: Icons.home_outlined,
    selectedIcon: Icons.home,
  ),
  StudioDomainMeta(
    domain: StudioDomain.markets,
    label: 'Markets',
    icon: Icons.candlestick_chart_outlined,
    selectedIcon: Icons.candlestick_chart,
  ),
  StudioDomainMeta(
    domain: StudioDomain.factors,
    label: 'Factors',
    icon: Icons.scatter_plot_outlined,
    selectedIcon: Icons.scatter_plot,
  ),
  StudioDomainMeta(
    domain: StudioDomain.portfolios,
    label: 'Portfolios',
    icon: Icons.pie_chart_outline,
    selectedIcon: Icons.pie_chart,
  ),
  StudioDomainMeta(
    domain: StudioDomain.simulation,
    label: 'Simulation',
    icon: Icons.show_chart_outlined,
    selectedIcon: Icons.show_chart,
  ),
  StudioDomainMeta(
    domain: StudioDomain.screener,
    label: 'Screener',
    icon: Icons.table_chart_outlined,
    selectedIcon: Icons.table_chart,
  ),
  StudioDomainMeta(
    domain: StudioDomain.journal,
    label: 'Journal',
    icon: Icons.menu_book_outlined,
    selectedIcon: Icons.menu_book,
  ),
];

List<StudioTool> buildStudioTools() => [
  // Home / Dev
  if (kShowDevInspector)
    StudioTool(
      id: 'template-gallery',
      title: 'Template Gallery',
      shortTitle: 'Templates',
      description:
          'Interactive preview of the 4 reusable M3 studio page templates.',
      domain: StudioDomain.home,
      milestone: 'M1',
      isReady: true,
      builder: (_) => const TemplateGalleryScreen(),
    ),

  // Factors & Regression (M2)
  StudioTool(
    id: 'factor-lab',
    title: 'Factor Regression & Style Analysis',
    shortTitle: 'Factor Lab',
    description: 'CAPM, FF3, Carhart 4, FF5, FF6 OLS regressions, rolling drift & attribution.',
    domain: StudioDomain.factors,
    milestone: 'M1',
    isReady: true,
    builder: (_) => const FactorRegressionScreen(),
  ),
  StudioTool(
    id: 'factor-xray',
    title: 'Factor X-Ray & ETF Overlap',
    shortTitle: 'Factor X-Ray',
    description: 'Multi-factor OLS decomposition, pairwise ETF overlap & look-through holdings.',
    domain: StudioDomain.factors,
    milestone: 'M2',
    isReady: true,
    builder: (_) => const FactorXrayScreen(),
  ),
  StudioTool(
    id: 'capm-sml',
    title: 'Fund Regression (CAPM / SML)',
    shortTitle: 'CAPM / SML',
    description: 'Security Market Line scatter, benchmark alpha/beta scorecard & universe filter.',
    domain: StudioDomain.factors,
    milestone: 'M2',
    isReady: true,
    builder: (_) => const CapmRegressionScreen(),
  ),
  StudioTool(
    id: 'pca-eigen',
    title: 'PCA & Eigen-Portfolios',
    shortTitle: 'PCA',
    description: 'Principal component scree plot, loadings & orthogonal eigen-portfolios.',
    domain: StudioDomain.factors,
    milestone: 'M2',
    isReady: true,
    builder: (_) => const PcaScreen(),
  ),
  StudioTool(
    id: 'manager-perf',
    title: 'Manager Performance & Factor Matching',
    shortTitle: 'Manager Perf',
    description: 'Active return, tracking error, rolling excess return & style matching.',
    domain: StudioDomain.factors,
    milestone: 'M2',
    isReady: true,
    builder: (_) => const ManagerPerformanceScreen(),
  ),

  // Portfolios (M3)
  StudioTool(
    id: 'portfolio-backtest',
    title: 'Portfolio Backtest Studio',
    shortTitle: 'Backtest',
    description: 'Historical growth, drawdown, annual returns & Saved Portfolio integration.',
    domain: StudioDomain.portfolios,
    milestone: 'M3',
    isReady: true,
    builder: (_) => const PortfolioBacktestScreen(),
  ),
  StudioTool(
    id: 'efficient-frontier',
    title: 'Portfolio Optimization & Efficient Frontier',
    shortTitle: 'Efficient Frontier',
    description:
        'Mean-variance frontier curve, tangency & min-volatility weights.',
    domain: StudioDomain.portfolios,
    milestone: 'M3',
    isReady: true,
    builder: (_) => const EfficientFrontierScreen(),
  ),
  StudioTool(
    id: 'portfolio-optimizer',
    title: 'Portfolio Optimization Studio',
    shortTitle: 'Optimizer',
    description: 'Multi-objective solver (Max Sharpe, Risk Parity, HRP, Min CVaR, Utility) with Ledoit-Wolf shrinkage.',
    domain: StudioDomain.portfolios,
    milestone: 'M3',
    isReady: true,
    builder: (_) => const PortfolioOptimizerScreen(),
  ),
  StudioTool(
    id: 'black-litterman',
    title: 'Black-Litterman & Rolling Optimization',
    shortTitle: 'Black-Litterman',
    description:
        'Investor views, posterior weights & rolling allocation drift.',
    domain: StudioDomain.portfolios,
    milestone: 'M3',
    isReady: true,
    builder: (_) => const BlackLittermanScreen(),
  ),
  StudioTool(
    id: 'tactical-allocation',
    title: 'Tactical Asset Allocation',
    shortTitle: 'Tactical',
    description: 'Dual Momentum, SMA/EMA timing, Adaptive Allocation, Target Vol & Valuation.',
    domain: StudioDomain.portfolios,
    milestone: 'M5',
    isReady: true,
    builder: (_) => const TacticalAllocationScreen(),
  ),

  // Simulation & Income (M4 / M5)
  StudioTool(
    id: 'monte-carlo',
    title: 'Monte Carlo & Financial Goals',
    shortTitle: 'Monte Carlo',
    description: 'Percentile fan charts, withdrawal rules, glide paths & ALM.',
    domain: StudioDomain.simulation,
    milestone: 'M4',
    isReady: true,
    builder: (_) => const MonteCarloScreen(),
  ),
  StudioTool(
    id: 'dca-comparator',
    title: 'DCA vs. Lump Sum Comparator',
    shortTitle: 'DCA vs. LS',
    description:
        'Historical DCA vs. Lump Sum deployment, cash drag & rolling win-rate.',
    domain: StudioDomain.simulation,
    milestone: 'M5',
    isReady: true,
    builder: (_) => const DcaComparatorScreen(),
  ),
  StudioTool(
    id: 'fixed-income',
    title: 'Fixed Income & Bond Analytics',
    shortTitle: 'Fixed Income',
    description:
        'Duration, convexity, spot/forward curves & Key Rate Durations.',
    domain: StudioDomain.simulation,
    milestone: 'M4',
    isReady: true,
    builder: (_) => const FixedIncomeScreen(),
  ),
  StudioTool(
    id: 'retirement-guided',
    title: 'Retirement Guided Flow',
    shortTitle: 'Retirement Guide',
    description: '4-step wizard: goals, savings fan, Social Security bridge & stress-test.',
    domain: StudioDomain.simulation,
    milestone: 'M6',
    isReady: true,
    builder: (_) => const RetirementGuidedScreen(),
  ),
  StudioTool(
    id: 'retirement-income',
    title: 'Social Security & TIPS Ladder',
    shortTitle: 'SS & TIPS',
    description:
        'Single/married Social Security claiming optimizer (62–70) and cash-flow-matched real TIPS ladder.',
    domain: StudioDomain.simulation,
    milestone: 'P4',
    isReady: true,
    builder: (_) => const RetirementIncomeScreen(),
  ),
  StudioTool(
    id: 'retirement-fire',
    title: 'Retirement, FIRE & Projections',
    shortTitle: 'FIRE & Drawdown',
    description:
        'Lean/Fat/Coast FIRE, compounding projections & guardrail drawdown.',
    domain: StudioDomain.simulation,
    milestone: 'M6',
    isReady: true,
    builder: (_) => const RetirementFireScreen(),
  ),
  StudioTool(
    id: 'roth-traditional',
    title: 'Roth vs. Traditional Tax Analyzer',
    shortTitle: 'Roth vs. Trad',
    description:
        'Compare workplace Roth vs. Traditional 401(k)/IRA after-tax wealth & break-even tax rate.',
    domain: StudioDomain.simulation,
    milestone: 'M6',
    isReady: true,
    builder: (_) => const RothTraditionalScreen(),
  ),
  StudioTool(
    id: 'tvm-loans',
    title: 'TVM, Cash Flow & Loan Studio',
    shortTitle: 'TVM & Loans',
    description:
        'Present Value, NPV/IRR/Payback, extra-payment amortization & refi.',
    domain: StudioDomain.simulation,
    milestone: 'M6',
    isReady: true,
    builder: (_) => const TvmLoanScreen(),
  ),
  StudioTool(
    id: 'options-stress',
    title: 'Options & Market Stress Lab',
    shortTitle: 'Options & Stress',
    description:
        'Black-Scholes Greeks, multi-leg payoffs & historical crash stress.',
    domain: StudioDomain.simulation,
    milestone: 'M6',
    isReady: true,
    builder: (_) => const OptionsStressScreen(),
  ),

  // Screener & Matrix
  StudioTool(
    id: 'asset-analytics',
    title: 'Time-Series & Tail-Risk Workbench',
    shortTitle: 'Tail Risk',
    description: 'Rolling return/vol/Sharpe, skewness, kurtosis, VaR/CVaR & Ulcer Index.',
    domain: StudioDomain.screener,
    milestone: 'M5',
    isReady: true,
    builder: (_) => const AssetAnalyticsScreen(),
  ),
  StudioTool(
    id: 'fund-screener',
    title: 'Fund Screener & Rankings',
    shortTitle: 'Fund Screener',
    description:
        'Filter & rank funds by Sharpe, beta, drawdown & trailing returns.',
    domain: StudioDomain.screener,
    milestone: 'M4',
    isReady: true,
    builder: (_) => const FundScreenerScreen(),
  ),
  StudioTool(
    id: 'asset-correlation',
    title: 'Asset Correlation Matrix',
    shortTitle: 'Correlation',
    description:
        'Pairwise return correlation heatmap across active & imported tickers.',
    domain: StudioDomain.screener,
    milestone: 'M4',
    isReady: true,
    builder: (_) => const AssetCorrelationScreen(),
  ),
  StudioTool(
    id: 'valuation-10k',
    title: 'Equity Valuation & 10-K Analyzer',
    shortTitle: 'Valuation & 10-K',
    description: 'Multi-stage DCF, Graham Number, DuPont ROE & Altman Z-Score.',
    domain: StudioDomain.screener,
    milestone: 'M6',
    isReady: true,
    builder: (_) => const ValuationScreen(),
  ),
  StudioTool(
    id: 'econ-cost',
    title: 'Econ & Managerial Cost Studio',
    shortTitle: 'Econ & Cost',
    description:
        'Break-even CVP, Supply/Demand deadweight loss & Consumer Utility.',
    domain: StudioDomain.screener,
    milestone: 'M6',
    isReady: true,
    builder: (_) => const EconCostScreen(),
  ),
  StudioTool(
    id: 'markets-investigation',
    title: 'Markets — Ticker Investigation',
    shortTitle: 'Markets',
    description:
        'Sortable ticker table with daily close, % gain, 52W range, Morningstar-style matrix, P/E stats & RSI.',
    domain: StudioDomain.markets,
    milestone: 'DB',
    isReady: true,
    builder: (_) => InvestmentDbStudioLauncher(
      title: 'Markets — Ticker Investigation',
      builder: (db) => MarketsScreen(db: db),
    ),
  ),
  StudioTool(
    id: 'spike-attribution',
    title: 'Spike & Event Attribution',
    shortTitle: 'Spike Attribution',
    description:
        'Flag sharp volatility spikes, inspect T+5/T+20 follow-through, and log catalyst notes.',
    domain: StudioDomain.markets,
    milestone: 'DB',
    isReady: true,
    builder: (_) => InvestmentDbStudioLauncher(
      title: 'Spike & Event Attribution',
      builder: (db) => SpikeAttributionScreen(db: db),
    ),
  ),
  StudioTool(
    id: 'stress-backtest-lab',
    title: 'Stress & Backtest Lab',
    shortTitle: 'Stress Lab',
    description:
        'Historical regime replays, slippage-adjusted backtests, Sortino/Calmar/Alpha & custom DCA.',
    domain: StudioDomain.markets,
    milestone: 'DB',
    isReady: true,
    builder: (_) => InvestmentDbStudioLauncher(
      title: 'Stress & Backtest Lab',
      builder: (db) => StressLabScreen(db: db),
    ),
  ),
  StudioTool(
    id: 'econ-reports',
    title: 'Econ Reports — FRED Data Explorer',
    shortTitle: 'Econ Reports',
    description:
        'Sortable table of downloaded FRED macro series with interactive chart, advanced full-width view & recent observations.',
    domain: StudioDomain.markets,
    milestone: 'DB',
    isReady: true,
    builder: (_) => InvestmentDbStudioLauncher(
      title: 'Econ Reports — FRED Data Explorer',
      builder: (db) => EconReportsScreen(db: db),
    ),
  ),
  StudioTool(
    id: 'fred-calendar',
    title: 'FRED Macro Release Calendar',
    shortTitle: 'Macro Calendar',
    description:
        'Upcoming economic releases, FRED series guides, and macro event context.',
    domain: StudioDomain.markets,
    milestone: 'DB',
    isReady: true,
    builder: (_) => InvestmentDbStudioLauncher(
      title: 'FRED Macro Calendar',
      builder: (db) => Scaffold(
        body: FredCalendarView(db: db),
      ),
    ),
  ),
  StudioTool(
    id: 'hypothesis-journal',
    title: 'Hypothesis & Event Journal',
    shortTitle: 'Journal',
    description:
        'Log immutable market theses, append post-mortem reviews, track calibration hit rates & check swap friction.',
    domain: StudioDomain.journal,
    milestone: 'DB',
    isReady: true,
    builder: (_) => const HypothesisJournalScreen(),
  ),
  StudioTool(
    id: 'research-10k',
    title: 'Research & 10-K Analyzer',
    shortTitle: 'Research & 10-K',
    description:
        'Live SEC filings, news feeds, financial statements, and 10-K health scoring.',
    domain: StudioDomain.markets,
    milestone: 'DB',
    isReady: true,
    builder: (_) => const ResearchStudioHost(),
  ),
  StudioTool(
    id: 'market-db-setup',
    title: 'Market DB Setup & Pipeline',
    shortTitle: 'DB Setup',
    description:
        'Configure local market_data.db path, API keys, and ticker/macro sync pipeline.',
    domain: StudioDomain.markets,
    milestone: 'DB',
    isReady: true,
    builder: (_) => const MarketDbSetupHost(),
  ),
  StudioTool(
    id: 'portfolio-drift-alerts',
    title: 'Portfolio Drift & Regime Alerts',
    shortTitle: 'Drift Alerts',
    description:
        'Track saved target allocations, flag drift/drawdown/correlation breaches, and generate rebalance tickets.',
    domain: StudioDomain.portfolios,
    milestone: 'IC',
    isReady: true,
    builder: (_) => const PortfolioDriftScreen(),
  ),
  StudioTool(
    id: 'personal-balance-sheet',
    title: 'Personal Balance Sheet',
    shortTitle: 'Balance Sheet',
    description:
        'Holistic household net worth: liquid accounts, real estate/mortgages, RSUs/ISOs (AMT), pensions, SS PV & human capital.',
    domain: StudioDomain.portfolios,
    milestone: 'P4',
    isReady: true,
    builder: (_) => const BalanceSheetScreen(),
  ),
  StudioTool(
    id: 'tax-loss-harvesting',
    title: 'Tax-Loss Harvesting & Wash-Sale Tracker',
    shortTitle: 'Tax-Loss Harvest',
    description:
        'Scan taxable lots for loss harvesting, ±30-day cross-account wash-sale checks, and correlated substitutes net of friction.',
    domain: StudioDomain.portfolios,
    milestone: 'P4',
    isReady: true,
    builder: (_) => const TaxLossHarvestingScreen(),
  ),
  StudioTool(
    id: 'sensitivity-heatmaps',
    title: 'Sensitivity Heatmaps',
    shortTitle: 'Heatmaps',
    description:
        'Interactive 2D Monte Carlo sensitivity grids with live assumption sliders and pass/fail danger zones.',
    domain: StudioDomain.simulation,
    milestone: 'IC',
    isReady: true,
    builder: (_) => const SensitivityHeatmapScreen(),
  ),
  StudioTool(
    id: 'what-if-sandbox',
    title: 'What-If Sandbox',
    shortTitle: 'What-If Sandbox',
    description:
        'Fork scenarios with macro shock presets, probability-weighted outcomes, and IC policy scorecards.',
    domain: StudioDomain.simulation,
    milestone: 'IC',
    isReady: true,
    builder: (_) => const WhatIfSandboxScreen(),
  ),
  StudioTool(
    id: 'pipeline-studio',
    title: 'Visual Pipeline Canvas',
    shortTitle: 'Pipelines',
    description:
        'Compose declarative schemaVersion: 1 DAG recipes chaining all calculation engines with \$ref bindings and audit gating.',
    domain: StudioDomain.simulation,
    milestone: 'P4',
    isReady: true,
    builder: (_) => const PipelineCanvasScreen(),
  ),
  if (kShowDevInspector)
    StudioTool(
      id: 'dev-inspector',
      title: 'Dev Inspector',
      shortTitle: 'Dev Inspector',
      description:
          'Debug-only inspector for compact tokens, safety audit flags, Markdown memos, and golden benchmarks.',
      domain: StudioDomain.home,
      milestone: 'DEV',
      isReady: true,
      builder: (_) => const DevInspectorScreen(),
    ),
];

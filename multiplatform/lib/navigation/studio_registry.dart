import 'package:flutter/material.dart';
import '../screens/capm_regression_screen.dart';
import '../screens/factor_regression_screen.dart';
import '../screens/template_gallery_screen.dart';

enum StudioDomain {
  home,
  factors,
  portfolios,
  simulation,
  screener,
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
];

List<StudioTool> buildStudioTools() => [
      // Home / Dev
      StudioTool(
        id: 'template-gallery',
        title: 'Template Gallery',
        shortTitle: 'Templates',
        description: 'Interactive preview of the 4 reusable M3 studio page templates.',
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
        isReady: false,
        builder: (_) => _plannedPlaceholder(
          title: 'PCA & Eigen-Portfolios',
          milestone: 'Milestone 2',
          template: 'Template 1 (Analytics & Regression)',
        ),
      ),
      StudioTool(
        id: 'manager-perf',
        title: 'Manager Performance & Factor Matching',
        shortTitle: 'Manager Perf',
        description: 'Active return, tracking error, rolling excess return & style matching.',
        domain: StudioDomain.factors,
        milestone: 'M2',
        isReady: false,
        builder: (_) => _plannedPlaceholder(
          title: 'Manager Performance & Factor Matching',
          milestone: 'Milestone 2',
          template: 'Template 1 (Analytics & Regression)',
        ),
      ),

      // Portfolios (M3)
      StudioTool(
        id: 'portfolio-backtest',
        title: 'Portfolio Backtest Studio',
        shortTitle: 'Backtest',
        description: 'Historical growth, drawdown, annual returns & Saved Portfolio integration.',
        domain: StudioDomain.portfolios,
        milestone: 'M3',
        isReady: false,
        builder: (_) => _plannedPlaceholder(
          title: 'Portfolio Backtest Studio',
          milestone: 'Milestone 3',
          template: 'Template 2 (Portfolio Builder & Backtest)',
        ),
      ),
      StudioTool(
        id: 'efficient-frontier',
        title: 'Portfolio Optimization & Efficient Frontier',
        shortTitle: 'Efficient Frontier',
        description: 'Mean-variance frontier curve, tangency & min-volatility weights.',
        domain: StudioDomain.portfolios,
        milestone: 'M3',
        isReady: false,
        builder: (_) => _plannedPlaceholder(
          title: 'Portfolio Optimization & Efficient Frontier',
          milestone: 'Milestone 3',
          template: 'Template 2 (Portfolio Builder & Backtest)',
        ),
      ),
      StudioTool(
        id: 'black-litterman',
        title: 'Black-Litterman & Rolling Optimization',
        shortTitle: 'Black-Litterman',
        description: 'Investor views, posterior weights & rolling allocation drift.',
        domain: StudioDomain.portfolios,
        milestone: 'M3',
        isReady: false,
        builder: (_) => _plannedPlaceholder(
          title: 'Black-Litterman & Rolling Optimization',
          milestone: 'Milestone 3',
          template: 'Template 2 (Portfolio Builder & Backtest)',
        ),
      ),

      // Simulation & Income (M4)
      StudioTool(
        id: 'monte-carlo',
        title: 'Monte Carlo & Financial Goals',
        shortTitle: 'Monte Carlo',
        description: 'Percentile fan charts, withdrawal rules, glide paths & ALM.',
        domain: StudioDomain.simulation,
        milestone: 'M4',
        isReady: false,
        builder: (_) => _plannedPlaceholder(
          title: 'Monte Carlo & Financial Goals',
          milestone: 'Milestone 4',
          template: 'Template 3 (Simulation & Calculator)',
        ),
      ),
      StudioTool(
        id: 'fixed-income',
        title: 'Fixed Income & Bond Analytics',
        shortTitle: 'Fixed Income',
        description: 'Duration, convexity, spot/forward curves & Key Rate Durations.',
        domain: StudioDomain.simulation,
        milestone: 'M4',
        isReady: false,
        builder: (_) => _plannedPlaceholder(
          title: 'Fixed Income & Bond Analytics',
          milestone: 'Milestone 4',
          template: 'Template 3 (Simulation & Calculator)',
        ),
      ),

      // Screener & Matrix
      StudioTool(
        id: 'fund-screener',
        title: 'Fund Screener & Rankings',
        shortTitle: 'Fund Screener',
        description: 'Filter & rank funds by Sharpe, beta, drawdown & trailing returns.',
        domain: StudioDomain.screener,
        milestone: 'M2/M4',
        isReady: false,
        builder: (_) => _plannedPlaceholder(
          title: 'Fund Screener & Rankings',
          milestone: 'Milestone 2 / 4',
          template: 'Template 4 (Screener & Matrix)',
        ),
      ),
      StudioTool(
        id: 'asset-correlation',
        title: 'Asset Correlation Matrix',
        shortTitle: 'Correlation',
        description: 'Pairwise return correlation heatmap across active & imported tickers.',
        domain: StudioDomain.screener,
        milestone: 'M2/M4',
        isReady: false,
        builder: (_) => _plannedPlaceholder(
          title: 'Asset Correlation Matrix',
          milestone: 'Milestone 2 / 4',
          template: 'Template 4 (Screener & Matrix)',
        ),
      ),
    ];

Widget _plannedPlaceholder({
  required String title,
  required String milestone,
  required String template,
}) {
  return Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: Card(
        margin: const EdgeInsets.all(24),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text('Scheduled for $milestone · Uses $template'),
            ],
          ),
        ),
      ),
    ),
  );
}

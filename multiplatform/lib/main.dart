import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'screens/factor_regression_screen.dart';
import 'screens/template_gallery_screen.dart';
import 'services/diagnostics_log.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(const FinancialCalculatorApp());
}

class FinancialCalculatorApp extends StatelessWidget {
  const FinancialCalculatorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Financial Calculator',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: const AppShell(),
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 760;

    final pages = const [
      FactorRegressionScreen(),
      TemplateGalleryScreen(),
      _StudiosOverviewScreen(),
    ];

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: const Row(
          children: [
            Icon(Icons.analytics_outlined, color: AppColors.accent),
            SizedBox(width: 10),
            Text(
              'Financial Calculator',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        actions: [
          if (kDebugMode)
            ListenableBuilder(
              listenable: DiagnosticsLog.instance,
              builder: (context, _) {
                final hasErr = DiagnosticsLog.instance.hasErrors;
                return IconButton(
                  tooltip: 'Debug Diagnostics (${DiagnosticsLog.instance.entries.length})',
                  onPressed: () => _showDiagnosticsDialog(context),
                  icon: Badge(
                    isLabelVisible: hasErr,
                    backgroundColor: AppColors.negative,
                    child: Icon(
                      Icons.bug_report_outlined,
                      color: hasErr ? AppColors.negative : AppColors.textSecondary,
                    ),
                  ),
                );
              },
            ),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: AppColors.border),
        ),
      ),
      body: isWide
          ? Row(
              children: [
                NavigationRail(
                  backgroundColor: AppColors.surface,
                  selectedIndex: _selectedIndex,
                  onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
                  labelType: NavigationRailLabelType.all,
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.scatter_plot_outlined),
                      selectedIcon: Icon(Icons.scatter_plot, color: AppColors.accent),
                      label: Text('Factor Lab'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.widgets_outlined),
                      selectedIcon: Icon(Icons.widgets, color: AppColors.accent),
                      label: Text('Templates'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.grid_view_outlined),
                      selectedIcon: Icon(Icons.grid_view, color: AppColors.accent),
                      label: Text('Studios'),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1, color: AppColors.border),
                Expanded(child: pages[_selectedIndex]),
              ],
            )
          : pages[_selectedIndex],
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              backgroundColor: AppColors.surface,
              selectedIndex: _selectedIndex,
              onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.scatter_plot_outlined),
                  selectedIcon: Icon(Icons.scatter_plot),
                  label: 'Factor Lab',
                ),
                NavigationDestination(
                  icon: Icon(Icons.widgets_outlined),
                  selectedIcon: Icon(Icons.widgets),
                  label: 'Templates',
                ),
                NavigationDestination(
                  icon: Icon(Icons.grid_view_outlined),
                  selectedIcon: Icon(Icons.grid_view),
                  label: 'Studios',
                ),
              ],
            ),
    );
  }

  void _showDiagnosticsDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => ListenableBuilder(
        listenable: DiagnosticsLog.instance,
        builder: (ctx, _) {
          final entries = DiagnosticsLog.instance.entries;
          return AlertDialog(
            backgroundColor: AppColors.surface,
            title: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Debug Log (${entries.length}) · ${kIsWeb ? 'Web' : 'Desktop'}'),
                Wrap(
                  spacing: 6,
                  children: [
                    TextButton(
                      onPressed: () {
                        final text = entries
                            .map((e) => '[${e.timestamp.toIso8601String()}] [${e.source}] ${e.message}')
                            .join('\n');
                        Clipboard.setData(ClipboardData(text: text));
                      },
                      child: const Text('Copy'),
                    ),
                    TextButton(
                      onPressed: DiagnosticsLog.instance.clear,
                      child: const Text('Clear'),
                    ),
                  ],
                ),
              ],
            ),
            content: SizedBox(
              width: 560,
              height: 320,
              child: entries.isEmpty
                  ? const Center(
                      child: Text(
                        'No diagnostic events recorded yet.',
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    )
                  : ListView.builder(
                      itemCount: entries.length,
                      itemBuilder: (_, i) {
                        final e = entries[i];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            '[${e.source}] ${e.message}',
                            style: TextStyle(
                              fontSize: 12,
                              color: e.isError ? AppColors.negative : AppColors.textSecondary,
                            ),
                          ),
                        );
                      },
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _StudiosOverviewScreen extends StatelessWidget {
  const _StudiosOverviewScreen();

  static const _studios = [
    ('Factor Regression & Style Analysis', 'Active', 'CAPM, FF3, Carhart 4, FF5, FF6 + rolling windows & attribution'),
    ('Fund Regression (CAPM / SML)', 'Planned', 'Security Market Line, alpha/beta scorecard, universe filter'),
    ('Portfolio Optimization & Frontier', 'Planned', 'Mean-variance, Black-Litterman, rolling optimization'),
    ('Portfolio Backtest & Tactical Allocation', 'Planned', 'Historical backtesting, adaptive allocation'),
    ('Monte Carlo & Retirement Goals', 'Planned', 'Wealth trajectory, glide paths, ALM'),
    ('Fixed Income & Bond Analytics', 'Planned', 'Duration, convexity, spot/forward curves, KRDs'),
  ];

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Multiplatform Studios (macOS & Web)',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
        ),
        const SizedBox(height: 6),
        const Text(
          'Incremental Flutter/Dart migration of the financial-calculator suites.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 16),
        ..._studios.map((s) {
          final isActive = s.$2 == 'Active';
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              title: Text(s.$1, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(s.$3, style: const TextStyle(color: AppColors.textSecondary)),
              trailing: Chip(
                label: Text(s.$2),
                backgroundColor: isActive
                    ? AppColors.positive.withValues(alpha: 0.18)
                    : AppColors.surfaceElevated,
                labelStyle: TextStyle(
                  color: isActive ? AppColors.positive : AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          );
        }),
      ],
    );
  }
}

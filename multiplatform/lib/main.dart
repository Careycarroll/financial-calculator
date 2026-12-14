import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'navigation/studio_registry.dart';
import 'screens/home_studios_screen.dart';
import 'services/diagnostics_log.dart';
import 'services/workspace_context.dart';
import 'theme/app_theme.dart';
import 'widgets/workspace_assumptions_bar.dart';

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
  late final List<StudioTool> _allTools;
  StudioDomain _selectedDomain = StudioDomain.factors;
  final Map<StudioDomain, String> _activeToolByDomain = {
    StudioDomain.home: 'launcher',
    StudioDomain.factors: 'factor-lab',
    StudioDomain.portfolios: 'portfolio-backtest',
    StudioDomain.simulation: 'monte-carlo',
    StudioDomain.screener: 'fund-screener',
  };

  @override
  void initState() {
    super.initState();
    _allTools = buildStudioTools();
    WorkspaceContext.instance.ensureLoaded();
    WorkspaceContext.instance.addListener(_onWorkspaceNav);
  }

  void _onWorkspaceNav() {
    final target = WorkspaceContext.instance.consumePendingToolId();
    if (target != null && mounted) {
      _openToolById(target);
    }
  }

  @override
  void dispose() {
    WorkspaceContext.instance.removeListener(_onWorkspaceNav);
    super.dispose();
  }

  void _openTool(StudioTool tool) {
    setState(() {
      _selectedDomain = tool.domain;
      _activeToolByDomain[tool.domain] = tool.id;
    });
  }

  void _openToolById(String toolId) {
    final found = _allTools.where((t) => t.id == toolId).firstOrNull;
    if (found != null) _openTool(found);
  }

  void _startWorkflow(GuidedWorkflow wf) {
    WorkspaceContext.instance.startWorkflow(wf);
    if (wf.steps.isNotEmpty) {
      _openToolById(wf.steps.first.toolId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 760;
    final domainIdx = studioDomains.indexWhere((d) => d.domain == _selectedDomain);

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
                  selectedIndex: domainIdx,
                  onDestinationSelected: (idx) {
                    setState(() => _selectedDomain = studioDomains[idx].domain);
                  },
                  labelType: NavigationRailLabelType.all,
                  destinations: studioDomains
                      .map(
                        (d) => NavigationRailDestination(
                          icon: Icon(d.icon),
                          selectedIcon: Icon(d.selectedIcon, color: AppColors.accent),
                          label: Text(d.label),
                        ),
                      )
                      .toList(),
                ),
                const VerticalDivider(width: 1, color: AppColors.border),
                Expanded(child: _buildDomainContent(context)),
              ],
            )
          : _buildDomainContent(context),
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              backgroundColor: AppColors.surface,
              selectedIndex: domainIdx,
              onDestinationSelected: (idx) {
                setState(() => _selectedDomain = studioDomains[idx].domain);
              },
              destinations: studioDomains
                  .map(
                    (d) => NavigationDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.selectedIcon),
                      label: d.label,
                    ),
                  )
                  .toList(),
            ),
    );
  }

  Widget _buildDomainContent(BuildContext context) {
    final domainTools =
        _allTools.where((t) => t.domain == _selectedDomain).toList();
    final activeId = _activeToolByDomain[_selectedDomain];

    if (_selectedDomain == StudioDomain.home) {
      final homeTabs = [
        (id: 'launcher', label: 'All Studios'),
        for (final t in domainTools) (id: t.id, label: t.shortTitle),
      ];
      final currentId = activeId ?? 'launcher';
      final body = currentId == 'launcher'
          ? HomeStudiosScreen(
              tools: _allTools,
              onOpenTool: _openTool,
              onStartWorkflow: _startWorkflow,
            )
          : domainTools
              .firstWhere((t) => t.id == currentId, orElse: () => domainTools.first)
              .builder(context);

      return Column(
        children: [
          _buildToolStrip(homeTabs, currentId, (id) {
            setState(() => _activeToolByDomain[StudioDomain.home] = id);
          }),
          Expanded(child: body),
        ],
      );
    }

    final activeTool = domainTools.firstWhere(
      (t) => t.id == activeId,
      orElse: () => domainTools.first,
    );
    final tabs = [for (final t in domainTools) (id: t.id, label: t.shortTitle)];

    return Column(
      children: [
        _buildToolStrip(tabs, activeTool.id, (id) {
          setState(() => _activeToolByDomain[_selectedDomain] = id);
        }),
        WorkspaceAssumptionsBar(onOpenToolId: _openToolById),
        Expanded(child: activeTool.builder(context)),
      ],
    );
  }

  Widget _buildToolStrip(
    List<({String id, String label})> tabs,
    String selectedId,
    ValueChanged<String> onSelect,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (int i = 0; i < tabs.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              ChoiceChip(
                label: Text(tabs[i].label),
                selected: tabs[i].id == selectedId,
                onSelected: (_) => onSelect(tabs[i].id),
              ),
            ],
          ],
        ),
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

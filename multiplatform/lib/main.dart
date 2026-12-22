import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'navigation/studio_registry.dart';
import 'screens/home_studios_screen.dart';
import 'services/diagnostics_log.dart';
import 'services/display_settings.dart';
import 'services/retirement_plan_store.dart';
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
    final ds = DisplaySettings.instance;
    return ListenableBuilder(
      listenable: ds,
      builder: (context, _) => MaterialApp(
        title: 'Financial Calculator',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(highContrast: ds.highContrast),
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(textScaler: TextScaler.linear(ds.textScale)),
            child: child ?? const SizedBox.shrink(),
          );
        },
        home: const AppShell(),
      ),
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
    DisplaySettings.instance.load();
    RetirementPlanStore.instance.ensureLoaded();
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
    final domainIdx = studioDomains.indexWhere(
      (d) => d.domain == _selectedDomain,
    );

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
          ListenableBuilder(
            listenable: DisplaySettings.instance,
            builder: (context, _) {
              final ds = DisplaySettings.instance;
              final pct = (ds.textScale * 100).round();
              final active = ds.textScale != 1.0 || ds.highContrast;
              return Padding(
                padding: const EdgeInsets.only(right: 4),
                child: TextButton.icon(
                  onPressed: () => _showDisplaySettingsDialog(context),
                  icon: Icon(
                    ds.highContrast
                        ? Icons.nightlight_round
                        : Icons.text_fields,
                    size: 18,
                    color: active ? AppColors.accent : AppColors.textSecondary,
                  ),
                  label: Text(
                    active ? '$pct%' : 'Aa',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: active
                          ? AppColors.accent
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              );
            },
          ),
          if (kDebugMode)
            ListenableBuilder(
              listenable: DiagnosticsLog.instance,
              builder: (context, _) {
                final hasErr = DiagnosticsLog.instance.hasErrors;
                return IconButton(
                  tooltip:
                      'Debug Diagnostics (${DiagnosticsLog.instance.entries.length})',
                  onPressed: () => _showDiagnosticsDialog(context),
                  icon: Badge(
                    isLabelVisible: hasErr,
                    backgroundColor: AppColors.negative,
                    child: Icon(
                      Icons.bug_report_outlined,
                      color: hasErr
                          ? AppColors.negative
                          : AppColors.textSecondary,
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
                          selectedIcon: Icon(
                            d.selectedIcon,
                            color: AppColors.accent,
                          ),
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
    final domainTools = _allTools
        .where((t) => t.domain == _selectedDomain)
        .toList();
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
                .firstWhere(
                  (t) => t.id == currentId,
                  orElse: () => domainTools.first,
                )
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
                Text(
                  'Debug Log (${entries.length}) · ${kIsWeb ? 'Web' : 'Desktop'}',
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    TextButton(
                      onPressed: () {
                        final text = entries
                            .map(
                              (e) =>
                                  '[${e.timestamp.toIso8601String()}] [${e.source}] ${e.message}',
                            )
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
                              color: e.isError
                                  ? AppColors.negative
                                  : AppColors.textSecondary,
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

  void _showDisplaySettingsDialog(BuildContext context) {
    final ds = DisplaySettings.instance;
    showDialog<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: ds,
        builder: (ctx, _) {
          final pct = (ds.textScale * 100).round();
          return AlertDialog(
            backgroundColor: AppColors.surface,
            title: const Row(
              children: [
                Icon(Icons.text_fields, color: AppColors.accent, size: 20),
                SizedBox(width: 8),
                Text('Display & Readability', style: TextStyle(fontSize: 17)),
              ],
            ),
            content: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Quick Presets',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Day Default (100%)'),
                        selected:
                            !ds.highContrast &&
                            (ds.textScale - 1.0).abs() < 0.01,
                        onSelected: (_) => ds.resetToDayDefault(),
                      ),
                      ChoiceChip(
                        avatar: const Icon(Icons.nightlight_round, size: 15),
                        label: const Text(
                          'Night Comfort (125% + High Contrast)',
                        ),
                        selected: ds.isNightComfort,
                        onSelected: (_) => ds.applyNightComfort(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Text Size',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '$pct%',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.accent,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: ds.textScale,
                    min: 0.90,
                    max: 1.50,
                    divisions: 12,
                    label: '$pct%',
                    onChanged: (v) => ds.setTextScale(v),
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final preset in [1.0, 1.15, 1.30, 1.45])
                        ChoiceChip(
                          label: Text('${(preset * 100).round()}%'),
                          selected: (ds.textScale - preset).abs() < 0.01,
                          onSelected: (_) => ds.setTextScale(preset),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'High-Contrast Text & Borders',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: const Text(
                      'Brightens secondary labels and card outlines for dark rooms.',
                      style: TextStyle(fontSize: 11),
                    ),
                    value: ds.highContrast,
                    onChanged: (v) => ds.setHighContrast(v),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Done'),
              ),
            ],
          );
        },
      ),
    );
  }
}

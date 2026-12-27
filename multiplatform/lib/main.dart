import 'package:flutter/foundation.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'navigation/deep_link.dart';
import 'navigation/studio_registry.dart';
import 'features/investment_db/data/auto_import_service.dart';
import 'models/tool_io_envelope.dart';
import 'screens/home_studios_screen.dart';
import 'services/ai_provider_config.dart';
import 'services/balance_sheet_store.dart';
import 'services/deep_link_bridge.dart';
import 'services/diagnostics_log.dart';
import 'services/display_settings.dart';
import 'services/hypothesis_store.dart';
import 'services/mcp_inbox_service.dart';
import 'services/numeric_watchdog.dart';
import 'services/pipeline_recipe_store.dart';
import 'services/portfolio_store.dart';
import 'services/retirement_plan_store.dart';
import 'services/run_journal_service.dart';
import 'services/tax_lots_store.dart';
import 'services/workspace_context.dart';
import 'theme/app_theme.dart';
import 'widgets/ai_chat_dialog.dart';
import 'widgets/ai_settings_dialog.dart';
import 'widgets/command_palette_dialog.dart';
import 'widgets/scenario_compiler_dialog.dart';
import 'widgets/studio_guide_dialog.dart';
import 'widgets/studio_templates.dart';
import 'widgets/workspace_assumptions_bar.dart';
import 'widgets/workspace_backup_dialog.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Route unhandled Flutter framework errors into in-app DiagnosticsLog.
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    DiagnosticsLog.instance.log(
      'FLUTTER',
      details.exceptionAsString(),
      tag: DiagnosticTag.error,
      isError: true,
    );
  };

  // Route uncaught async/platform errors into in-app DiagnosticsLog.
  PlatformDispatcher.instance.onError = (error, stack) {
    DiagnosticsLog.instance.log(
      'ASYNC',
      '$error',
      tag: DiagnosticTag.error,
      isError: true,
    );
    return true;
  };

  // Route non-finite output watchdog reports into in-app DiagnosticsLog.
  NumericWatchdog.onViolation = (tool, runId, badPaths) {
    DiagnosticsLog.instance.log(
      'WATCHDOG',
      '$tool (runId=${runId ?? 'none'}) emitted non-finite output(s): '
      '${badPaths.join(', ')}',
      tag: DiagnosticTag.error,
      isError: true,
    );
  };

  runApp(const FinancialCalculatorApp());
}

class FinancialCalculatorApp extends StatelessWidget {
  const FinancialCalculatorApp({super.key});

  @override
  Widget build(BuildContext context) {
    final ds = DisplaySettings.instance;
    return ListenableBuilder(
      listenable: ds,
      builder: (context, _) {
        final platformBrightness = MediaQuery.platformBrightnessOf(context);
        final activePreset = ds.effectivePreset(platformBrightness);
        final darkPreset = ds.preset.isLight
            ? AppThemePreset.midnightNavy
            : ds.preset;
        final lightPreset = ds.preset.isLight
            ? ds.preset
            : AppThemePreset.crispDaylight;
        AppColors.applyPreset(
          activePreset,
          highContrast: ds.highContrast,
          customAccent: ds.customAccent,
        );
        return MaterialApp(
          title: 'Financial Intelligence',
          debugShowCheckedModeBanner: false,
          themeMode: parseThemeMode(ds.themeModeName),
          theme: buildAppTheme(
            highContrast: ds.highContrast,
            preset: lightPreset,
            customAccent: ds.customAccent,
            applyGlobalPalette: false,
          ),
          darkTheme: buildAppTheme(
            highContrast: ds.highContrast,
            preset: darkPreset,
            customAccent: ds.customAccent,
            applyGlobalPalette: false,
          ),
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(textScaler: TextScaler.linear(ds.textScale)),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: const AppShell(),
        );
      },
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  late final List<StudioTool> _allTools;
  StudioDomain _selectedDomain = StudioDomain.home;
  /// 0 = hidden, 1 = icons only, 2 = icons + text
  int _railMode = 2;
  final Map<StudioDomain, String> _activeToolByDomain = {
    StudioDomain.home: 'launcher',
    StudioDomain.factors: 'factor-lab',
    StudioDomain.portfolios: 'portfolio-backtest',
    StudioDomain.simulation: 'monte-carlo',
    StudioDomain.screener: 'fund-screener',
    StudioDomain.journal: 'hypothesis-journal',
  };
  final GlobalKey _studioActionsKey = GlobalKey();
  bool _paletteOpen = false;
  bool _settingsOpen = false;
  ToolIoEnvelope? _pendingDeepLinkEnvelope;
  String? _deepLinkError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _allTools = buildStudioTools();
    HypothesisStore.instance.ensureLoaded();
    HypothesisStore.instance.addListener(_onHypothesisStoreChanged);
    PortfolioStore.instance.ensureLoaded();
    WorkspaceContext.instance.ensureLoaded();
    DisplaySettings.instance.load();
    RetirementPlanStore.instance.ensureLoaded();
    BalanceSheetStore.instance.ensureLoaded();
    TaxLotsStore.instance.ensureLoaded();
    PipelineRecipeStore.instance.ensureLoaded();
    AiProviderConfig.instance.ensureLoaded();
    AutoImportService.instance.loadAndMaybeRun();
    McpInboxService.instance.drainIfPresent();
    WorkspaceContext.instance.addListener(_onWorkspaceNav);
    listenDeepLinks(_handleDeepLink);
    unawaited(_checkInitialDeepLink());
  }

  Future<void> _checkInitialDeepLink() async {
    final initial = await getInitialDeepLink();
    if (initial != null && mounted) {
      _handleDeepLink(initial);
    }
  }

  void _handleDeepLink(DeepLinkTarget target) {
    if (!mounted) return;
    if (target.toolId != null) {
      _openToolById(target.toolId!, syncUrl: false);
    }
    if (target.envelope != null || target.error != null) {
      setState(() {
        _pendingDeepLinkEnvelope = target.envelope;
        _deepLinkError = target.error;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      McpInboxService.instance.drainIfPresent();
    }
  }

  void _onWorkspaceNav() {
    final target = WorkspaceContext.instance.consumePendingToolId();
    if (target != null && mounted) {
      _openToolById(target);
    }
  }

  static const int _maxCachedStudios = 4;
  final List<String> _cachedStudioIds = [];
  final Map<String, Widget> _cachedStudioWidgets = {};
  Timer? _hoverWarmTimer;

  void _touchCachedStudio(StudioTool tool) {
    _cachedStudioWidgets.putIfAbsent(
      tool.id,
      () => KeyedSubtree(
        key: ValueKey('cached_studio_${tool.id}'),
        child: Builder(builder: tool.builder),
      ),
    );
    _cachedStudioIds.remove(tool.id);
    _cachedStudioIds.add(tool.id);
    while (_cachedStudioIds.length > _maxCachedStudios) {
      final evicted = _cachedStudioIds.removeAt(0);
      _cachedStudioWidgets.remove(evicted);
    }
  }

  void _scheduleHoverWarm(String toolId) {
    _hoverWarmTimer?.cancel();
    if (_cachedStudioWidgets.containsKey(toolId)) return;
    final tool = _allTools.where((t) => t.id == toolId).firstOrNull;
    if (tool == null) return;
    _hoverWarmTimer = Timer(const Duration(milliseconds: 150), () {
      if (!mounted || _cachedStudioWidgets.containsKey(toolId)) return;
      setState(() => _touchCachedStudio(tool));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hoverWarmTimer?.cancel();
    WorkspaceContext.instance.removeListener(_onWorkspaceNav);
    HypothesisStore.instance.removeListener(_onHypothesisStoreChanged);
    super.dispose();
  }

  void _openTool(StudioTool tool, {bool syncUrl = true}) {
    if (_selectedDomain != tool.domain ||
        _activeToolByDomain[tool.domain] != tool.id) {
      StudioScaffold.clearActiveChrome();
    }
    setState(() {
      _selectedDomain = tool.domain;
      _activeToolByDomain[tool.domain] = tool.id;
    });
    if (syncUrl) syncActiveToolUrl(tool.id);
  }

  void _openToolById(String toolId, {bool syncUrl = true}) {
    if (toolId == 'launcher') {
      if (_selectedDomain != StudioDomain.home ||
          _activeToolByDomain[StudioDomain.home] != 'launcher') {
        StudioScaffold.clearActiveChrome();
      }
      setState(() {
        _selectedDomain = StudioDomain.home;
        _activeToolByDomain[StudioDomain.home] = 'launcher';
      });
      if (syncUrl) syncActiveToolUrl('launcher');
      return;
    }
    final found = _allTools.where((t) => t.id == toolId).firstOrNull;
    if (found != null) _openTool(found, syncUrl: syncUrl);
  }

  void _syncUrlForDomain(StudioDomain domain) {
    final id = _activeToolByDomain[domain] ??
        _allTools.where((t) => t.domain == domain).firstOrNull?.id;
    if (id != null) syncActiveToolUrl(id);
  }

  void _openActiveStudioActions() {
    final trigger = StudioScaffold.activeActionsTrigger.value;
    final anchorCtx = _studioActionsKey.currentContext;
    if (trigger != null && anchorCtx != null) {
      trigger(anchorCtx);
    }
  }

  void _toggleActiveSidebar() {
    StudioScaffold.activeToggleSidebar.value?.call();
  }

  List<CommandPaletteAction> _paletteActions(BuildContext context) => [
        CommandPaletteAction(
          id: 'open-settings',
          label: 'Settings & Color Pattern Builder',
          subtitle: 'Theme presets, text scale, backup, and alerts digest',
          icon: Icons.settings_outlined,
          shortcut: 'Cmd/Ctrl+,',
          onExecute: () => _showDisplaySettingsDialog(context),
        ),
        CommandPaletteAction(
          id: 'open-backup',
          label: 'Export / Restore Workspace Backup',
          subtitle: 'Save or restore non-secret workspace JSON',
          icon: Icons.backup_outlined,
          onExecute: () => showWorkspaceBackupDialog(context),
        ),
        CommandPaletteAction(
          id: 'nl-scenario-compiler',
          label: 'Natural-Language Scenario Compiler',
          subtitle: 'Compile shock prompts into validated tool or pipeline JSON',
          icon: Icons.auto_fix_high,
          onExecute: () => showScenarioCompilerDialog(
            context,
            onOpenStudio: _openToolById,
          ),
        ),
        CommandPaletteAction(
          id: 'ask-ai-assistant',
          label: 'Ask AI Assistant (BYOK)',
          subtitle: 'Chat with Gemini, OpenAI, Claude, or local Ollama',
          icon: Icons.chat_bubble_outline,
          onExecute: () => showAiChatDialog(
            context,
            onOpenStudio: _openToolById,
          ),
        ),
        CommandPaletteAction(
          id: 'import-tickers',
          label: 'Import Tickers / Market DB Setup',
          subtitle: 'Open Market DB sync, FRED key & local CSV setup',
          icon: Icons.storage_outlined,
          onExecute: () => _openToolById('market-db-setup'),
        ),
        if (StudioScaffold.activeActionsTrigger.value != null)
          CommandPaletteAction(
            id: 'studio-export',
            label: 'Studio Actions & Export',
            subtitle: 'Open active studio JSON I/O, export, and controls menu',
            icon: Icons.download_outlined,
            shortcut: 'Cmd/Ctrl+E',
            onExecute: _openActiveStudioActions,
          ),
        if (StudioScaffold.activeToggleSidebar.value != null)
          CommandPaletteAction(
            id: 'toggle-controls',
            label: 'Toggle Studio Controls Sidebar',
            subtitle: 'Collapse or expand the left parameter panel',
            icon: Icons.view_sidebar_outlined,
            shortcut: 'Cmd/Ctrl+\\',
            onExecute: _toggleActiveSidebar,
          ),
        CommandPaletteAction(
          id: 'open-home',
          label: 'Home — All Studios',
          subtitle: 'Return to studio launcher and alerts digest',
          icon: Icons.home_outlined,
          onExecute: () => _openToolById('launcher'),
        ),
      ];

  Future<void> _openCommandPalette(BuildContext context) async {
    if (_paletteOpen) return;
    _paletteOpen = true;
    try {
      await showCommandPaletteDialog(
        context,
        tools: _allTools,
        onOpenTool: _openTool,
        actions: _paletteActions(context),
      );
    } finally {
      _paletteOpen = false;
    }
  }

  List<PlatformMenuItem> _buildMacMenus(BuildContext context) {
    return [
      PlatformMenu(
        label: 'Financial Intelligence',
        menus: [
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(
                label: 'Command Palette…',
                shortcut:
                    const SingleActivator(LogicalKeyboardKey.keyK, meta: true),
                onSelected: () => _openCommandPalette(context),
              ),
              PlatformMenuItem(
                label: 'Settings…',
                shortcut:
                    const SingleActivator(LogicalKeyboardKey.comma, meta: true),
                onSelected: () => _showDisplaySettingsDialog(context),
              ),
              PlatformMenuItem(
                label: 'Export / Restore Backup…',
                onSelected: () => showWorkspaceBackupDialog(context),
              ),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(
                label: 'Studio Actions & Export',
                shortcut:
                    const SingleActivator(LogicalKeyboardKey.keyE, meta: true),
                onSelected: _openActiveStudioActions,
              ),
              PlatformMenuItem(
                label: 'Toggle Controls Sidebar',
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.backslash,
                  meta: true,
                ),
                onSelected: _toggleActiveSidebar,
              ),
            ],
          ),
        ],
      ),
      PlatformMenu(
        label: 'Navigate',
        menus: [
          PlatformMenuItem(
            label: 'Home — All Studios',
            onSelected: () => _openToolById('launcher'),
          ),
          for (final d in studioDomains)
            if (d.domain != StudioDomain.home)
              PlatformMenu(
                label: d.label,
                menus: [
                  for (final t in _allTools.where((t) => t.domain == d.domain))
                    PlatformMenuItem(
                      label: t.shortTitle,
                      onSelected: () => _openTool(t),
                    ),
                ],
              ),
        ],
      ),
      PlatformMenu(
        label: 'Workspace',
        menus: [
          PlatformMenuItem(
            label: 'Import Tickers / Market DB Setup',
            onSelected: () => _openToolById('market-db-setup'),
          ),
          PlatformMenuItem(
            label: 'Reset Workspace Defaults',
            onSelected: WorkspaceContext.instance.resetDefaults,
          ),
        ],
      ),
    ];
  }

  void _startWorkflow(GuidedWorkflow wf) {
    WorkspaceContext.instance.startWorkflow(wf);
    if (wf.steps.isNotEmpty) {
      _openToolById(wf.steps.first.toolId);
    }
  }

  void _onHypothesisStoreChanged() {
    if (mounted) setState(() {});
  }

  Widget _railIcon(StudioDomainMeta d, {bool selected = false, double size = 19}) {
    final icon = Icon(
      selected ? d.selectedIcon : d.icon,
      size: size,
      color: selected ? AppColors.accent : null,
    );
    if (d.domain != StudioDomain.journal) return icon;
    final dueCount = HypothesisStore.instance.dueForReview().length;
    if (dueCount <= 0) return icon;
    return Badge.count(count: dueCount, child: icon);
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 760;
    final domainIdx = studioDomains.indexWhere(
      (d) => d.domain == _selectedDomain,
    );

    final scaffold = Scaffold(
      body: isWide
          ? Row(
              children: [
                if (_railMode > 0) ...[
                  NavigationRail(
                    backgroundColor: AppColors.surface,
                    selectedIndex: domainIdx,
                    minWidth: _railMode == 1 ? 48 : 64,
                    onDestinationSelected: (idx) {
                      final next = studioDomains[idx].domain;
                      if (next != _selectedDomain) {
                        StudioScaffold.clearActiveChrome();
                      }
                      setState(() => _selectedDomain = next);
                      _syncUrlForDomain(next);
                    },
                    labelType: _railMode == 1
                        ? NavigationRailLabelType.none
                        : NavigationRailLabelType.all,
                    trailing: Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Command Palette (Cmd/Ctrl+K)',
                                onPressed: () => _openCommandPalette(context),
                                icon: Icon(
                                  Icons.search,
                                  size: 19,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              IconButton(
                                tooltip: _railMode == 2
                                    ? 'Switch to icons only'
                                    : 'Hide navigation rail',
                                onPressed: () => setState(
                                  () => _railMode = _railMode == 2 ? 1 : 0,
                                ),
                                icon: Icon(
                                  _railMode == 2
                                      ? Icons.keyboard_double_arrow_left
                                      : Icons.visibility_off_outlined,
                                  size: 18,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              ListenableBuilder(
                                listenable: Listenable.merge([
                                  DisplaySettings.instance,
                                  DiagnosticsLog.instance,
                                ]),
                                builder: (context, _) {
                                  final hasErr = kDebugMode &&
                                      DiagnosticsLog.instance.hasErrors;
                                  return IconButton(
                                    tooltip: 'Settings & Color Pattern Builder',
                                    onPressed: () =>
                                        _showDisplaySettingsDialog(context),
                                    icon: Badge(
                                      isLabelVisible: hasErr,
                                      backgroundColor: AppColors.negative,
                                      child: Icon(
                                        Icons.settings_outlined,
                                        size: 20,
                                        color: hasErr
                                            ? AppColors.negative
                                            : AppColors.textSecondary,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    destinations: studioDomains
                        .map(
                          (d) => NavigationRailDestination(
                            icon: _railIcon(d),
                            selectedIcon: _railIcon(d, selected: true),
                            label: Text(
                              d.label,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                  VerticalDivider(width: 1, color: AppColors.border),
                ],
                Expanded(child: _buildDomainContent(context)),
              ],
            )
          : SafeArea(child: _buildDomainContent(context)),
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              backgroundColor: AppColors.surface,
              selectedIndex: domainIdx,
              onDestinationSelected: (idx) {
                final next = studioDomains[idx].domain;
                if (next != _selectedDomain) {
                  StudioScaffold.clearActiveChrome();
                }
                setState(() => _selectedDomain = next);
                _syncUrlForDomain(next);
              },
              destinations: studioDomains
                  .map(
                    (d) => NavigationDestination(
                      icon: _railIcon(d, size: 22),
                      selectedIcon: _railIcon(d, selected: true, size: 22),
                      label: d.label,
                    ),
                  )
                  .toList(),
            ),
    );

    final withShortcuts = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
            _openCommandPalette(context),
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            _openCommandPalette(context),
        const SingleActivator(LogicalKeyboardKey.comma, meta: true): () =>
            _showDisplaySettingsDialog(context),
        const SingleActivator(LogicalKeyboardKey.comma, control: true): () =>
            _showDisplaySettingsDialog(context),
        const SingleActivator(LogicalKeyboardKey.keyE, meta: true):
            _openActiveStudioActions,
        const SingleActivator(LogicalKeyboardKey.keyE, control: true):
            _openActiveStudioActions,
        const SingleActivator(LogicalKeyboardKey.backslash, meta: true):
            _toggleActiveSidebar,
        const SingleActivator(LogicalKeyboardKey.backslash, control: true):
            _toggleActiveSidebar,
      },
      child: Focus(autofocus: true, child: scaffold),
    );

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS) {
      return PlatformMenuBar(
        menus: _buildMacMenus(context),
        child: withShortcuts,
      );
    }
    return withShortcuts;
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
            if (id != currentId) StudioScaffold.clearActiveChrome();
            setState(() => _activeToolByDomain[StudioDomain.home] = id);
            syncActiveToolUrl(id);
          }),
          _buildDeepLinkBanner(),
          Expanded(child: body),
        ],
      );
    }

    final activeTool = domainTools.firstWhere(
      (t) => t.id == activeId,
      orElse: () => domainTools.first,
    );
    _touchCachedStudio(activeTool);
    final activeIdx = _cachedStudioIds.indexOf(activeTool.id);
    final tabs = [for (final t in domainTools) (id: t.id, label: t.shortTitle)];

    return Column(
      children: [
        _buildToolStrip(
          tabs,
          activeTool.id,
          (id) {
            _hoverWarmTimer?.cancel();
            if (id != activeTool.id) StudioScaffold.clearActiveChrome();
            setState(() => _activeToolByDomain[_selectedDomain] = id);
            syncActiveToolUrl(id);
          },
          onHoverWarm: _scheduleHoverWarm,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ValueListenableBuilder(
                valueListenable: StudioScaffold.activeGuide,
                builder: (_, guide, _) => guide == null
                    ? const SizedBox.shrink()
                    : StudioGuideButton(guide: guide),
              ),
              ValueListenableBuilder<void Function(BuildContext)?>(
                valueListenable: StudioScaffold.activeActionsTrigger,
                builder: (btnCtx, trigger, _) => trigger == null
                    ? const SizedBox.shrink()
                    : IconButton(
                        key: _studioActionsKey,
                        tooltip: 'Studio actions',
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        icon: Icon(
                          Icons.more_vert,
                          size: 18,
                          color: AppColors.textSecondary,
                        ),
                        onPressed: () => trigger(btnCtx),
                      ),
              ),
            ],
          ),
        ),
        _buildDeepLinkBanner(),
        Expanded(
          child: IndexedStack(
            index: activeIdx < 0 ? 0 : activeIdx,
            children: [
              for (final id in _cachedStudioIds)
                TickerMode(
                  enabled: id == activeTool.id,
                  child: _cachedStudioWidgets[id]!,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDeepLinkBanner() {
    final env = _pendingDeepLinkEnvelope;
    final err = _deepLinkError;
    if (env == null && err == null) return const SizedBox.shrink();

    if (err != null && env == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          border: Border(bottom: BorderSide(color: AppColors.warning)),
        ),
        child: Row(
          children: [
            Icon(Icons.link_off, size: 15, color: AppColors.warning),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                err,
                style: TextStyle(fontSize: 11.5, color: AppColors.warning),
              ),
            ),
            IconButton(
              tooltip: 'Dismiss',
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(() => _deepLinkError = null),
              icon: const Icon(Icons.close, size: 15),
            ),
          ],
        ),
      );
    }

    final e = env!;
    return ValueListenableBuilder<
        ({String toolId, void Function(ToolIoEnvelope) onImport})?>(
      valueListenable: StudioScaffold.activeJsonIo,
      builder: (context, handle, _) {
        final canApply = handle != null &&
            (handle.toolId == e.tool ||
                studioToolIdForEnvelopeTool(handle.toolId) ==
                    studioToolIdForEnvelopeTool(e.tool));
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated,
            border: Border(bottom: BorderSide(color: AppColors.accent)),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.link, size: 15, color: AppColors.accent),
                  const SizedBox(width: 6),
                  Text(
                    'Loaded shared run for ${e.tool}'
                    '${e.asOfDate != null ? ' (as of ${e.asOfDate})' : ''}'
                    '${e.seed != null ? ' · seed ${e.seed}' : ''}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (canApply)
                    FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: () {
                        handle.onImport(e);
                        setState(() {
                          _pendingDeepLinkEnvelope = null;
                          _deepLinkError = null;
                        });
                      },
                      child: const Text(
                        'Apply to Studio',
                        style: TextStyle(fontSize: 11),
                      ),
                    ),
                  TextButton(
                    onPressed: () => Clipboard.setData(
                      ClipboardData(text: e.toPrettyJson()),
                    ),
                    child: const Text('Copy JSON', style: TextStyle(fontSize: 11)),
                  ),
                  TextButton(
                    onPressed: () async {
                      await RunJournalService.instance.pinRun(
                        e,
                        note: 'Opened via deep link',
                      );
                      if (!mounted) return;
                      setState(() {
                        _pendingDeepLinkEnvelope = null;
                        _deepLinkError = null;
                      });
                    },
                    child: const Text('Pin Run', style: TextStyle(fontSize: 11)),
                  ),
                  IconButton(
                    tooltip: 'Dismiss',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() {
                      _pendingDeepLinkEnvelope = null;
                      _deepLinkError = null;
                    }),
                    icon: const Icon(Icons.close, size: 15),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildToolStrip(
    List<({String id, String label})> tabs,
    String selectedId,
    ValueChanged<String> onSelect, {
    ValueChanged<String>? onHoverWarm,
    Widget? trailing,
  }) {
    final tabChips = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          if (_railMode == 0) ...[
            IconButton(
              tooltip: 'Show navigation rail',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: () => setState(() => _railMode = 2),
              icon: Icon(
                Icons.menu,
                size: 18,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: 6),
          ],
          for (int i = 0; i < tabs.length; i++) ...[
            if (i > 0) const SizedBox(width: 5),
            MouseRegion(
              onEnter: onHoverWarm == null
                  ? null
                  : (_) => onHoverWarm(tabs[i].id),
              onExit: onHoverWarm == null
                  ? null
                  : (_) => _hoverWarmTimer?.cancel(),
              child: ChoiceChip(
                visualDensity: VisualDensity.compact,
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                label: Text(
                  tabs[i].label,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                selected: tabs[i].id == selectedId,
                onSelected: (_) => onSelect(tabs[i].id),
              ),
            ),
          ],
        ],
      ),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: trailing == null
          ? tabChips
          : Row(
              children: [
                Expanded(child: tabChips),
                const SizedBox(width: 8),
                trailing,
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
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: AppColors.border, width: 1.5),
            ),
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
                  ? Center(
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
    ).whenComplete(() => _settingsOpen = false);
  }

  void _showDisplaySettingsDialog(BuildContext context) {
    if (_settingsOpen) return;
    _settingsOpen = true;
    final ds = DisplaySettings.instance;
    const accentSwatches = [
      // Subtle Reds / Warm
      Color(0xFFC0505A), // Muted Crimson
      Color(0xFFA85560), // Slate Red
      Color(0xFF9F4A5B), // Burgundy
      Color(0xFFB86B77), // Dusty Rose
      Color(0xFFC86D51), // Terracotta
      Color(0xFFD97757), // Warm Coral
      // Neutrals / Gold / Amber
      Color(0xFFF59E0B), // Amber
      Color(0xFFD4A373), // Muted Gold
      // Blues / Greens / Purples
      Color(0xFF38BDF8), // Sky
      Color(0xFF4F9CF9), // Koyfin Blue
      Color(0xFF7C8CFF), // Linear Indigo
      Color(0xFF2DD4BF), // Teal
      Color(0xFF34D399), // Emerald
      Color(0xFF84A98C), // Sage Green
      Color(0xFFA855F7), // Violet
      Color(0xFF94A3B8), // Steel
    ];
    showDialog<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: Listenable.merge([
          ds,
          DiagnosticsLog.instance,
          AutoImportService.instance,
          WorkspaceContext.instance,
        ]),
        builder: (ctx, _) {
          final pct = (ds.textScale * 100).round();
          final currentPreset = ds.preset;
          final currentAccent = ds.effectiveAccent;
          final hasErr = kDebugMode && DiagnosticsLog.instance.hasErrors;
          return AlertDialog(
            backgroundColor: currentPreset.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: currentPreset.border, width: 1.5),
            ),
            title: Row(
              children: [
                Icon(Icons.settings_outlined, color: currentAccent, size: 20),
                const SizedBox(width: 8),
                const Text('Settings & Color Pattern Builder',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ],
            ),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Appearance Mode',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                          value: 'system',
                          label: Text('System'),
                          icon: Icon(Icons.brightness_auto, size: 15),
                        ),
                        ButtonSegment(
                          value: 'dark',
                          label: Text('Dark'),
                          icon: Icon(Icons.dark_mode_outlined, size: 15),
                        ),
                        ButtonSegment(
                          value: 'light',
                          label: Text('Light'),
                          icon: Icon(Icons.light_mode_outlined, size: 15),
                        ),
                      ],
                      selected: {ds.themeModeName},
                      onSelectionChanged: (s) => ds.setThemeModeName(s.first),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Color Pattern',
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
                        for (final p in AppThemePreset.all)
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => ds.setPreset(p.id),
                            child: Container(
                              width: 142,
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: p.bg,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: currentPreset.id == p.id
                                      ? p.accent
                                      : p.border,
                                  width: currentPreset.id == p.id ? 1.5 : 1,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      _colorDot(p.surface, 10),
                                      const SizedBox(width: 4),
                                      _colorDot(p.accent, 10),
                                      const SizedBox(width: 4),
                                      _colorDot(p.positive, 10),
                                      const Spacer(),
                                      if (currentPreset.id == p.id)
                                        Icon(Icons.check_circle,
                                            size: 13, color: p.accent),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    p.name,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.isLight
                                          ? const Color(0xFF0F172A)
                                          : const Color(0xFFF8FAFC),
                                    ),
                                  ),
                                  Text(
                                    p.description,
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      color: p.isLight
                                          ? const Color(0xFF475569)
                                          : const Color(0xFF94A3B8),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Custom Accent',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        if (ds.customAccent != null)
                          TextButton(
                            onPressed: () => ds.setCustomAccent(null),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                            ),
                            child: const Text('Reset to preset',
                                style: TextStyle(fontSize: 11)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final c in accentSwatches)
                          InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => ds.setCustomAccent(c),
                            child: Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: c,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: currentAccent.toARGB32() == c.toARGB32()
                                      ? AppColors.textPrimary
                                      : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    Divider(height: 24, color: AppColors.border),
                    Text(
                      'Display & Readability',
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
                          selected: !ds.highContrast &&
                              (ds.textScale - 1.0).abs() < 0.01,
                          onSelected: (_) => ds.resetToDayDefault(),
                        ),
                        ChoiceChip(
                          avatar: const Icon(Icons.nightlight_round, size: 15),
                          label: const Text('Night Comfort (125%)'),
                          selected: ds.isNightComfort,
                          onSelected: (_) => ds.applyNightComfort(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Text Size',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '$pct%',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: currentAccent,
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
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'High-Contrast Text & Borders',
                        style: TextStyle(
                          fontSize: 12.5,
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
                    Divider(height: 20, color: AppColors.border),
                    Text(
                      'Workspace Assumptions',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: WorkspaceAssumptionsBar(
                        onOpenToolId: (id) {
                          Navigator.of(ctx).pop();
                          _openToolById(id);
                        },
                      ),
                    ),
                    Divider(height: 20, color: AppColors.border),
                    Text(
                      'Dashboard Grid Resolution',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Columns',
                            style: TextStyle(
                                fontSize: 12.5, fontWeight: FontWeight.w600)),
                        Text('${ds.gridColumns}',
                            style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: currentAccent)),
                      ],
                    ),
                    Slider(
                      value: ds.gridColumns.toDouble(),
                      min: 6,
                      max: 48,
                      divisions: 14,
                      label: '${ds.gridColumns}',
                      onChanged: (v) => ds.setGridColumns(v.round()),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Row Height',
                            style: TextStyle(
                                fontSize: 12.5, fontWeight: FontWeight.w600)),
                        Text('${ds.gridRowHeight.round()} px',
                            style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: currentAccent)),
                      ],
                    ),
                    Slider(
                      value: ds.gridRowHeight,
                      min: 16,
                      max: 64,
                      divisions: 12,
                      label: '${ds.gridRowHeight.round()} px',
                      onChanged: (v) => ds.setGridRowHeight(v),
                    ),
                    Divider(height: 20, color: AppColors.border),
                    Text(
                      'Proactive Alerts & Backup',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text(
                        'Show Alerts Digest on Home',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Surfaces linked portfolio drift breaches and due/overdue thesis reviews.',
                        style: TextStyle(fontSize: 11),
                      ),
                      value: WorkspaceContext.instance.alertsDigestEnabled,
                      onChanged: (v) =>
                          WorkspaceContext.instance.setAlertsDigestEnabled(v),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          icon: const Icon(Icons.backup_outlined, size: 16),
                          label: const Text(
                            'Export / Restore Backup',
                            style: TextStyle(fontSize: 12),
                          ),
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            showWorkspaceBackupDialog(context);
                          },
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.smart_toy_outlined, size: 16),
                          label: const Text(
                            'AI Assistant (BYOK)',
                            style: TextStyle(fontSize: 12),
                          ),
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            showAiSettingsDialog(context);
                          },
                        ),
                      ],
                    ),
                    Divider(height: 20, color: AppColors.border),
                    Text(
                      'Data & Auto-Import',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text(
                        'Auto-import ticker & Fed data on startup',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Fast-skips recently synced data and runs in the background.',
                        style: TextStyle(fontSize: 11),
                      ),
                      value: AutoImportService.instance.enabled,
                      onChanged: (v) =>
                          AutoImportService.instance.setEnabled(v),
                    ),
                    Builder(
                      builder: (_) {
                        final svc = AutoImportService.instance;
                        final lastAt = svc.lastUpdatedAt;
                        final tsLabel = lastAt == null
                            ? 'Never synced'
                            : 'Last updated: ${lastAt.replaceFirst('T', ' ').split('.').first} UTC';
                        final statusLine = svc.progress != null && svc.isSyncing
                            ? 'Syncing ${svc.progress!.yahooDone}/${svc.progress!.yahooTotal} (${svc.progress!.skipped} skipped)'
                            : (svc.lastStatus.isNotEmpty
                                ? svc.lastStatus
                                : tsLabel);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              statusLine,
                              style: TextStyle(
                                fontSize: 11,
                                color: svc.lastError != null
                                    ? AppColors.negative
                                    : AppColors.textSecondary,
                              ),
                            ),
                            if (svc.lastStatus.isNotEmpty)
                              Text(
                                tsLabel,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                OutlinedButton.icon(
                                  icon: Icon(
                                    svc.isSyncing
                                        ? Icons.stop_circle_outlined
                                        : Icons.sync,
                                    size: 16,
                                  ),
                                  label: Text(
                                    svc.isSyncing ? 'Stop Sync' : 'Refresh Now',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  onPressed: svc.isSyncing
                                      ? svc.cancel
                                      : () => svc.runNow(skipRecent: false),
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                    if (kDebugMode) ...[
                      Divider(height: 20, color: AppColors.border),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Badge(
                          isLabelVisible: hasErr,
                          backgroundColor: AppColors.negative,
                          child: Icon(
                            Icons.bug_report_outlined,
                            color: hasErr
                                ? AppColors.negative
                                : AppColors.textSecondary,
                          ),
                        ),
                        title: Text(
                          'Debug Diagnostics (${DiagnosticsLog.instance.entries.length})',
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                        subtitle: const Text(
                          'Inspect runtime logs and errors.',
                          style: TextStyle(fontSize: 11),
                        ),
                        trailing: const Icon(Icons.chevron_right, size: 18),
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _showDiagnosticsDialog(context);
                        },
                      ),
                    ],
                  ],
                ),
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
    ).whenComplete(() => _settingsOpen = false);
  }

  Widget _colorDot(Color color, double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.hairline, width: 0.75),
      ),
    );
  }
}

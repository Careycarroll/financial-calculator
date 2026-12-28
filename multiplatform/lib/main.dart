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
import 'services/ai_usage_tracker.dart';
import 'services/balance_sheet_store.dart';
import 'services/deep_link_bridge.dart';
import 'services/diagnostics_log.dart';
import 'services/display_settings.dart';
import 'services/guided_help_service.dart';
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
import 'widgets/command_palette_dialog.dart';
import 'widgets/objective_brief_dialog.dart';
import 'widgets/scenario_compiler_dialog.dart';
import 'widgets/settings_dialog.dart';
import 'widgets/studio_guide_dialog.dart';
import 'widgets/studio_templates.dart';
import 'widgets/workspace_backup_dialog.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Route unhandled Flutter framework errors into in-app DiagnosticsLog.
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    String message = details.exceptionAsString();
    try {
      final info = details.informationCollector?.call();
      if (info != null) {
        for (final node in info) {
          final desc = node.toString();
          if (desc.contains('relevant error-causing widget')) {
            message = '$message\n  $desc';
            break;
          }
        }
      }
    } catch (_) {
      // Keep base exception string if diagnostics collection fails.
    }
    DiagnosticsLog.instance.log(
      'FLUTTER',
      message,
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
  bool _aiDrawerOpen = false;
  bool _aiDrawerMounted = false;
  String? _aiInitialPrompt;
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
    AiUsageTracker.instance.ensureLoaded();
    GuidedHelpService.instance.ensureLoaded();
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

  void _toggleAiDrawer({String? initialPrompt}) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < 960) {
      showAiChatDialog(
        context,
        initialPrompt: initialPrompt,
        onOpenStudio: _openToolById,
      );
      return;
    }
    final trimmed = initialPrompt?.trim();
    setState(() {
      if (trimmed != null && trimmed.isNotEmpty) {
        _aiInitialPrompt = trimmed;
        _aiDrawerMounted = true;
        _aiDrawerOpen = true;
      } else {
        _aiDrawerOpen = !_aiDrawerOpen;
        if (_aiDrawerOpen) _aiDrawerMounted = true;
      }
    });
  }

  void _routeFromObjectiveBrief(
    String studioToolId, {
    ToolIoEnvelope? envelope,
  }) {
    _openToolById(studioToolId);
    if (envelope != null) {
      setState(() {
        _pendingDeepLinkEnvelope = envelope;
        _deepLinkError = null;
      });
    }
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
          id: 'objective-brief',
          label: 'Investing Objective & External AI Brief',
          subtitle: 'Generate a privacy-gated Master Prompt or paste AI JSON back',
          icon: Icons.assignment_outlined,
          onExecute: () => showObjectiveBriefDialog(
            context,
            onRouteToStudio: _routeFromObjectiveBrief,
          ),
        ),
        CommandPaletteAction(
          id: 'paste-ai-plan',
          label: 'Paste AI Plan / JSON',
          subtitle: 'Inspect & route an external AI envelope or pipeline recipe',
          icon: Icons.paste_outlined,
          onExecute: () => showObjectiveBriefDialog(
            context,
            onRouteToStudio: _routeFromObjectiveBrief,
            initialTab: 1,
          ),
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
          subtitle: 'Toggle AI side drawer (Gemini, OpenAI, Claude, or Ollama)',
          icon: Icons.auto_awesome,
          shortcut: 'Cmd/Ctrl+J',
          onExecute: _toggleAiDrawer,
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
              PlatformMenuItem(
                label: 'Toggle AI Assistant',
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.keyJ,
                  meta: true,
                ),
                onSelected: _toggleAiDrawer,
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
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isWide = screenWidth >= 760;
    final canDockAiDrawer = screenWidth >= 960;
    final aiDrawerWidth = screenWidth >= 1440 ? 400.0 : 360.0;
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
                          padding: const EdgeInsets.only(bottom: 8),
                          child: SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Ask AI Assistant (Cmd/Ctrl+J)',
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.all(6),
                                  constraints: const BoxConstraints(
                                    minWidth: 34,
                                    minHeight: 34,
                                  ),
                                  onPressed: _toggleAiDrawer,
                                  icon: Icon(
                                    Icons.auto_awesome,
                                    size: 19,
                                    color: _aiDrawerOpen
                                        ? AppColors.accent
                                        : AppColors.textSecondary,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Command Palette (Cmd/Ctrl+K)',
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.all(6),
                                  constraints: const BoxConstraints(
                                    minWidth: 34,
                                    minHeight: 34,
                                  ),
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
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.all(6),
                                  constraints: const BoxConstraints(
                                    minWidth: 34,
                                    minHeight: 34,
                                  ),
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
                                      tooltip:
                                          'Settings & Color Pattern Builder',
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.all(6),
                                      constraints: const BoxConstraints(
                                        minWidth: 34,
                                        minHeight: 34,
                                      ),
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
                if (canDockAiDrawer && _aiDrawerMounted)
                  Visibility(
                    visible: _aiDrawerOpen,
                    maintainState: true,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        VerticalDivider(width: 1, color: AppColors.border),
                        SizedBox(
                          width: aiDrawerWidth,
                          child: Material(
                            color: AppColors.surface,
                            child: AiChatPanel(
                              compact: true,
                              showHeader: true,
                              initialPrompt: _aiInitialPrompt,
                              onClose: () =>
                                  setState(() => _aiDrawerOpen = false),
                              onOpenStudio: _openToolById,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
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
        const SingleActivator(LogicalKeyboardKey.keyJ, meta: true):
            _toggleAiDrawer,
        const SingleActivator(LogicalKeyboardKey.keyJ, control: true):
            _toggleAiDrawer,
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
              onOpenAiKeysSettings: () => _showDisplaySettingsDialog(
                context,
                initialCategory: SettingsCategory.aiKeys,
              ),
              onOpenObjectiveBrief: () => showObjectiveBriefDialog(
                context,
                onRouteToStudio: _routeFromObjectiveBrief,
              ),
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
              ValueListenableBuilder<VoidCallback?>(
                valueListenable: StudioScaffold.activeToggleInfo,
                builder: (_, toggleInfo, _) => toggleInfo == null
                    ? const SizedBox.shrink()
                    : ValueListenableBuilder<bool>(
                        valueListenable: StudioScaffold.activeInfoExpanded,
                        builder: (_, expanded, _) => IconButton(
                          tooltip: expanded
                              ? 'Hide studio info strip'
                              : 'Show studio info strip',
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          icon: Icon(
                            expanded ? Icons.info : Icons.info_outline,
                            size: 18,
                            color: expanded
                                ? AppColors.accent
                                : AppColors.textSecondary,
                          ),
                          onPressed: toggleInfo,
                        ),
                      ),
              ),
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
    bool copied = false;
    Timer? resetTimer;
    showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setDialogState) => ListenableBuilder(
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
                children: [
                  Expanded(
                    child: Text(
                      'Debug Log (${entries.length}) · ${kIsWeb ? 'Web' : 'Desktop'}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Wrap(
                    spacing: 4,
                    children: [
                      TextButton.icon(
                        onPressed: entries.isEmpty
                            ? null
                            : () async {
                                final text = entries
                                    .map(
                                      (e) =>
                                          '[${e.timestamp.toIso8601String()}] [${e.source}] ${e.message}',
                                    )
                                    .join('\n');
                                await Clipboard.setData(
                                  ClipboardData(text: text),
                                );
                                if (!ctx.mounted) return;
                                setDialogState(() => copied = true);
                                resetTimer?.cancel();
                                resetTimer = Timer(
                                  const Duration(seconds: 2),
                                  () {
                                    if (ctx.mounted) {
                                      setDialogState(() => copied = false);
                                    }
                                  },
                                );
                              },
                        icon: Icon(
                          copied ? Icons.check : Icons.copy,
                          size: 15,
                        ),
                        label: Text(copied ? 'Copied' : 'Copy'),
                      ),
                      TextButton(
                        onPressed: entries.isEmpty
                            ? null
                            : DiagnosticsLog.instance.clear,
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
                    : SelectionArea(
                        child: ListView.builder(
                          itemCount: entries.length,
                          itemBuilder: (_, i) {
                            final e = entries[i];
                            final line = '[${e.source}] ${e.message}';
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      line,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: e.isError
                                            ? AppColors.negative
                                            : AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Copy entry',
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 24,
                                      minHeight: 24,
                                    ),
                                    icon: Icon(
                                      Icons.copy,
                                      size: 13,
                                      color: AppColors.textSecondary,
                                    ),
                                    onPressed: () => Clipboard.setData(
                                      ClipboardData(
                                        text:
                                            '[${e.timestamp.toIso8601String()}] $line',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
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
      ),
    ).whenComplete(() {
      resetTimer?.cancel();
      _settingsOpen = false;
    });
  }

  void _showDisplaySettingsDialog(
    BuildContext context, {
    SettingsCategory initialCategory = SettingsCategory.appearance,
  }) {
    if (_settingsOpen) return;
    _settingsOpen = true;
    showAppSettingsDialog(
      context,
      initialCategory: initialCategory,
      onOpenToolId: _openToolById,
      onOpenDiagnostics: () => _showDiagnosticsDialog(context),
    ).whenComplete(() => _settingsOpen = false);
  }
}

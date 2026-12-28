import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../models/formula_trace.dart';
import '../models/studio_guide_registry.dart';
import '../models/tool_io_envelope.dart';
import '../navigation/deep_link.dart';
import '../services/perf_timer.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';
import 'formula_inspector_dialog.dart';
import 'portfolio_saver_dialog.dart';
import 'ticker_import_dialog.dart';
import 'ticker_picker_dialog.dart';
import 'tool_json_io_dialog.dart';

/// Standard responsive shell for every analytics studio.
/// On wide viewports (>= 1040px), [sidebar] sits alongside [sections] in a two-column layout;
/// on narrower viewports, [sidebar] stacks above [sections].
class StudioScaffold extends StatefulWidget {
  /// Callback registered by the currently mounted studio so the single top
  /// toolstrip can open a floating vertical actions menu anchored to `⋮`.
  static final ValueNotifier<void Function(BuildContext anchorContext)?>
      activeActionsTrigger =
      ValueNotifier<void Function(BuildContext anchorContext)?>(null);

  /// Active educational guide for the currently mounted studio (#223), used by
  /// the compact `?` button next to `⋮` in the top toolstrip.
  static final ValueNotifier<StudioGuideContent?> activeGuide =
      ValueNotifier<StudioGuideContent?>(null);

  /// Toggle callback for the active studio's collapsible controls sidebar (#291).
  static final ValueNotifier<VoidCallback?> activeToggleSidebar =
      ValueNotifier<VoidCallback?>(null);

  /// Active JSON I/O importer handle so deep links (`?run=z1:...`) can apply
  /// decoded run envelopes straight into the currently open studio (#292).
  static final ValueNotifier<({String toolId, void Function(ToolIoEnvelope) onImport})?>
      activeJsonIo =
      ValueNotifier<({String toolId, void Function(ToolIoEnvelope) onImport})?>(null);

  /// Toggle callback and expanded state for the inline `ⓘ` studio info strip.
  static final ValueNotifier<VoidCallback?> activeToggleInfo =
      ValueNotifier<VoidCallback?>(null);
  static final ValueNotifier<bool> activeInfoExpanded =
      ValueNotifier<bool>(false);

  /// Clears top-bar studio chrome (`⋮` actions trigger, `ⓘ` info toggle, and
  /// `?` guide button). Called on navigation switches so cached `IndexedStack`
  /// studios never leave stale controls behind on non-[StudioScaffold] views.
  static void clearActiveChrome() {
    activeActionsTrigger.value = null;
    activeGuide.value = null;
    activeToggleSidebar.value = null;
    activeJsonIo.value = null;
    activeToggleInfo.value = null;
    activeInfoExpanded.value = false;
  }

  final String title;
  final String subtitle;
  final String? guideId;
  final Widget? jsonIoButton;
  final Widget? exportButton;
  final Widget? marketDbButton;
  final Widget? portfoliosButton;
  final List<Widget> headerActions;
  final Widget? sidebar;
  final List<Widget> sections;
  final GlobalKey? captureKey;

  const StudioScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    this.guideId,
    this.jsonIoButton,
    this.exportButton,
    this.marketDbButton,
    this.portfoliosButton,
    this.headerActions = const [],
    this.sidebar,
    required this.sections,
    this.captureKey,
  });

  @override
  State<StudioScaffold> createState() => _StudioScaffoldState();
}

class _StudioScaffoldState extends State<StudioScaffold> {
  bool _showSidebar = true;
  bool _showInfoPanel = false;
  void Function(BuildContext)? _registeredTrigger;
  StudioGuideContent? _registeredGuide;
  VoidCallback? _registeredToggleSidebar;
  VoidCallback? _registeredToggleInfo;
  ({String toolId, void Function(ToolIoEnvelope) onImport})? _registeredJsonIo;

  @override
  void dispose() {
    final trigger = _registeredTrigger;
    final guide = _registeredGuide;
    final toggle = _registeredToggleSidebar;
    final toggleInfo = _registeredToggleInfo;
    final jsonIo = _registeredJsonIo;
    if (trigger != null ||
        guide != null ||
        toggle != null ||
        toggleInfo != null ||
        jsonIo != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (trigger != null &&
            StudioScaffold.activeActionsTrigger.value == trigger) {
          StudioScaffold.activeActionsTrigger.value = null;
        }
        if (guide != null && StudioScaffold.activeGuide.value == guide) {
          StudioScaffold.activeGuide.value = null;
        }
        if (toggle != null &&
            StudioScaffold.activeToggleSidebar.value == toggle) {
          StudioScaffold.activeToggleSidebar.value = null;
        }
        if (toggleInfo != null &&
            StudioScaffold.activeToggleInfo.value == toggleInfo) {
          StudioScaffold.activeToggleInfo.value = null;
          StudioScaffold.activeInfoExpanded.value = false;
        }
        if (jsonIo != null && StudioScaffold.activeJsonIo.value == jsonIo) {
          StudioScaffold.activeJsonIo.value = null;
        }
      });
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (kDebugMode) {
      final sw = Stopwatch()..start();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        sw.stop();
        PerfTimer.record(
          'Studio ready · ${widget.title}',
          sw.elapsedMilliseconds,
        );
      });
    }
  }

  Widget _buildSidebarWithHideControl() {
    return widget.sidebar!;
  }

  Widget _disabledMenuButton(IconData icon, String label) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: const Size(0, 28),
      ),
      onPressed: null,
      icon: Icon(icon, size: 14),
      label: Text(label, style: const TextStyle(fontSize: 11)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final actions = <Widget>[
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          minimumSize: const Size(0, 28),
        ),
        onPressed: widget.sidebar == null
            ? null
            : () {
                if (!mounted) return;
                setState(() => _showSidebar = !_showSidebar);
              },
        icon: Icon(
          _showSidebar ? Icons.view_sidebar_outlined : Icons.view_sidebar,
          size: 14,
        ),
        label: Text(
          _showSidebar ? 'Hide Controls' : 'Show Controls',
          style: const TextStyle(fontSize: 11),
        ),
      ),
      widget.jsonIoButton ?? _disabledMenuButton(Icons.data_object, 'JSON I/O'),
      widget.exportButton ??
          _disabledMenuButton(Icons.download_outlined, 'Export'),
      widget.marketDbButton ?? const TickerImportButton(),
      widget.portfoliosButton ??
          PortfolioPickerButton(currentHoldings: () => const []),
      ...widget.headerActions,
    ];

    void triggerFn(BuildContext anchorContext) {
            final box = anchorContext.findRenderObject() as RenderBox?;
            final overlay = Overlay.of(anchorContext)
                .context
                .findRenderObject() as RenderBox?;
            if (box == null || overlay == null) return;
            final pos = box.localToGlobal(Offset.zero, ancestor: overlay);
            final rect = RelativeRect.fromRect(
              Rect.fromLTWH(pos.dx, pos.dy + box.size.height + 4, box.size.width, 0),
              Offset.zero & overlay.size,
            );
            showMenu<void>(
              context: anchorContext,
              position: rect,
              color: AppColors.surfaceElevated,
              elevation: 8,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: AppColors.border),
              ),
              items: [
                PopupMenuItem<void>(
                  enabled: false,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.title,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.subtitle,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      Divider(height: 12, color: AppColors.border),
                      for (int i = 0; i < actions.length; i++) ...[
                        if (i > 0) const SizedBox(height: 6),
                        actions[i],
                      ],
                    ],
                  ),
                ),
              ],
            );
          }
    final resolvedGuideId = widget.guideId ??
        (widget.jsonIoButton is ToolJsonIoButton
            ? (widget.jsonIoButton! as ToolJsonIoButton).toolId
            : null);
    final guide = resolvedGuideId == null ? null : kStudioGuides[resolvedGuideId];
    final VoidCallback? toggleFn = widget.sidebar == null
        ? null
        : () {
            if (!mounted) return;
            setState(() => _showSidebar = !_showSidebar);
          };
    final jsonIoHandle = widget.jsonIoButton is ToolJsonIoButton
        ? (
            toolId: (widget.jsonIoButton! as ToolJsonIoButton).toolId,
            onImport: (widget.jsonIoButton! as ToolJsonIoButton).onImportEnvelope,
          )
        : null;

    final VoidCallback? toggleInfoFn = guide == null && widget.subtitle.isEmpty
        ? null
        : () {
            if (!mounted) return;
            final next = !_showInfoPanel;
            setState(() => _showInfoPanel = next);
            StudioScaffold.activeInfoExpanded.value = next;
          };

    final isActive = TickerMode.valuesOf(context).enabled;
    if (isActive) {
      _registeredTrigger = triggerFn;
      _registeredGuide = guide;
      _registeredToggleSidebar = toggleFn;
      _registeredToggleInfo = toggleInfoFn;
      _registeredJsonIo = jsonIoHandle;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && TickerMode.valuesOf(context).enabled) {
          StudioScaffold.activeActionsTrigger.value = triggerFn;
          StudioScaffold.activeGuide.value = guide;
          StudioScaffold.activeToggleSidebar.value = toggleFn;
          StudioScaffold.activeToggleInfo.value = toggleInfoFn;
          StudioScaffold.activeInfoExpanded.value = _showInfoPanel;
          StudioScaffold.activeJsonIo.value = jsonIoHandle;
        }
      });
    }

    final infoStrip = _showInfoPanel
        ? _StudioInfoStrip(
            title: widget.title,
            summary: guide?.summary ?? widget.subtitle,
            steps: guide?.effectiveQuickSteps ?? const [],
            nextToolIds: guide?.nextToolIds ?? const [],
            onLoadExample: (jsonIoHandle != null &&
                    kToolExampleInputs[jsonIoHandle.toolId] != null)
                ? () => jsonIoHandle.onImport(
                      ToolIoEnvelope.now(
                        tool: jsonIoHandle.toolId,
                        inputs: Map<String, dynamic>.from(
                          kToolExampleInputs[jsonIoHandle.toolId]!,
                        ),
                      ),
                    )
                : null,
            onClose: () {
              setState(() => _showInfoPanel = false);
              StudioScaffold.activeInfoExpanded.value = false;
            },
          )
        : null;

    final isCollapsed = widget.sidebar != null && !_showSidebar;
    final bodyContent = SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?infoStrip,
          widget.sidebar == null
              ? _buildSectionsColumn()
              : !_showSidebar
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _EdgeCollapseHandle(
                          isCollapsed: true,
                          onTap: () => setState(() => _showSidebar = true),
                        ),
                        Expanded(child: _buildSectionsColumn()),
                      ],
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth >= 1040;
                        final content = isWide
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 270,
                                    child: _buildSidebarWithHideControl(),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(child: _buildSectionsColumn()),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildSidebarWithHideControl(),
                                  const SizedBox(height: 6),
                                  _buildSectionsColumn(),
                                ],
                              );
                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            content,
                            Positioned(
                              top: 0,
                              bottom: 0,
                              left: isWide ? 244 : null,
                              right: isWide ? null : 2,
                              child: _EdgeCollapseHandle(
                                isCollapsed: false,
                                onTap: () =>
                                    setState(() => _showSidebar = false),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
        ],
      ),
    );

    final horizontalLeft = isCollapsed ? 0.0 : 8.0;
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        left: horizontalLeft,
        right: 8,
        top: 8,
        bottom: 8,
      ),
      child: widget.captureKey == null
          ? bodyContent
          : RepaintBoundary(
              key: widget.captureKey,
              child: ColoredBox(
                color: AppColors.bg,
                child: Padding(
                  padding: EdgeInsets.only(
                    left: horizontalLeft,
                    right: 8,
                    top: 8,
                    bottom: 8,
                  ),
                  child: bodyContent,
                ),
              ),
            ),
    );
  }

  Widget _buildSectionsColumn() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < widget.sections.length; i++) ...[
          if (i > 0) const SizedBox(height: 6),
          widget.sections[i],
        ],
      ],
    );
  }
}

class InfoBubbleIcon extends StatelessWidget {
  final String title;
  final String message;
  final double size;

  const InfoBubbleIcon({
    super.key,
    required this.title,
    required this.message,
    this.size = 13,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: message,
      waitDuration: const Duration(milliseconds: 250),
      preferBelow: false,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      textStyle: TextStyle(
        fontSize: 11.5,
        color: AppColors.textPrimary,
        height: 1.35,
      ),
      child: InkWell(
        onTap: () {
          showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              backgroundColor: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: AppColors.border),
              ),
              title: Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 18,
                    color: AppColors.accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: SingleChildScrollView(
                  child: Text(
                    message,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.45,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Got it', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          );
        },
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Icon(
            Icons.info_outline,
            size: size,
            color: AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class ScorecardMetric {
  final String title;
  final String value;
  final String subtitle;
  final Color? valueColor;
  final String? infoText;
  /// Optional lazy "Show Your Work" builder (#283). Invoked only when the user
  /// taps the formula icon so rebuilds and hot loops incur zero allocation.
  final FormulaTrace Function()? traceBuilder;

  const ScorecardMetric({
    required this.title,
    required this.value,
    required this.subtitle,
    this.valueColor,
    this.infoText,
    this.traceBuilder,
  });
}

/// Responsive KPI scorecard grid (1–4 columns depending on available width).
class ScorecardGrid extends StatelessWidget {
  final List<ScorecardMetric> metrics;
  final int maxColumns;

  const ScorecardGrid({super.key, required this.metrics, this.maxColumns = 4});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 780
            ? maxColumns.clamp(1, metrics.length)
            : (constraints.maxWidth >= 440 ? 2 : 1);
        final itemWidth = (constraints.maxWidth - (cols - 1) * 8) / cols;

        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: metrics.map((m) {
            return SizedBox(
              width: itemWidth,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              m.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.2,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                          if (m.traceBuilder != null)
                            IconButton(
                              tooltip: 'Show your work',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 20,
                                minHeight: 20,
                              ),
                              icon: Icon(
                                Icons.functions,
                                size: 13,
                                color: AppColors.accent,
                              ),
                              onPressed: () => showFormulaInspectorDialog(
                                context,
                                m.traceBuilder!(),
                              ),
                            ),
                          if (m.infoText != null)
                            InfoBubbleIcon(
                              title: m.title,
                              message: m.infoText!,
                              size: 13,
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        m.value,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: m.valueColor ?? AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        m.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}

/// Standard card wrapper for charts with optional window/mode controls.
/// Debug-only widget probe that records first-frame mount duration for any
/// individual chart or table card into [PerfTimer] / [DiagnosticsLog].
class _PerfMountProbe extends StatefulWidget {
  final String label;
  final Widget child;

  const _PerfMountProbe({required this.label, required this.child});

  @override
  State<_PerfMountProbe> createState() => _PerfMountProbeState();
}

class _PerfMountProbeState extends State<_PerfMountProbe> {
  @override
  void initState() {
    super.initState();
    final sw = Stopwatch()..start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      sw.stop();
      PerfTimer.record(widget.label, sw.elapsedMilliseconds);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class ChartCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? infoText;
  final Widget? trailing;
  final Widget child;

  const ChartCard({
    super.key,
    required this.title,
    this.subtitle,
    this.infoText,
    this.trailing,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final card = Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 6,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        if (infoText != null) ...[
                          const SizedBox(width: 6),
                          InfoBubbleIcon(title: title, message: infoText!),
                        ],
                      ],
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
    return kDebugMode
        ? _PerfMountProbe(label: 'Chart · $title', child: card)
        : card;
  }
}

/// Standard card wrapper for horizontally scrollable analytical data tables.
class AnalyticsTableCard extends StatelessWidget {
  final String title;
  final String? infoText;
  final Widget? trailing;
  final List<DataColumn> columns;
  final List<DataRow> rows;
  final int? sortColumnIndex;
  final bool sortAscending;

  const AnalyticsTableCard({
    super.key,
    required this.title,
    this.infoText,
    this.trailing,
    required this.columns,
    required this.rows,
    this.sortColumnIndex,
    this.sortAscending = true,
  });

  @override
  Widget build(BuildContext context) {
    final card = Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    if (infoText != null) ...[
                      const SizedBox(width: 6),
                      InfoBubbleIcon(title: title, message: infoText!),
                    ],
                  ],
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowHeight: 24,
                dataRowMinHeight: 24,
                dataRowMaxHeight: 26,
                horizontalMargin: 8,
                columnSpacing: 14,
                sortColumnIndex: sortColumnIndex,
                sortAscending: sortAscending,
                columns: columns,
                rows: rows,
              ),
            ),
          ],
        ),
      ),
    );
    return kDebugMode
        ? _PerfMountProbe(label: 'Table · $title', child: card)
        : card;
  }
}

class UniverseTickerItem {
  final String ticker;
  final String name;
  final bool isActive;
  final bool isFocused;

  const UniverseTickerItem({
    required this.ticker,
    required this.name,
    required this.isActive,
    required this.isFocused,
  });
}

/// Reusable fund universe selector with chips and space/comma/newline-delimited bulk loader.
class TickerUniverseBar extends StatelessWidget {
  final String label;
  final List<UniverseTickerItem> items;
  final ValueChanged<String> onSelectTicker;
  final ValueChanged<String>? onRemoveTicker;
  final VoidCallback? onSelectAll;
  final TextEditingController bulkController;
  final ValueChanged<String> onLoadBulk;
  final ValueChanged<String>? onBulkInputChanged;
  final List<String> suggestions;
  final String? indexBadge;
  final String bulkStatus;
  final String hintText;

  const TickerUniverseBar({
    super.key,
    this.label = 'Active Funds (click a chip to focus)',
    required this.items,
    required this.onSelectTicker,
    this.onRemoveTicker,
    this.onSelectAll,
    required this.bulkController,
    required this.onLoadBulk,
    this.onBulkInputChanged,
    this.suggestions = const [],
    this.indexBadge,
    this.bulkStatus = '',
    this.hintText = 'Paste space, comma, or newline-delimited tickers (e.g. IJS IWN RZV VBR)...',
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (onSelectAll != null)
              TextButton(
                onPressed: onSelectAll,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('Select All', style: TextStyle(fontSize: 11)),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 5,
          runSpacing: 5,
          children: items.map((item) {
            return InputChip(
              visualDensity: VisualDensity.compact,
              labelPadding: const EdgeInsets.symmetric(horizontal: 2),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              label: Text(
                item.ticker,
                style: TextStyle(
                  fontSize: 11,
                  color: item.isFocused
                      ? AppColors.accent
                      : AppColors.textPrimary,
                  fontWeight: item.isFocused
                      ? FontWeight.w700
                      : FontWeight.w500,
                ),
              ),
              tooltip: item.isActive
                  ? '${item.name} · Click to focus, × to remove'
                  : '${item.name} · Click to add',
              selected: item.isActive,
              selectedColor: AppColors.surfaceElevated,
              backgroundColor: AppColors.bg,
              showCheckmark: item.isActive,
              checkmarkColor: item.isFocused
                  ? AppColors.accent
                  : AppColors.positive,
              side: BorderSide(
                color: item.isFocused
                    ? AppColors.accent
                    : (item.isActive
                          ? AppColors.positive.withValues(alpha: 0.7)
                          : AppColors.border),
              ),
              onPressed: () => onSelectTicker(item.ticker),
              onDeleted: item.isActive && onRemoveTicker != null
                  ? () => onRemoveTicker!(item.ticker)
                  : null,
              deleteIconColor: AppColors.textSecondary,
            );
          }).toList(),
        ),
        const SizedBox(height: 8),
        if (indexBadge != null) ...[
          Text(
            indexBadge!,
            style: TextStyle(
              fontSize: 10.5,
              color: AppColors.positive,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
        ],
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 30,
                child: TextField(
                  controller: bulkController,
                  style: const TextStyle(fontSize: 11.5),
                  decoration: InputDecoration(
                    hintText: hintText,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  ),
                  onChanged: onBulkInputChanged,
                  onSubmitted: onLoadBulk,
                ),
              ),
            ),
            const SizedBox(width: 4),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 30),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
              ),
              onPressed: () => showTickerPickerDialog(
                context,
                activeTickers: items
                    .where((e) => e.isActive)
                    .map((e) => e.ticker)
                    .toList(),
                availableTickers: items
                    .map((e) => (ticker: e.ticker, name: e.name))
                    .toList(),
                onLoadTickers: onLoadBulk,
              ),
              child: const Tooltip(
                message: 'Browse tickers & saved portfolios',
                child: Icon(Icons.manage_search, size: 15),
              ),
            ),
            const SizedBox(width: 4),
            FilledButton(
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 30),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
              ),
              onPressed: () => onLoadBulk(bulkController.text),
              child: const Text('Load', style: TextStyle(fontSize: 11)),
            ),
          ],
        ),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: suggestions.map((sym) {
              return ActionChip(
                visualDensity: VisualDensity.compact,
                labelPadding: EdgeInsets.zero,
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 0),
                label: Text('+ $sym', style: const TextStyle(fontSize: 10.5)),
                onPressed: () => onLoadBulk(sym),
              );
            }).toList(),
          ),
        ],
        if (bulkStatus.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            bulkStatus,
            style: TextStyle(
              fontSize: 11,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }
}

class WeightAllocationItem {
  final String ticker;
  final String name;
  final double weightPct;

  const WeightAllocationItem({
    required this.ticker,
    required this.name,
    required this.weightPct,
  });
}

/// Reusable portfolio weight/allocation editor with sliders, total indicator, and Normalize button.
class WeightAllocationEditor extends StatelessWidget {
  final String title;
  final List<WeightAllocationItem> items;
  final void Function(String ticker, double newWeightPct) onWeightChanged;
  final VoidCallback? onNormalize;

  const WeightAllocationEditor({
    super.key,
    this.title = 'Portfolio Weights',
    required this.items,
    required this.onWeightChanged,
    this.onNormalize,
  });

  @override
  Widget build(BuildContext context) {
    final total = items.fold<double>(0.0, (s, e) => s + e.weightPct);
    final isBalanced = (total - 100.0).abs() < 0.1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Total: ${total.toStringAsFixed(1)}%',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: isBalanced ? AppColors.positive : AppColors.warning,
                    ),
                  ),
                  if (onNormalize != null && !isBalanced) ...[
                    const SizedBox(width: 6),
                    TextButton(
                      onPressed: onNormalize,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text(
                        'Normalize',
                        style: TextStyle(fontSize: 11),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        ...items.map((item) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      item.ticker,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    _EditableMetricValue(
                      rawValue: item.weightPct,
                      formattedText: '${item.weightPct.toStringAsFixed(1)}%',
                      min: 0,
                      max: 100,
                      color: AppColors.accent,
                      onCommit: (v) => onWeightChanged(item.ticker, v),
                    ),
                  ],
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 4.5,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 9,
                    ),
                  ),
                  child: Slider(
                    value: item.weightPct.clamp(0.0, 100.0),
                    min: 0,
                    max: 100,
                    divisions: 100,
                    onChanged: (v) => onWeightChanged(item.ticker, v),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

class ParameterSliderItem {
  final String id;
  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String Function(double) formatValue;
  final String? infoText;

  const ParameterSliderItem({
    required this.id,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.formatValue,
    this.infoText,
  });
}

/// Reusable parameter slider group for Monte Carlo, Retirement, and Fixed Income studios.
class ParameterSliderGroup extends StatelessWidget {
  final String title;
  final String? infoText;
  final List<ParameterSliderItem> items;
  final void Function(String id, double newValue) onChanged;

  const ParameterSliderGroup({
    super.key,
    required this.title,
    this.infoText,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (infoText != null) ...[
              const SizedBox(width: 6),
              InfoBubbleIcon(title: title, message: infoText!),
            ],
          ],
        ),
        const SizedBox(height: 6),
        ...items.map((p) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        p.label,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _EditableMetricValue(
                      rawValue: p.value,
                      formattedText: p.formatValue(p.value),
                      min: p.min,
                      max: p.max,
                      color: AppColors.textPrimary,
                      onCommit: (v) => onChanged(p.id, v),
                    ),
                  ],
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 4.5,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 9,
                    ),
                  ),
                  child: Slider(
                    value: p.value.clamp(p.min, p.max),
                    min: p.min,
                    max: p.max,
                    divisions: p.divisions,
                    onChanged: (v) => onChanged(p.id, v),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

/// Top filter & search toolbar for Screener and Matrix pages.
class FilterToolbar extends StatelessWidget {
  final TextEditingController searchController;
  final String searchHint;
  final ValueChanged<String> onSearchChanged;
  final List<Widget> filters;

  const FilterToolbar({
    super.key,
    required this.searchController,
    this.searchHint = 'Filter by ticker, name, or category...',
    required this.onSearchChanged,
    this.filters = const [],
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 260,
              height: 30,
              child: TextField(
                controller: searchController,
                onChanged: onSearchChanged,
                style: const TextStyle(fontSize: 11.5),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search, size: 16),
                  hintText: searchHint,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                ),
              ),
            ),
            ...filters,
          ],
        ),
      ),
    );
  }
}

/// Click-to-edit numeric value badge used by [WeightAllocationEditor] and [ParameterSliderGroup].
class _EditableMetricValue extends StatefulWidget {
  final double rawValue;
  final String formattedText;
  final double min;
  final double max;
  final Color color;
  final ValueChanged<double> onCommit;

  const _EditableMetricValue({
    required this.rawValue,
    required this.formattedText,
    required this.min,
    required this.max,
    required this.color,
    required this.onCommit,
  });

  @override
  State<_EditableMetricValue> createState() => _EditableMetricValueState();
}

class _EditableMetricValueState extends State<_EditableMetricValue> {
  bool _editing = false;
  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _startEdit() {
    final isWhole =
        (widget.rawValue - widget.rawValue.roundToDouble()).abs() < 1e-6;
    _controller.text = isWhole
        ? widget.rawValue.round().toString()
        : widget.rawValue.toStringAsFixed(2);
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
    setState(() => _editing = true);
  }

  void _commitEdit() {
    if (!_editing) return;
    final cleaned = _controller.text.replaceAll(RegExp(r'[^0-9.\-]'), '');
    final parsed = double.tryParse(cleaned);
    setState(() => _editing = false);
    if (parsed != null) {
      widget.onCommit(parsed.clamp(widget.min, widget.max).toDouble());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_editing) {
      return TapRegion(
        onTapOutside: (_) => _commitEdit(),
        child: SizedBox(
          width: 76,
          height: 24,
          child: TextField(
            controller: _controller,
            autofocus: true,
            textAlign: TextAlign.right,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: TextStyle(fontSize: 11.5, color: AppColors.textPrimary),
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            ),
            onSubmitted: (_) => _commitEdit(),
          ),
        ),
      );
    }

    return Tooltip(
      message: 'Click to type exact value',
      child: InkWell(
        onTap: _startEdit,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: widget.color.withValues(alpha: 0.45),
                width: 1,
              ),
            ),
          ),
          child: Text(
            widget.formattedText,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: widget.color,
            ),
          ),
        ),
      ),
    );
  }
}

/// Edge hover zone that reveals a compact chevron pill to collapse or expand
/// the studio control panel without permanently consuming layout space.
class _StudioInfoStrip extends StatelessWidget {
  final String title;
  final String summary;
  final List<String> steps;
  final List<String> nextToolIds;
  final VoidCallback? onLoadExample;
  final VoidCallback onClose;

  const _StudioInfoStrip({
    required this.title,
    required this.summary,
    required this.steps,
    required this.nextToolIds,
    required this.onLoadExample,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline, size: 16, color: AppColors.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Hide studio info',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                icon: const Icon(Icons.close, size: 15),
                onPressed: onClose,
              ),
            ],
          ),
          if (summary.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              summary,
              style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
            ),
          ],
          if (steps.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (int i = 0; i < steps.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '${i + 1}. ${steps[i]}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
          ],
          if (onLoadExample != null || nextToolIds.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (onLoadExample != null)
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 28),
                    ),
                    onPressed: onLoadExample,
                    icon: const Icon(Icons.play_lesson_outlined, size: 14),
                    label: const Text(
                      'Load Example',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                for (final id in nextToolIds)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      'Next: ${id.replaceAll('_', ' ')}',
                      style: const TextStyle(fontSize: 10.5),
                    ),
                    onPressed: () => WorkspaceContext.instance
                        .requestOpenTool(studioToolIdForEnvelopeTool(id)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _EdgeCollapseHandle extends StatefulWidget {
  final bool isCollapsed;
  final VoidCallback onTap;

  const _EdgeCollapseHandle({
    required this.isCollapsed,
    required this.onTap,
  });

  @override
  State<_EdgeCollapseHandle> createState() => _EdgeCollapseHandleState();
}

class _EdgeCollapseHandleState extends State<_EdgeCollapseHandle> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tooltip = widget.isCollapsed ? 'Show controls' : 'Hide controls';
    return Semantics(
      button: true,
      label: tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: widget.onTap,
          child: SizedBox(
            width: widget.isCollapsed ? 16 : 24,
            child: Align(
              alignment: widget.isCollapsed
                  ? Alignment.topLeft
                  : Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.only(top: 9),
                child: Tooltip(
                  message: tooltip,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 140),
                    opacity: _hovered
                        ? 1.0
                        : (widget.isCollapsed ? 0.55 : 0.0),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      width: _hovered
                          ? 20
                          : (widget.isCollapsed ? 14 : 14),
                      height: 36,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: widget.isCollapsed
                            ? const BorderRadius.horizontal(
                                right: Radius.circular(6),
                              )
                            : const BorderRadius.horizontal(
                                left: Radius.circular(6),
                              ),
                        border: Border.all(color: AppColors.border),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x33000000),
                            blurRadius: 6,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Icon(
                        widget.isCollapsed
                            ? Icons.chevron_right
                            : Icons.chevron_left,
                        size: 16,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

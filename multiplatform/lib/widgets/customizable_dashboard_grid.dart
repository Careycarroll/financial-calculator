import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/display_settings.dart';
import '../theme/app_theme.dart';

/// Provides the inner pixel height of a card inside [CustomizableDashboardGrid]
/// so charts can scale dynamically when resized.
class DashboardCardSizeScope extends InheritedWidget {
  final double width;
  final double height;

  const DashboardCardSizeScope({
    super.key,
    required this.width,
    required this.height,
    required super.child,
  });

  static DashboardCardSizeScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DashboardCardSizeScope>();

  @override
  bool updateShouldNotify(covariant DashboardCardSizeScope oldWidget) =>
      oldWidget.width != width || oldWidget.height != height;
}

/// Definition for a single movable & resizable card in [CustomizableDashboardGrid].
class DashboardItem {
  final String id;
  final String title;
  final bool defaultFullWidth;
  /// Default column span out of 12 (e.g., 4 = 1/3, 6 = 1/2, 8 = 2/3, 12 = Full).
  final int? defaultSpan;
  /// Default height in grid row units (each unit is `rowHeight` px).
  final int defaultRows;
  /// Whether this card has a natural content height (e.g. tables) that can be
  /// measured and snapped to the exact number of grid rows needed.
  final bool canAutoFit;
  /// Optional width/height ratio used by Auto-Fit / Reset for chart cards
  /// (e.g., 2.4 for wide time-series, 1.3 for donuts/heatmaps).
  final double? preferredAspectRatio;
  final Widget child;

  const DashboardItem({
    required this.id,
    required this.title,
    this.defaultFullWidth = true,
    this.defaultSpan,
    this.defaultRows = 8,
    this.canAutoFit = false,
    this.preferredAspectRatio,
    required this.child,
  });

  int get resolvedDefaultSpan => defaultSpan ?? (defaultFullWidth ? 12 : 6);
}

class _GridCell {
  String id;
  int x; // 0..columns-1
  int y; // 0..∞
  int w; // 2..columns
  int h; // 2..24
  bool hidden;

  _GridCell({
    required this.id,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    this.hidden = false,
  });

  bool overlaps(_GridCell other) {
    if (id == other.id || hidden || other.hidden) return false;
    return x < other.x + other.w &&
        x + w > other.x &&
        y < other.y + other.h &&
        y + h > other.y;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'x': x,
        'y': y,
        'w': w,
        'h': h,
        'hidden': hidden,
      };

  static _GridCell? fromJson(Map<String, dynamic> j, {int maxColumns = 48}) {
    final id = j['id'];
    final x = j['x'];
    final y = j['y'];
    final w = j['w'];
    final h = j['h'];
    if (id is! String || x is! int || y is! int || w is! int || h is! int) {
      return null;
    }
    final clampedW = w.clamp(2, maxColumns).toInt();
    final clampedX = x.clamp(0, math.max(0, maxColumns - clampedW)).toInt();
    return _GridCell(
      id: id,
      x: clampedX,
      y: math.max(0, y),
      w: clampedW,
      h: h.clamp(1, 96),
      hidden: (j['hidden'] as bool?) ?? false,
    );
  }
}

/// True 2D configurable-column `(x, y, w, h)` drag-and-resize dashboard grid.
/// [DashboardItem.defaultSpan] values use a 12-column design basis and scale
/// proportionally to the active column count.
/// Zero external dependencies; persists layout per [storageKey].
class CustomizableDashboardGrid extends StatefulWidget {
  final String storageKey;
  final List<DashboardItem> items;
  final double gap;
  final double rowHeight;
  final int columns;

  const CustomizableDashboardGrid({
    super.key,
    required this.storageKey,
    required this.items,
    this.gap = 8,
    this.rowHeight = 28,
    this.columns = 24,
  });

  @override
  State<CustomizableDashboardGrid> createState() =>
      _CustomizableDashboardGridState();
}

class _CustomizableDashboardGridState extends State<CustomizableDashboardGrid> {
  static const _storagePrefix = 'fc_dash_grid_v2_';
  static const int _designColumns = 12;
  static const double _minCardPx = 64.0;
  static const double _maxCardPx = 1200.0;
  static const double _minChartPx = 140.0;
  static const double _maxChartPx = 640.0;

  int _rowsForPx(double px, {bool round = false}) {
    final raw = (px + widget.gap) / (_rowHeight + widget.gap);
    return round ? raw.round() : raw.ceil();
  }

  int get _minRows => math.max(1, _rowsForPx(_minCardPx));
  int get _maxRows => math.max(_minRows, _rowsForPx(_maxCardPx));
  int get _minChartRows => math.max(_minRows, _rowsForPx(_minChartPx));
  int get _maxChartRows => math.max(_minChartRows, _rowsForPx(_maxChartPx));

  bool _editMode = false;
  List<_GridCell> _cells = [];
  late int _columns;
  late double _rowHeight;
  double _lastColWidth = 60.0;
  final Map<String, GlobalKey> _contentKeys = {};

  GlobalKey _contentKeyFor(String id) =>
      _contentKeys.putIfAbsent(id, () => GlobalKey());

  // Active drag/resize preview state
  String? _activeId;
  bool _isResizing = false;
  Offset _dragStartGlobal = Offset.zero;
  int _origX = 0;
  int _origY = 0;
  int _origW = 6;
  int _origH = 6;

  @override
  void initState() {
    super.initState();
    _columns = DisplaySettings.instance.gridColumns;
    _rowHeight = DisplaySettings.instance.gridRowHeight;
    DisplaySettings.instance.addListener(_onDisplaySettingsChanged);
    _cells = _autoPackDefaults();
    _loadLayout();
  }

  void _onDisplaySettingsChanged() {
    if (!mounted) return;
    final ds = DisplaySettings.instance;
    if (ds.gridColumns == _columns &&
        (ds.gridRowHeight - _rowHeight).abs() < 0.5) {
      return;
    }
    setState(() {
      final oldCols = _columns;
      _columns = ds.gridColumns;
      _rowHeight = ds.gridRowHeight;
      if (oldCols != _columns) {
        _rescaleCellsForColumns(oldCols, _columns);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _fitTablesToContent());
  }

  void _rescaleCellsForColumns(int oldCols, int newCols) {
    if (oldCols <= 0 || newCols <= 0) return;
    final scale = newCols / oldCols;
    for (final c in _cells) {
      c.w = (c.w * scale).round().clamp(2, newCols);
      c.x = (c.x * scale).round().clamp(0, math.max(0, newCols - c.w));
    }
    _packVisibleCells();
  }

  @override
  void dispose() {
    DisplaySettings.instance.removeListener(_onDisplaySettingsChanged);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant CustomizableDashboardGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storageKey != widget.storageKey) {
      _cells = _autoPackDefaults();
      _loadLayout();
    } else {
      _reconcileWithItems();
    }
  }

  int _scaledSpan(DashboardItem item) {
    final scale = _columns / _designColumns;
    return (item.resolvedDefaultSpan * scale).round().clamp(2, _columns);
  }

  /// Finds the highest, leftmost `(x, y)` slot that fits `w × h` without
  /// overlapping any cell in [placed].
  (int, int) _findFirstFitSlot(List<_GridCell> placed, int w, int h) {
    final clampedW = w.clamp(2, _columns);
    final candidateYs = <int>{0};
    for (final p in placed) {
      candidateYs.add(p.y + p.h);
    }
    final sortedYs = candidateYs.toList()..sort();

    for (final y in sortedYs) {
      for (int x = 0; x <= _columns - clampedW; x++) {
        final overlaps = placed.any(
          (p) =>
              x < p.x + p.w &&
              x + clampedW > p.x &&
              y < p.y + p.h &&
              y + h > p.y,
        );
        if (!overlaps) return (x, y);
      }
    }
    return (0, sortedYs.isEmpty ? 0 : sortedYs.last);
  }

  /// First-fit bin-packing for visible cells while preserving `(y, x)` order.
  void _packVisibleCells() {
    final visible = _cells.where((c) => !c.hidden).toList()
      ..sort((a, b) => a.y != b.y ? a.y.compareTo(b.y) : a.x.compareTo(b.x));
    final placed = <_GridCell>[];
    for (final cell in visible) {
      cell.w = cell.w.clamp(2, _columns);
      cell.h = cell.h.clamp(_minRows, _maxRows);
      final (x, y) = _findFirstFitSlot(placed, cell.w, cell.h);
      cell.x = x;
      cell.y = y;
      placed.add(cell);
    }
  }

  List<_GridCell> _autoPackDefaults() {
    final result = <_GridCell>[];
    for (final item in widget.items) {
      final w = _scaledSpan(item);
      final h = item.defaultRows.clamp(_minRows, _maxRows);
      final (x, y) = _findFirstFitSlot(result, w, h);
      result.add(_GridCell(id: item.id, x: x, y: y, w: w, h: h));
    }
    return result;
  }

  void _reconcileWithItems() {
    final validIds = {for (final i in widget.items) i.id};
    final existingIds = {for (final c in _cells) c.id};
    final next = _cells.where((c) => validIds.contains(c.id)).toList();
    int maxY = 0;
    for (final c in next) {
      if (!c.hidden) maxY = math.max(maxY, c.y + c.h);
    }
    for (final item in widget.items) {
      if (!existingIds.contains(item.id)) {
        final w = _scaledSpan(item);
        next.add(
          _GridCell(id: item.id, x: 0, y: maxY, w: w, h: item.defaultRows),
        );
        maxY += item.defaultRows;
      }
    }
    _cells = next;
  }

  Future<void> _loadLayout() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_storagePrefix${widget.storageKey}');
      if (raw == null) {
        if (mounted) {
          WidgetsBinding.instance
              .addPostFrameCallback((_) => _fitTablesToContent());
        }
        return;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final parsed = <_GridCell>[];
      for (final entry in decoded) {
        if (entry is Map<String, dynamic>) {
          final cell = _GridCell.fromJson(entry, maxColumns: _columns);
          if (cell != null) parsed.add(cell);
        }
      }
      if (parsed.isEmpty || !mounted) return;
      setState(() {
        _cells = parsed;
        _reconcileWithItems();
        for (final c in _cells) {
          c.w = c.w.clamp(2, _columns);
          c.x = c.x.clamp(0, math.max(0, _columns - c.w));
          c.h = c.h.clamp(_minRows, _maxRows);
        }
      });
    } catch (_) {
      // Ignore storage errors in headless/test environments.
    }
  }

  Future<void> _saveLayout() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode([for (final c in _cells) c.toJson()]);
      await prefs.setString('$_storagePrefix${widget.storageKey}', encoded);
    } catch (_) {}
  }

  void _resetLayout() {
    setState(() => _cells = _autoPackDefaults());
    _saveLayout();
    WidgetsBinding.instance.addPostFrameCallback((_) => _fitTablesToContent());
  }

  double? _findNaturalTableWidth(BuildContext root) {
    double? maxTableW;
    void visit(Element el) {
      final ro = el.renderObject;
      if (ro is RenderTable && ro.hasSize) {
        final w = ro.size.width;
        if (maxTableW == null || w > maxTableW!) maxTableW = w;
        return;
      }
      el.visitChildren(visit);
    }

    if (root is Element) {
      root.visitChildren(visit);
    }
    return maxTableW;
  }

  void _fitTablesToContent() {
    if (!mounted) return;
    final changedIds = <String>[];
    final editBarH = _editMode ? 24.0 : 0.0;
    for (final item in widget.items) {
      final c = _cells.where((e) => e.id == item.id && !e.hidden).firstOrNull;
      if (c == null) continue;
      bool itemChanged = false;
      if (item.canAutoFit) {
        final ctx = _contentKeys[item.id]?.currentContext;
        if (ctx == null) continue;
        final box = ctx.findRenderObject() as RenderBox?;
        if (box == null || !box.hasSize) continue;
        final totalH = box.size.height + editBarH;
        final neededRows =
            _rowsForPx(totalH).clamp(_minRows, _maxRows);
        if (neededRows != c.h) {
          c.h = neededRows;
          itemChanged = true;
        }
        final tableW = _findNaturalTableWidth(ctx);
        if (tableW != null && _lastColWidth > 0) {
          final totalW = tableW + 20.0; // card padding + border
          final neededCols =
              ((totalW + widget.gap) / (_lastColWidth + widget.gap))
                  .ceil()
                  .clamp(2, _columns);
          if (neededCols != c.w) {
            c.w = neededCols;
            c.x = c.x.clamp(0, _columns - c.w);
            itemChanged = true;
          }
        }
      } else if (item.preferredAspectRatio != null && _lastColWidth > 0) {
        final cardW = c.w * _lastColWidth + (c.w - 1) * widget.gap;
        final idealH = (cardW / item.preferredAspectRatio!) + editBarH;
        final neededRows = _rowsForPx(idealH, round: true)
            .clamp(_minChartRows, _maxChartRows);
        if (neededRows != c.h) {
          c.h = neededRows;
          itemChanged = true;
        }
      }
      if (itemChanged) changedIds.add(c.id);
    }
    if (changedIds.isNotEmpty) {
      setState(() {
        _packVisibleCells();
      });
      _saveLayout();
    }
  }

  void _toggleHidden(String id) {
    final c = _cells.where((e) => e.id == id).firstOrNull;
    if (c == null) return;
    setState(() => c.hidden = !c.hidden);
    _saveLayout();
  }

  /// Pushes overlapping cells downward iteratively until there are no overlaps.
  void _resolveCollisions(String movedId) {
    final queue = <String>[movedId];
    final visited = <String>{};
    while (queue.isNotEmpty) {
      final id = queue.removeAt(0);
      if (!visited.add(id)) continue;
      final mover = _cells.where((c) => c.id == id).firstOrNull;
      if (mover == null || mover.hidden) continue;
      for (final other in _cells) {
        if (other.id == mover.id || other.hidden) continue;
        if (mover.overlaps(other)) {
          other.y = mover.y + mover.h;
          queue.add(other.id);
        }
      }
    }
  }

  void _startInteraction(String id, Offset globalPos, {required bool resize}) {
    final c = _cells.where((e) => e.id == id).firstOrNull;
    if (c == null) return;
    setState(() {
      _activeId = id;
      _isResizing = resize;
      _dragStartGlobal = globalPos;
      _origX = c.x;
      _origY = c.y;
      _origW = c.w;
      _origH = c.h;
    });
  }

  void _updateInteraction(Offset globalPos, double colWidth) {
    final id = _activeId;
    if (id == null) return;
    final c = _cells.where((e) => e.id == id).firstOrNull;
    if (c == null) return;

    final dx = globalPos.dx - _dragStartGlobal.dx;
    final dy = globalPos.dy - _dragStartGlobal.dy;
    final stepX = colWidth + widget.gap;
    final stepY = _rowHeight + widget.gap;
    final dCol = (dx / stepX).round();
    final dRow = (dy / stepY).round();

    setState(() {
      if (_isResizing) {
        c.w = (_origW + dCol).clamp(2, _columns - c.x);
        c.h = (_origH + dRow).clamp(_minRows, _maxRows);
      } else {
        c.x = (_origX + dCol).clamp(0, _columns - c.w);
        c.y = math.max(0, _origY + dRow);
      }
      _resolveCollisions(id);
    });
  }

  /// Pulls every visible card upward into the highest non-overlapping row.
  void _compactUp() {
    final sorted = _cells.where((c) => !c.hidden).toList()
      ..sort((a, b) => a.y != b.y ? a.y.compareTo(b.y) : a.x.compareTo(b.x));
    for (final cell in sorted) {
      while (cell.y > 0) {
        final origY = cell.y;
        cell.y -= 1;
        final hits = sorted.any((o) => o.id != cell.id && cell.overlaps(o));
        if (hits) {
          cell.y = origY;
          break;
        }
      }
    }
  }

  void _endInteraction() {
    if (_activeId == null) return;
    setState(() {
      _compactUp();
      _activeId = null;
      _isResizing = false;
    });
    _saveLayout();
  }

  @override
  Widget build(BuildContext context) {
    final itemMap = {for (final i in widget.items) i.id: i};
    final visible = [
      for (final c in _cells)
        if (!c.hidden && itemMap.containsKey(c.id)) (c, itemMap[c.id]!),
    ];
    final hidden = [
      for (final c in _cells)
        if (c.hidden && itemMap.containsKey(c.id)) (c, itemMap[c.id]!),
    ];

    int maxRow = 6;
    for (final (c, _) in visible) {
      maxRow = math.max(maxRow, c.y + c.h);
    }
    final canvasHeight =
        maxRow * _rowHeight + math.max(0, maxRow - 1) * widget.gap;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Compact toolbar
        Row(
          children: [
            if (_editMode)
              const Expanded(
                child: Text(
                  'Drag header to move · Drag bottom-right corner to resize',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                ),
              )
            else
              const Spacer(),
            if (_editMode && hidden.isNotEmpty) ...[
              PopupMenuButton<String>(
                tooltip: 'Restore hidden cards',
                onSelected: _toggleHidden,
                itemBuilder: (_) => [
                  for (final (_, item) in hidden)
                    PopupMenuItem(
                      value: item.id,
                      child: Row(
                        children: [
                          const Icon(Icons.visibility_outlined, size: 15),
                          const SizedBox(width: 8),
                          Text(item.title),
                        ],
                      ),
                    ),
                ],
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Text(
                    'Hidden (${hidden.length})',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
            ],
            if (_editMode) ...[
              const Text('Cols:',
                  style:
                      TextStyle(fontSize: 10.5, color: AppColors.textSecondary)),
              const SizedBox(width: 4),
              DropdownButton<int>(
                value: _columns,
                isDense: true,
                underline: const SizedBox.shrink(),
                style: const TextStyle(fontSize: 11, color: AppColors.textPrimary),
                items: [
                  for (final v in ({6, 12, 18, 24, 36, 48, _columns}.toList()..sort()))
                    DropdownMenuItem(value: v, child: Text('$v')),
                ],
                onChanged: (v) {
                  if (v == null || v == _columns) return;
                  setState(() {
                    final oldCols = _columns;
                    _columns = v;
                    _rescaleCellsForColumns(oldCols, _columns);
                  });
                  WidgetsBinding.instance
                      .addPostFrameCallback((_) => _fitTablesToContent());
                },
              ),
              const SizedBox(width: 10),
              const Text('Row:',
                  style:
                      TextStyle(fontSize: 10.5, color: AppColors.textSecondary)),
              const SizedBox(width: 4),
              DropdownButton<double>(
                value: _rowHeight,
                isDense: true,
                underline: const SizedBox.shrink(),
                style: const TextStyle(fontSize: 11, color: AppColors.textPrimary),
                items: [
                  for (final v in ({16.0, 28.0, 40.0, 52.0, 64.0, _rowHeight}.toList()..sort()))
                    DropdownMenuItem(value: v, child: Text('${v.round()}px')),
                ],
                onChanged: (v) {
                  if (v == null || v == _rowHeight) return;
                  setState(() => _rowHeight = v);
                  WidgetsBinding.instance
                      .addPostFrameCallback((_) => _fitTablesToContent());
                },
              ),
              const SizedBox(width: 8),
            ],
            if (_editMode) ...[
              TextButton.icon(
                onPressed: _fitTablesToContent,
                icon: const Icon(Icons.fit_screen, size: 15),
                label: const Text('Auto-Fit', style: TextStyle(fontSize: 11.5)),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
              const SizedBox(width: 2),
              TextButton.icon(
                onPressed: _resetLayout,
                icon: const Icon(Icons.restart_alt, size: 15),
                label: const Text('Reset', style: TextStyle(fontSize: 11.5)),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
              const SizedBox(width: 4),
            ],
            FilterChip(
              avatar: Icon(
                _editMode ? Icons.check : Icons.dashboard_customize_outlined,
                size: 14,
              ),
              label: Text(
                _editMode ? 'Done Editing' : 'Customize Grid',
                style: const TextStyle(fontSize: 11.5),
              ),
              selected: _editMode,
              onSelected: (v) => setState(() => _editMode = v),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            final totalW = constraints.maxWidth;
            final colW = (totalW - widget.gap * (_columns - 1)) / _columns;
            _lastColWidth = colW;
            final accent = Theme.of(context).colorScheme.primary;

            return SizedBox(
              width: totalW,
              height: canvasHeight + (_editMode ? 120 : 0),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  if (_editMode)
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _GridLinesPainter(
                          columns: _columns,
                          colWidth: colW,
                          rowHeight: _rowHeight,
                          gap: widget.gap,
                          color: accent.withValues(alpha: 0.14),
                        ),
                      ),
                    ),
                  for (final (cell, item) in visible)
                    _buildPositionedCard(
                      cell: cell,
                      item: item,
                      colW: colW,
                      accent: accent,
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildPositionedCard({
    required _GridCell cell,
    required DashboardItem item,
    required double colW,
    required Color accent,
  }) {
    final left = cell.x * (colW + widget.gap);
    final top = cell.y * (_rowHeight + widget.gap);
    final width = cell.w * colW + (cell.w - 1) * widget.gap;
    final height = cell.h * _rowHeight + (cell.h - 1) * widget.gap;
    final isActive = _activeId == cell.id;

    return AnimatedPositioned(
      key: ValueKey(cell.id),
      duration: isActive ? Duration.zero : const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
      left: left,
      top: top,
      width: width,
      height: height,
      child: Container(
        decoration: _editMode
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isActive ? accent : accent.withValues(alpha: 0.45),
                  width: isActive ? 2 : 1,
                ),
              )
            : null,
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_editMode)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (d) => _startInteraction(
                      cell.id,
                      d.globalPosition,
                      resize: false,
                    ),
                    onPanUpdate: (d) =>
                        _updateInteraction(d.globalPosition, colW),
                    onPanEnd: (_) => _endInteraction(),
                    onPanCancel: _endInteraction,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      child: Container(
                        height: 24,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(6),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.drag_indicator, size: 14),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                '${item.title}  (${cell.w}×${cell.h})',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: () => _toggleHidden(cell.id),
                              child: const Padding(
                                padding: EdgeInsets.all(2),
                                child: Icon(
                                  Icons.visibility_off_outlined,
                                  size: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: ClipRect(
                    child: DashboardCardSizeScope(
                      width: width,
                      height: math.max(
                        60.0,
                        height - (_editMode ? 24.0 : 0.0),
                      ),
                      child: SingleChildScrollView(
                        physics: const NeverScrollableScrollPhysics(),
                        child: item.canAutoFit
                            ? KeyedSubtree(
                                key: _contentKeyFor(item.id),
                                child: item.child,
                              )
                            : ConstrainedBox(
                                constraints: BoxConstraints(
                                  minHeight: math.max(
                                    60.0,
                                    height - (_editMode ? 24.0 : 0.0),
                                  ),
                                ),
                                child: item.child,
                              ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (_editMode)
              Positioned(
                right: 0,
                bottom: 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (d) => _startInteraction(
                    cell.id,
                    d.globalPosition,
                    resize: true,
                  ),
                  onPanUpdate: (d) =>
                      _updateInteraction(d.globalPosition, colW),
                  onPanEnd: (_) => _endInteraction(),
                  onPanCancel: _endInteraction,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeDownRight,
                    child: Container(
                      width: 18,
                      height: 18,
                      alignment: Alignment.bottomRight,
                      padding: const EdgeInsets.all(2),
                      child: Icon(
                        Icons.drag_handle,
                        size: 13,
                        color: accent,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _GridLinesPainter extends CustomPainter {
  final int columns;
  final double colWidth;
  final double rowHeight;
  final double gap;
  final Color color;

  const _GridLinesPainter({
    required this.columns,
    required this.colWidth,
    required this.rowHeight,
    required this.gap,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    final stepY = rowHeight + gap;
    final rows = (size.height / stepY).floor();
    for (int r = 0; r < rows; r++) {
      final y = r * stepY;
      for (int c = 0; c < columns; c++) {
        final x = c * (colWidth + gap);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, colWidth, rowHeight),
            const Radius.circular(4),
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GridLinesPainter oldDelegate) =>
      oldDelegate.columns != columns ||
      oldDelegate.colWidth != colWidth ||
      oldDelegate.rowHeight != rowHeight ||
      oldDelegate.color != color;
}

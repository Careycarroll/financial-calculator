import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../navigation/studio_registry.dart';
import '../services/portfolio_store.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';

class CommandPaletteAction {
  final String id;
  final String label;
  final String subtitle;
  final IconData icon;
  final String? shortcut;
  final VoidCallback onExecute;

  const CommandPaletteAction({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.icon,
    this.shortcut,
    required this.onExecute,
  });
}

enum _PaletteGroup { actions, studios, portfolios, tickers }

class _PaletteEntry {
  final _PaletteGroup group;
  final String title;
  final String subtitle;
  final String searchText;
  final IconData icon;
  final String? shortcut;
  final VoidCallback onSelect;

  const _PaletteEntry({
    required this.group,
    required this.title,
    required this.subtitle,
    required this.searchText,
    required this.icon,
    this.shortcut,
    required this.onSelect,
  });
}

/// Opens the global `Cmd/Ctrl+K` Command Palette searching all studios,
/// saved portfolios, active tickers, and quick actions (#291).
Future<void> showCommandPaletteDialog(
  BuildContext context, {
  required List<StudioTool> tools,
  required ValueChanged<StudioTool> onOpenTool,
  required List<CommandPaletteAction> actions,
  WorkspaceContext? workspace,
  PortfolioStore? portfolios,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => CommandPaletteDialog(
      tools: tools,
      onOpenTool: onOpenTool,
      actions: actions,
      workspace: workspace,
      portfolios: portfolios,
    ),
  );
}

class CommandPaletteDialog extends StatefulWidget {
  final List<StudioTool> tools;
  final ValueChanged<StudioTool> onOpenTool;
  final List<CommandPaletteAction> actions;
  final WorkspaceContext? workspace;
  final PortfolioStore? portfolios;

  const CommandPaletteDialog({
    super.key,
    required this.tools,
    required this.onOpenTool,
    required this.actions,
    this.workspace,
    this.portfolios,
  });

  @override
  State<CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<CommandPaletteDialog> {
  final TextEditingController _queryCtrl = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  int _selectedIndex = 0;

  WorkspaceContext get _ws => widget.workspace ?? WorkspaceContext.instance;
  PortfolioStore get _pf => widget.portfolios ?? PortfolioStore.instance;

  @override
  void initState() {
    super.initState();
    _pf.ensureLoaded();
  }

  @override
  void dispose() {
    _queryCtrl.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  List<_PaletteEntry> _buildEntries(String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    final all = <_PaletteEntry>[];

    // Quick actions
    for (final a in widget.actions) {
      all.add(
        _PaletteEntry(
          group: _PaletteGroup.actions,
          title: a.label,
          subtitle: a.subtitle,
          searchText: '${a.id} ${a.label} ${a.subtitle}'.toLowerCase(),
          icon: a.icon,
          shortcut: a.shortcut,
          onSelect: a.onExecute,
        ),
      );
    }

    // Studios
    for (final t in widget.tools) {
      all.add(
        _PaletteEntry(
          group: _PaletteGroup.studios,
          title: t.title,
          subtitle: '${t.domain.name.toUpperCase()} · ${t.description}',
          searchText:
              '${t.id} ${t.title} ${t.shortTitle} ${t.domain.name} ${t.description}'
                  .toLowerCase(),
          icon: Icons.open_in_new,
          onSelect: () => widget.onOpenTool(t),
        ),
      );
    }

    // Saved portfolios
    for (final p in _pf.portfolios) {
      final tickerSummary = p.holdings
          .map((h) => '${h.ticker} ${h.weightPct.round()}%')
          .join(', ');
      all.add(
        _PaletteEntry(
          group: _PaletteGroup.portfolios,
          title: p.name,
          subtitle: 'Portfolio · $tickerSummary',
          searchText: '${p.name} $tickerSummary ${p.benchmarkTicker}'.toLowerCase(),
          icon: Icons.pie_chart_outline,
          onSelect: () {
            if (p.holdings.isNotEmpty) {
              _ws.setBasePortfolioId(p.id);
              _ws.setActiveTickers(
                [for (final h in p.holdings) h.ticker],
                weightsPct: {for (final h in p.holdings) h.ticker: h.weightPct},
                preserveBasePortfolio: true,
              );
              _ws.setBenchmarkTicker(p.benchmarkTicker);
            }
            final target = widget.tools
                .where((t) => t.id == 'portfolio-backtest')
                .firstOrNull;
            if (target != null) widget.onOpenTool(target);
          },
        ),
      );
    }

    // Active tickers
    for (final ticker in _ws.activeTickers) {
      all.add(
        _PaletteEntry(
          group: _PaletteGroup.tickers,
          title: ticker,
          subtitle: 'Active workspace ticker · focus in Factor Lab',
          searchText: 'ticker $ticker'.toLowerCase(),
          icon: Icons.show_chart,
          onSelect: () {
            _ws.setFocusTicker(ticker);
            final target = widget.tools
                .where((t) => t.id == 'factor-lab')
                .firstOrNull;
            if (target != null) widget.onOpenTool(target);
          },
        ),
      );
    }

    if (q.isEmpty) return all;
    return all.where((e) => e.searchText.contains(q)).toList();
  }

  void _activate(_PaletteEntry entry) {
    Navigator.of(context).pop();
    entry.onSelect();
  }

  String _groupLabel(_PaletteGroup g) => switch (g) {
        _PaletteGroup.actions => 'Quick Action',
        _PaletteGroup.studios => 'Studio',
        _PaletteGroup.portfolios => 'Portfolio',
        _PaletteGroup.tickers => 'Ticker',
      };

  @override
  Widget build(BuildContext context) {
    final entries = _buildEntries(_queryCtrl.text);
    final safeIdx =
        entries.isEmpty ? 0 : _selectedIndex.clamp(0, entries.length - 1);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () {
          if (entries.isEmpty) return;
          setState(() => _selectedIndex = (safeIdx + 1) % entries.length);
        },
        const SingleActivator(LogicalKeyboardKey.arrowUp): () {
          if (entries.isEmpty) return;
          setState(
            () => _selectedIndex =
                (safeIdx - 1 + entries.length) % entries.length,
          );
        },
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
      },
      child: Dialog(
        backgroundColor: AppColors.surface,
        alignment: const Alignment(0, -0.5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppColors.border, width: 1.5),
        ),
        child: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                child: TextField(
                  controller: _queryCtrl,
                  focusNode: _inputFocus,
                  autofocus: true,
                  onChanged: (_) => setState(() => _selectedIndex = 0),
                  onSubmitted: (_) {
                    if (entries.isNotEmpty) _activate(entries[safeIdx]);
                  },
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.textPrimary,
                  ),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search, size: 19),
                    hintText:
                        'Search studios, saved portfolios, tickers, or actions...',
                    border: InputBorder.none,
                    isDense: true,
                  ),
                ),
              ),
              const Divider(height: 1, color: AppColors.border),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: entries.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'No matching studios, portfolios, tickers, or actions.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        itemCount: entries.length,
                        itemBuilder: (_, i) {
                          final e = entries[i];
                          final selected = i == safeIdx;
                          return InkWell(
                            onTap: () => _activate(e),
                            onHover: (h) {
                              if (h && _selectedIndex != i) {
                                setState(() => _selectedIndex = i);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              color: selected
                                  ? AppColors.accent.withValues(alpha: 0.14)
                                  : Colors.transparent,
                              child: Row(
                                children: [
                                  Icon(
                                    e.icon,
                                    size: 16,
                                    color: selected
                                        ? AppColors.accent
                                        : AppColors.textSecondary,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          e.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.textPrimary,
                                          ),
                                        ),
                                        Text(
                                          e.subtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.surfaceElevated,
                                      borderRadius: BorderRadius.circular(4),
                                      border:
                                          Border.all(color: AppColors.border),
                                    ),
                                    child: Text(
                                      e.shortcut ?? _groupLabel(e.group),
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
              const Divider(height: 1, color: AppColors.border),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '↑/↓ Navigate · Enter Open · Esc Close',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    Text(
                      'Cmd/Ctrl+K',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

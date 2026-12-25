import 'package:material_ui/material_ui.dart';

import '../models/saved_portfolio.dart';
import '../services/market_db_loader_stub.dart'
    if (dart.library.io) '../services/market_db_loader_io.dart'
    as market_db;
import '../services/portfolio_store.dart';
import '../services/ticker_universe_store.dart';
import '../theme/app_theme.dart';

/// Opens the centered dual-panel ticker picker dialog:
/// - Left panel: search & multi-select individual tickers
/// - Right panel: load a saved portfolio in one click
Future<void> showTickerPickerDialog(
  BuildContext context, {
  required List<String> activeTickers,
  List<({String ticker, String name})> availableTickers = const [],
  required ValueChanged<String> onLoadTickers,
  ValueChanged<SavedPortfolio>? onLoadPortfolio,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => TickerPickerDialog(
      activeTickers: activeTickers,
      availableTickers: availableTickers,
      onLoadTickers: onLoadTickers,
      onLoadPortfolio: onLoadPortfolio,
    ),
  );
}

class TickerPickerDialog extends StatefulWidget {
  final List<String> activeTickers;
  final List<({String ticker, String name})> availableTickers;
  final ValueChanged<String> onLoadTickers;
  final ValueChanged<SavedPortfolio>? onLoadPortfolio;

  const TickerPickerDialog({
    super.key,
    required this.activeTickers,
    this.availableTickers = const [],
    required this.onLoadTickers,
    this.onLoadPortfolio,
  });

  @override
  State<TickerPickerDialog> createState() => _TickerPickerDialogState();
}

class _TickerPickerDialogState extends State<TickerPickerDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  final Set<String> _selected = <String>{};
  final Set<String> _recentlyAdded = <String>{};
  List<({String ticker, String name})> _results = const [];
  List<String> _dbTickers = const [];

  @override
  void initState() {
    super.initState();
    _results = _search('');
    PortfolioStore.instance.ensureLoaded();
    _loadDbTickers();
  }

  Future<void> _loadDbTickers() async {
    final syms = await market_db.listMarketDbTickers();
    if (!mounted) return;
    setState(() {
      _dbTickers = syms;
      _results = _search(_lastToken(_searchCtrl.text));
    });
  }

  String _lastToken(String raw) {
    final tokens = raw.trim().split(RegExp(r'[,\s]+'));
    return tokens.isNotEmpty ? tokens.last : '';
  }

  List<({String ticker, String name})> _search(String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    final map = <String, String>{};
    for (final item in widget.availableTickers) {
      map[item.ticker.toUpperCase()] = item.name;
    }
    for (final f in TickerUniverseStore.instance.importedFunds) {
      map.putIfAbsent(f.ticker.toUpperCase(), () => f.name);
    }
    for (final sym in TickerUniverseStore.instance.searchIndexedTickers(q)) {
      map.putIfAbsent(sym.toUpperCase(), () => '');
    }
    for (final sym in _dbTickers) {
      map.putIfAbsent(sym.toUpperCase(), () => '');
    }
    final list = map.entries
        .where((e) =>
            q.isEmpty ||
            e.key.toLowerCase().contains(q) ||
            e.value.toLowerCase().contains(q))
        .map((e) => (ticker: e.key, name: e.value))
        .toList()
      ..sort((a, b) => a.ticker.compareTo(b.ticker));
    return list.length > 100 ? list.sublist(0, 100) : list;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String raw) {
    final trimmed = raw.trim();
    final tokens = trimmed.split(RegExp(r'[,\s]+'));
    final query = tokens.isNotEmpty ? tokens.last : '';
    setState(() {
      _results = _search(query);
    });
  }

  void _addSelected() {
    final raw = _searchCtrl.text.trim();
    final staged = <String>{
      ..._selected,
      if (_selected.isEmpty && raw.isNotEmpty)
        ...raw
            .toUpperCase()
            .split(RegExp(r'[,\s]+'))
            .where((t) => t.isNotEmpty),
    };
    if (staged.isEmpty) return;
    widget.onLoadTickers(staged.join(' '));
    setState(() {
      _recentlyAdded.addAll(staged.map((s) => s.toUpperCase()));
      _selected.clear();
      _searchCtrl.clear();
      _results = _search('');
    });
  }

  void _loadPortfolio(SavedPortfolio portfolio) {
    if (widget.onLoadPortfolio != null) {
      widget.onLoadPortfolio!(portfolio);
    } else {
      final tickers = portfolio.holdings.map((h) => h.ticker).join(' ');
      if (tickers.isNotEmpty) {
        widget.onLoadTickers(tickers);
      }
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final activeSet = {
      ...widget.activeTickers.map((t) => t.toUpperCase()),
      ..._recentlyAdded,
    };
    final indexed = TickerUniverseStore.instance.indexedCount;

    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780, maxHeight: 540),
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 10),
              child: Row(
                children: [
                  const Icon(
                    Icons.manage_search,
                    size: 18,
                    color: AppColors.accent,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Select Tickers or Load Portfolio',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppColors.border),
            // Dual-panel body
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final left = _buildTickerPanel(activeSet, indexed);
                  final right = _buildPortfolioPanel();
                  if (constraints.maxWidth >= 560) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 6, child: left),
                        const VerticalDivider(
                          width: 1,
                          color: AppColors.border,
                        ),
                        Expanded(flex: 5, child: right),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      Expanded(child: left),
                      const Divider(height: 1, color: AppColors.border),
                      Expanded(child: right),
                    ],
                  );
                },
              ),
            ),
            const Divider(height: 1, color: AppColors.border),
            // Footer
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Text(
                    _selected.isEmpty
                        ? 'Check tickers on the left or pick a portfolio on the right.'
                        : '${_selected.length} ticker(s) selected',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed:
                        (_selected.isEmpty && _searchCtrl.text.trim().isEmpty)
                            ? null
                            : _addSelected,
                    child: Text(
                      _selected.isEmpty
                          ? 'Add Typed'
                          : 'Add ${_selected.length} Ticker(s)',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTickerPanel(Set<String> activeSet, int indexed) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Ticker Search',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const Spacer(),
              if (indexed > 0)
                Text(
                  '$indexed indexed',
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: AppColors.positive,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _searchCtrl,
            autofocus: true,
            style: const TextStyle(fontSize: 12),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 16),
              hintText: 'Type ticker(s) e.g. VTI, QQQ, BND...',
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 8,
              ),
              suffixIcon: _searchCtrl.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear, size: 15),
                      onPressed: () {
                        _searchCtrl.clear();
                        _onSearchChanged('');
                      },
                    ),
            ),
            onChanged: _onSearchChanged,
            onSubmitted: (_) => _addSelected(),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _results.isEmpty
                ? const Center(
                    child: Text(
                      'No matching indexed tickers.\nPress Enter or click Add Typed to load directly.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  )
                : ListView.builder(
                    itemCount: _results.length,
                    itemBuilder: (context, i) {
                      final entry = _results[i];
                      final sym = entry.ticker;
                      final isChecked = _selected.contains(sym);
                      final isActive = activeSet.contains(sym.toUpperCase());
                      return CheckboxListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                        ),
                        value: isChecked,
                        onChanged: (val) {
                          setState(() {
                            if (val == true) {
                              _selected.add(sym);
                            } else {
                              _selected.remove(sym);
                            }
                          });
                        },
                        title: Row(
                          children: [
                            Text(
                              sym,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            if (entry.name.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  entry.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                            if (isActive) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.positive.withValues(
                                    alpha: 0.14,
                                  ),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'Active',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    color: AppColors.positive,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildPortfolioPanel() {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Saved Portfolios',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListenableBuilder(
              listenable: PortfolioStore.instance,
              builder: (context, _) {
                final portfolios = PortfolioStore.instance.portfolios;
                if (portfolios.isEmpty) {
                  return const Center(
                    child: Text(
                      'No saved portfolios yet.\nUse Save Portfolio from the menu to create one.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  );
                }
                return ListView.separated(
                  itemCount: portfolios.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (context, i) {
                    final pf = portfolios[i];
                    final preview = pf.holdings
                        .take(5)
                        .map((h) => h.ticker)
                        .join(', ');
                    return InkWell(
                      onTap: () => _loadPortfolio(pf),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    pf.name,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${pf.holdings.length} holdings',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                            if (preview.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                preview,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: AppColors.accent,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

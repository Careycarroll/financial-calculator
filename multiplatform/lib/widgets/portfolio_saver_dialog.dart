import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../models/saved_portfolio.dart';
import '../services/portfolio_store.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';

/// Opens the Portfolio Saver, Editor & Loader dialog directly from launchers
/// such as the Home Getting Started card.
Future<void> showPortfolioManagerDialog(
  BuildContext context, {
  List<PortfolioHolding> currentHoldings = const [],
  String currentBenchmark = 'VOO',
  ValueChanged<SavedPortfolio>? onLoadPortfolio,
}) async {
  try {
    await PortfolioStore.instance.ensureLoaded();
  } catch (_) {}
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _PortfolioManagerDialog(
      currentHoldings: currentHoldings,
      currentBenchmark: currentBenchmark,
      onLoadPortfolio: onLoadPortfolio,
    ),
  );
}

/// Reusable header button that opens the Portfolio Saver, Editor & Loader dialog.
class PortfolioPickerButton extends StatelessWidget {
  final List<PortfolioHolding> Function() currentHoldings;
  final String Function()? currentBenchmark;
  final ValueChanged<SavedPortfolio>? onLoadPortfolio;
  final String label;

  const PortfolioPickerButton({
    super.key,
    required this.currentHoldings,
    this.currentBenchmark,
    this.onLoadPortfolio,
    this.label = 'Portfolios',
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: const Size(0, 28),
      ),
      onPressed: () async {
        try {
          await PortfolioStore.instance.ensureLoaded();
        } catch (_) {}
        if (!context.mounted) return;
        await showDialog<void>(
          context: context,
          builder: (_) => _PortfolioManagerDialog(
            currentHoldings: currentHoldings(),
            currentBenchmark: currentBenchmark?.call() ?? 'VOO',
            onLoadPortfolio: onLoadPortfolio,
          ),
        );
      },
      icon: const Icon(Icons.bookmarks_outlined, size: 14),
      label: Text(label, style: const TextStyle(fontSize: 11)),
    );
  }
}

class _EditableHoldingRow {
  final TextEditingController tickerCtrl;
  final TextEditingController weightCtrl;

  _EditableHoldingRow({required String ticker, required double weightPct})
    : tickerCtrl = TextEditingController(text: ticker),
      weightCtrl = TextEditingController(
        text: weightPct == weightPct.roundToDouble()
            ? weightPct.round().toString()
            : weightPct.toStringAsFixed(1),
      );

  void dispose() {
    tickerCtrl.dispose();
    weightCtrl.dispose();
  }
}

class _PortfolioManagerDialog extends StatefulWidget {
  final List<PortfolioHolding> currentHoldings;
  final String currentBenchmark;
  final ValueChanged<SavedPortfolio>? onLoadPortfolio;

  const _PortfolioManagerDialog({
    required this.currentHoldings,
    required this.currentBenchmark,
    this.onLoadPortfolio,
  });

  @override
  State<_PortfolioManagerDialog> createState() =>
      _PortfolioManagerDialogState();
}

class _PortfolioManagerDialogState extends State<_PortfolioManagerDialog> {
  final TextEditingController _quickNameCtrl = TextEditingController();
  final TextEditingController _importCtrl = TextEditingController();
  bool _showImport = false;
  String _status = '';

  // Editor state (null when in library view, non-null when creating/editing)
  bool _isEditing = false;
  String? _editingId;
  final TextEditingController _editNameCtrl = TextEditingController();
  final TextEditingController _editBenchCtrl = TextEditingController();
  final TextEditingController _editNotesCtrl = TextEditingController();
  final TextEditingController _bulkAddCtrl = TextEditingController();
  final List<_EditableHoldingRow> _editRows = [];

  @override
  void dispose() {
    _quickNameCtrl.dispose();
    _importCtrl.dispose();
    _editNameCtrl.dispose();
    _editBenchCtrl.dispose();
    _editNotesCtrl.dispose();
    _bulkAddCtrl.dispose();
    _clearEditRows();
    super.dispose();
  }

  void _clearEditRows() {
    for (final r in _editRows) {
      r.dispose();
    }
    _editRows.clear();
  }

  void _openEditor({SavedPortfolio? existing, bool seedFromCurrent = false}) {
    _clearEditRows();
    _editingId = existing?.id;
    _editNameCtrl.text = existing?.name ?? '';
    _editBenchCtrl.text = existing?.benchmarkTicker ?? widget.currentBenchmark;
    _editNotesCtrl.text = existing?.notes ?? '';
    _bulkAddCtrl.clear();

    final sourceHoldings =
        existing?.holdings ??
        (seedFromCurrent
            ? widget.currentHoldings
            : const [
                PortfolioHolding(ticker: 'VOO', weightPct: 60),
                PortfolioHolding(ticker: 'BND', weightPct: 40),
              ]);

    for (final h in sourceHoldings) {
      _editRows.add(
        _EditableHoldingRow(ticker: h.ticker, weightPct: h.weightPct),
      );
    }
    if (_editRows.isEmpty) {
      _editRows.add(_EditableHoldingRow(ticker: 'VOO', weightPct: 100));
    }

    setState(() {
      _isEditing = true;
      _status = '';
    });
  }

  void _addBulkTickersToEditor(String raw) {
    final tokens = raw
        .replaceAll('+', ' ')
        .split(RegExp(r'[,\s]+'))
        .map((s) => s.trim().toUpperCase())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    if (tokens.isEmpty) return;

    final existing = _editRows
        .map((r) => r.tickerCtrl.text.trim().toUpperCase())
        .toSet();
    setState(() {
      for (final t in tokens) {
        if (!existing.contains(t)) {
          _editRows.add(_EditableHoldingRow(ticker: t, weightPct: 0));
          existing.add(t);
        }
      }
      _bulkAddCtrl.clear();
    });
  }

  void _equalWeightEditor() {
    if (_editRows.isEmpty) return;
    final eq = 100.0 / _editRows.length;
    setState(() {
      for (final r in _editRows) {
        r.weightCtrl.text = eq.toStringAsFixed(1);
      }
    });
  }

  void _normalizeEditor() {
    final weights = _editRows
        .map((r) => double.tryParse(r.weightCtrl.text.trim()) ?? 0.0)
        .toList();
    final total = weights.fold<double>(0.0, (s, w) => s + w);
    if (total <= 0) {
      _equalWeightEditor();
      return;
    }
    setState(() {
      for (int i = 0; i < _editRows.length; i++) {
        _editRows[i].weightCtrl.text = ((weights[i] / total) * 100.0)
            .toStringAsFixed(1);
      }
    });
  }

  Future<void> _saveEditor() async {
    final holdings = <PortfolioHolding>[];
    for (final r in _editRows) {
      final ticker = r.tickerCtrl.text.trim().toUpperCase();
      if (ticker.isEmpty) continue;
      final weight = double.tryParse(r.weightCtrl.text.trim()) ?? 0.0;
      holdings.add(PortfolioHolding(ticker: ticker, weightPct: weight));
    }

    if (holdings.isEmpty) {
      setState(() => _status = 'Add at least one valid ticker.');
      return;
    }

    final saved = await PortfolioStore.instance.savePortfolio(
      id: _editingId,
      name: _editNameCtrl.text.trim().isEmpty
          ? 'Custom Portfolio'
          : _editNameCtrl.text.trim(),
      holdings: holdings,
      benchmarkTicker: _editBenchCtrl.text.trim().isEmpty
          ? 'VOO'
          : _editBenchCtrl.text.trim(),
      notes: _editNotesCtrl.text,
    );
    if (!mounted) return;
    setState(() {
      _isEditing = false;
      _status = 'Saved "${saved.name}" (${saved.holdings.length} holdings).';
    });
  }

  Future<void> _saveCurrentQuick() async {
    if (widget.currentHoldings.isEmpty) {
      setState(() => _status = 'No active holdings to save.');
      return;
    }
    final saved = await PortfolioStore.instance.savePortfolio(
      name: _quickNameCtrl.text.trim().isEmpty
          ? 'My Portfolio'
          : _quickNameCtrl.text.trim(),
      holdings: widget.currentHoldings,
      benchmarkTicker: widget.currentBenchmark,
    );
    if (!mounted) return;
    _quickNameCtrl.clear();
    setState(() => _status = 'Saved "${saved.name}" from current studio.');
  }

  Future<void> _copyJson() async {
    final jsonStr = PortfolioStore.instance.exportJson();
    await Clipboard.setData(ClipboardData(text: jsonStr));
    if (!mounted) return;
    setState(
      () => _status = 'Copied all saved portfolios as JSON to clipboard.',
    );
  }

  Future<void> _importJson() async {
    try {
      final count = await PortfolioStore.instance.importJson(_importCtrl.text);
      if (!mounted) return;
      _importCtrl.clear();
      setState(() {
        _showImport = false;
        _status = 'Imported $count portfolio(s).';
      });
    } catch (e) {
      setState(() => _status = 'Invalid JSON: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PortfolioStore.instance,
      builder: (context, _) {
        final portfolios = PortfolioStore.instance.portfolios;
        return AlertDialog(
          backgroundColor: AppColors.surface,
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _isEditing
                    ? (_editingId == null ? 'New Portfolio' : 'Edit Portfolio')
                    : 'Saved Portfolios',
              ),
              if (!_isEditing)
                Wrap(
                  spacing: 6,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () => _openEditor(),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('New'),
                    ),
                    TextButton.icon(
                      onPressed: _copyJson,
                      icon: const Icon(Icons.copy_all, size: 16),
                      label: const Text('JSON'),
                    ),
                    TextButton.icon(
                      onPressed: () =>
                          setState(() => _showImport = !_showImport),
                      icon: const Icon(Icons.upload_file, size: 16),
                      label: const Text('Import'),
                    ),
                  ],
                ),
            ],
          ),
          content: SizedBox(
            width: 580,
            child: SingleChildScrollView(
              child: _isEditing
                  ? _buildEditorBody()
                  : _buildLibraryBody(portfolios),
            ),
          ),
          actions: _isEditing
              ? [
                  TextButton(
                    onPressed: () => setState(() => _isEditing = false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton.icon(
                    onPressed: _saveEditor,
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: const Text('Save Portfolio'),
                  ),
                ]
              : [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                ],
        );
      },
    );
  }

  Widget _buildEditorBody() {
    final total = _editRows.fold<double>(
      0.0,
      (s, r) => s + (double.tryParse(r.weightCtrl.text.trim()) ?? 0.0),
    );
    final isBalanced = (total - 100.0).abs() < 0.2;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              flex: 2,
              child: TextField(
                controller: _editNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Portfolio Name',
                  hintText: 'e.g. Core SCV Tilt',
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _editBenchCtrl,
                decoration: const InputDecoration(
                  labelText: 'Benchmark',
                  hintText: 'VOO',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _editNotesCtrl,
          decoration: const InputDecoration(labelText: 'Notes (optional)'),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Holdings (${_editRows.length}) · Total: ${total.toStringAsFixed(1)}%',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: isBalanced ? AppColors.positive : AppColors.warning,
              ),
            ),
            Wrap(
              spacing: 6,
              children: [
                TextButton(
                  onPressed: _equalWeightEditor,
                  child: const Text('Equal Weight'),
                ),
                TextButton(
                  onPressed: _normalizeEditor,
                  child: const Text('Normalize 100%'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 6),
        for (int i = 0; i < _editRows.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _editRows[i].tickerCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Ticker (e.g. VOO)',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 110,
                  child: TextField(
                    controller: _editRows[i].weightCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textAlign: TextAlign.right,
                    decoration: const InputDecoration(suffixText: '%'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Remove holding',
                  icon: Icon(
                    Icons.close,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                  onPressed: () {
                    setState(() {
                      _editRows[i].dispose();
                      _editRows.removeAt(i);
                    });
                  },
                ),
              ],
            ),
          ),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: () => setState(() {
                _editRows.add(_EditableHoldingRow(ticker: '', weightPct: 0));
              }),
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Add Row'),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _bulkAddCtrl,
                decoration: const InputDecoration(
                  hintText: 'Or paste tickers (e.g. XLK XLI XLE)...',
                ),
                onSubmitted: _addBulkTickersToEditor,
              ),
            ),
            const SizedBox(width: 6),
            TextButton(
              onPressed: () => _addBulkTickersToEditor(_bulkAddCtrl.text),
              child: const Text('Add'),
            ),
          ],
        ),
        if (_status.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            _status,
            style: TextStyle(fontSize: 12, color: AppColors.negative),
          ),
        ],
      ],
    );
  }

  Widget _buildLibraryBody(List<SavedPortfolio> portfolios) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_showImport) ...[
          TextField(
            controller: _importCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              hintText: 'Paste exported portfolio JSON array...',
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _importJson,
              child: const Text('Import'),
            ),
          ),
          Divider(color: AppColors.border, height: 24),
        ],
        Text(
          'Quick Save Current Studio Holdings',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _quickNameCtrl,
                decoration: const InputDecoration(
                  hintText: 'Portfolio name...',
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: _saveCurrentQuick,
              icon: const Icon(Icons.save_outlined, size: 18),
              label: const Text('Save'),
            ),
          ],
        ),
        if (_status.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            _status,
            style: TextStyle(fontSize: 12, color: AppColors.accent),
          ),
        ],
        Divider(color: AppColors.border, height: 24),
        Text(
          'Saved Library (${portfolios.length})',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        if (portfolios.isEmpty)
          Text(
            'No saved portfolios yet.',
            style: TextStyle(color: AppColors.textSecondary),
          )
        else
          ...portfolios.map((p) {
            final summary = p.holdings
                .map((h) => '${h.ticker} ${h.weightPct.toStringAsFixed(0)}%')
                .join(' · ');
            final isBase = WorkspaceContext.instance.basePortfolioId == p.id;
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        p.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (isBase) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.warning.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Base',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: AppColors.warning,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                subtitle: Text(
                  p.notes.isNotEmpty ? '$summary\n${p.notes}' : summary,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                isThreeLine: p.notes.isNotEmpty,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: isBase
                          ? 'Base Startup Portfolio'
                          : 'Set as Base Startup Portfolio',
                      icon: Icon(
                        isBase ? Icons.star : Icons.star_border,
                        color: isBase
                            ? AppColors.warning
                            : AppColors.textSecondary,
                      ),
                      onPressed: () {
                        widget.onLoadPortfolio?.call(p);
                        WorkspaceContext.instance.setBasePortfolioId(p.id);
                        Navigator.of(context).pop();
                      },
                    ),
                    FilledButton.tonal(
                      onPressed: widget.onLoadPortfolio == null
                          ? null
                          : () {
                              widget.onLoadPortfolio!(p);
                              Navigator.of(context).pop();
                            },
                      child: const Text('Load'),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Edit portfolio',
                      icon: Icon(
                        Icons.edit_outlined,
                        color: AppColors.accent,
                      ),
                      onPressed: () => _openEditor(existing: p),
                    ),
                    IconButton(
                      tooltip: 'Delete',
                      icon: Icon(
                        Icons.delete_outline,
                        color: AppColors.negative,
                      ),
                      onPressed: () =>
                          PortfolioStore.instance.deletePortfolio(p.id),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}

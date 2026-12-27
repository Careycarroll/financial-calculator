import 'package:material_ui/material_ui.dart';

import '../../../../theme/app_theme.dart';
import '../../data/web_market_snapshot.dart';

/// Read-only Flutter Web prototype replacing the SQLite-only dead-end inside
/// `InvestmentDbStudioLauncher` (#290, Option A).
class WebMarketDbView extends StatefulWidget {
  final String title;

  const WebMarketDbView({super.key, required this.title});

  @override
  State<WebMarketDbView> createState() => _WebMarketDbViewState();
}

class _WebMarketDbViewState extends State<WebMarketDbView> {
  final WebMarketSnapshot _base = buildDefaultDemoWebMarketSnapshot();
  final List<WebTickerSeries> _uploads = [];
  String _search = '';

  WebMarketSnapshot get _snapshot => _base.mergeUploads(_uploads);

  Future<void> _showImportDialog() async {
    final symCtrl = TextEditingController(text: 'CUSTOM');
    final dataCtrl = TextEditingController();
    bool isJson = false;
    String? dlgErr;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Import CSV / JSON Series (Read-Only Session)'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('CSV (date,close)')),
                    ButtonSegment(value: true, label: Text('JSON Snapshot')),
                  ],
                  selected: {isJson},
                  onSelectionChanged: (s) =>
                      setDlg(() => isJson = s.first),
                ),
                const SizedBox(height: 10),
                if (!isJson)
                  TextField(
                    controller: symCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Ticker Symbol',
                      isDense: true,
                    ),
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: dataCtrl,
                  maxLines: 7,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    hintText: isJson
                        ? '[{"symbol":"AAPL","points":[{"date":"2026-10","close":228}]}]'
                        : '2026-09-30,224.50\n2026-10-31,231.10\n2026-11-30,236.80',
                    errorText: dlgErr,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                try {
                  if (isJson) {
                    final parsed = parseWebMarketSnapshotJson(dataCtrl.text);
                    setState(() => _uploads.addAll(parsed));
                  } else {
                    final parsed = parseWebPriceCsv(
                      symbol: symCtrl.text,
                      csvText: dataCtrl.text,
                    );
                    setState(() => _uploads.add(parsed));
                  }
                  Navigator.pop(ctx, true);
                } catch (e) {
                  setDlg(() => dlgErr = '$e');
                }
              },
              child: const Text('Import'),
            ),
          ],
        ),
      ),
    );
    symCtrl.dispose();
    dataCtrl.dispose();
    if (ok == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          content: Text('Loaded uploaded series into read-only Web session.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final snap = _snapshot;
    final q = _search.trim().toUpperCase();
    final filtered = snap.tickers
        .where((t) => q.isEmpty || t.symbol.contains(q) || t.name.toUpperCase().contains(q))
        .toList();

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated,
              border: Border.all(color: AppColors.accent.withValues(alpha: 0.45)),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Read-Only Web Mode (${snap.snapshotLabel})',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'As of ${snap.asOfDate} · Zero WASM bloat. Use desktop/mobile builds for full SQLite sync.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _showImportDialog,
                      icon: const Icon(Icons.upload_file, size: 16),
                      label: const Text('Upload CSV / JSON'),
                    ),
                    if (_uploads.isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: () => setState(_uploads.clear),
                        icon: const Icon(Icons.clear_all, size: 16),
                        label: Text('Clear Uploads (${_uploads.length})'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Market Tickers (Demo + Uploaded)',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ),
              SizedBox(
                width: 220,
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Filter ticker…',
                    prefixIcon: Icon(Icons.search, size: 16),
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _search = v),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Card(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowHeight: 34,
                dataRowMinHeight: 34,
                dataRowMaxHeight: 42,
                columns: const [
                  DataColumn(label: Text('Ticker')),
                  DataColumn(label: Text('Name')),
                  DataColumn(label: Text('Class')),
                  DataColumn(label: Text('Close'), numeric: true),
                  DataColumn(label: Text('1-Period %'), numeric: true),
                  DataColumn(label: Text('Span %'), numeric: true),
                  DataColumn(label: Text('Range')),
                  DataColumn(label: Text('Source')),
                ],
                rows: [
                  for (final t in filtered)
                    DataRow(
                      cells: [
                        DataCell(Text(t.symbol, style: const TextStyle(fontWeight: FontWeight.w700))),
                        DataCell(Text(t.name)),
                        DataCell(Text(t.assetClass)),
                        DataCell(Text('\$${t.latestClose.toStringAsFixed(2)}')),
                        DataCell(
                          Text(
                            '${t.periodChangePct >= 0 ? '+' : ''}${t.periodChangePct.toStringAsFixed(2)}%',
                            style: TextStyle(
                              color: t.periodChangePct >= 0
                                  ? AppColors.positive
                                  : AppColors.negative,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            '${t.totalChangePct >= 0 ? '+' : ''}${t.totalChangePct.toStringAsFixed(2)}%',
                          ),
                        ),
                        DataCell(Text(t.dateSpan)),
                        DataCell(Text(t.source)),
                      ],
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'FRED Macro Snapshot',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final f in snap.fredSeries)
                SizedBox(
                  width: 220,
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            f.seriesId,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.accent,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            f.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${f.latestValue.toStringAsFixed(f.units == '%' ? 2 : 3)} ${f.units}',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Δ ${f.delta >= 0 ? '+' : ''}${f.delta.toStringAsFixed(f.units == '%' ? 2 : 3)} · ${f.asOfDate}',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

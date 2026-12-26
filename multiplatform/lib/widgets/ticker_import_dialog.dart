import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../engine/csv_ticker_parser.dart';
import '../models/series_provenance.dart';
import '../features/investment_db/investment_db_studio_launcher.dart';
import '../services/diagnostics_log.dart';
import '../services/ticker_universe_store.dart';
import '../theme/app_theme.dart';

/// Reusable button & dialog for pointing to a local ticker folder (macOS/desktop)
/// or importing CSV / TSV / Stooq price & return data with Excel-style column mapping.
class TickerImportButton extends StatelessWidget {
  final VoidCallback? onImported;

  const TickerImportButton({super.key, this.onImported});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: const Size(0, 28),
      ),
      onPressed: () async {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const MarketDbSetupHost(),
          ),
        );
        onImported?.call();
      },
      icon: const Icon(Icons.storage_outlined, size: 14),
      label: const Text('Market DB', style: TextStyle(fontSize: 11)),
    );
  }
}

class _TickerImportDialog extends StatefulWidget {
  final VoidCallback? onImported;

  const _TickerImportDialog() : onImported = null;

  @override
  State<_TickerImportDialog> createState() => _TickerImportDialogState();
}

class _TickerImportDialogState extends State<_TickerImportDialog> {
  final TextEditingController _folderCtrl = TextEditingController(
    text:
        TickerUniverseStore.instance.folderPath ??
        '/Users/careycarroll/Github Projects/financial-calculator/data',
  );
  final TextEditingController _tickerCtrl = TextEditingController();
  final TextEditingController _csvCtrl = TextEditingController();

  bool _scanning = false;
  String _status = '';
  bool _isError = false;

  CsvTableInspection? _inspection;
  int _dateCol = 0;
  int _valueCol = 1;
  CsvValueKind _valueKind = CsvValueKind.price;
  PriceAdjustmentType _adjustmentType = PriceAdjustmentType.unknown;

  static const _csvTemplate =
      'Date,Adj Close\n2024-01-02,100.00\n2024-02-01,103.50\n2024-03-01,106.20';

  @override
  void dispose() {
    _folderCtrl.dispose();
    _tickerCtrl.dispose();
    _csvCtrl.dispose();
    super.dispose();
  }

  Future<void> _browseFolder() async {
    try {
      final selectedPath = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'Select Local Ticker Data Folder',
      );
      if (selectedPath == null || selectedPath.trim().isEmpty) return;
      _folderCtrl.text = selectedPath;
      await _scanFolder();
    } catch (e) {
      DiagnosticsLog.instance.log(
        'TickerImport',
        'Folder picker error: $e',
        isError: true,
      );
      if (!mounted) return;
      setState(() {
        _isError = true;
        _status = 'Folder picker error: $e';
      });
    }
  }

  Future<void> _pickFiles() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        withData: true,
        type: FileType.custom,
        allowedExtensions: ['csv', 'txt'],
      );
      if (result == null || result.files.isEmpty) return;

      int imported = 0;
      final failed = <String>[];
      for (final file in result.files) {
        final bytes = file.bytes;
        if (bytes == null) {
          failed.add(file.name);
          continue;
        }
        try {
          final text = utf8.decode(bytes, allowMalformed: true);
          TickerUniverseStore.instance.importCsvText(text, filename: file.name);
          imported++;
        } catch (_) {
          failed.add(file.name);
        }
      }
      if (!mounted) return;
      setState(() {
        _isError = imported == 0;
        _status =
            'Imported $imported file(s)'
            '${failed.isNotEmpty ? ' · Skipped: ${failed.join(', ')}' : ''}';
      });
      if (imported > 0) widget.onImported?.call();
    } catch (e) {
      DiagnosticsLog.instance.log(
        'TickerImport',
        'File picker error: $e',
        isError: true,
      );
      if (!mounted) return;
      setState(() {
        _isError = true;
        _status = 'File picker error: $e';
      });
    }
  }

  Future<void> _scanFolder() async {
    setState(() {
      _scanning = true;
      _status = '';
      _isError = false;
    });
    try {
      final count = await TickerUniverseStore.instance.indexFolder(
        _folderCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _status =
            'Indexed $count ticker file(s). Type any ticker in the search bar to load it.';
      });
      widget.onImported?.call();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _isError = true;
        _status = e.toString();
      });
    }
  }

  void _onCsvChanged(String text) {
    if (text.trim().isEmpty) {
      setState(() => _inspection = null);
      return;
    }
    try {
      final info = inspectCsvTable(text);
      setState(() {
        _inspection = info;
        _dateCol = info.dateColIndex;
        _valueCol = info.valueColIndex;
        _valueKind = info.valueKind;
        _isError = false;
      });
    } catch (_) {
      setState(() => _inspection = null);
    }
  }

  Future<void> _copyTemplate() async {
    await Clipboard.setData(const ClipboardData(text: _csvTemplate));
    if (!mounted) return;
    setState(() {
      _isError = false;
      _status = 'Copied CSV template (Date,Adj Close) to clipboard.';
    });
  }

  void _importMapped() {
    try {
      final sym = _tickerCtrl.text.trim();
      final fund = TickerUniverseStore.instance.importMappedTable(
        text: _csvCtrl.text,
        dateColIndex: _dateCol,
        valueColIndex: _valueCol,
        valueKind: _valueKind,
        adjustmentType: _adjustmentType,
        filename: sym.isNotEmpty ? '$sym.csv' : 'custom.csv',
        tickerOverride: sym.isNotEmpty ? sym : null,
      );
      _csvCtrl.clear();
      _tickerCtrl.clear();
      setState(() {
        _inspection = null;
        _adjustmentType = PriceAdjustmentType.unknown;
        _isError = false;
        _status =
            'Imported ${fund.ticker} (${fund.returns.length} monthly return points).';
      });
      widget.onImported?.call();
    } catch (e) {
      setState(() {
        _isError = true;
        _status = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = TickerUniverseStore.instance;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        return AlertDialog(
          backgroundColor: AppColors.surface,
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Local Ticker Data & Table Mapper'),
              TextButton.icon(
                onPressed: _copyTemplate,
                icon: const Icon(Icons.content_copy, size: 16),
                label: const Text('Copy CSV Template'),
              ),
            ],
          ),
          content: SizedBox(
            width: 680,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '1. Local Files & Folder Import',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    store.supportsFolderScan
                        ? 'Browse to a folder of Stooq (.us.txt) or Yahoo (.csv) files to index by filename, or pick individual files.'
                        : 'Running in Web browser — pick one or more .csv / .txt files from your computer, or paste rows below.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (store.supportsFolderScan) ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _folderCtrl,
                            decoration: const InputDecoration(
                              hintText: '/path/to/data',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: !_scanning ? _browseFolder : null,
                          icon: const Icon(Icons.folder_open, size: 18),
                          label: const Text('Browse Folder'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: !_scanning ? _scanFolder : null,
                          icon: _scanning
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.search, size: 18),
                          label: const Text('Scan'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  FilledButton.tonalIcon(
                    onPressed: _pickFiles,
                    icon: const Icon(Icons.file_upload_outlined, size: 18),
                    label: Text(
                      store.supportsFolderScan
                          ? 'Pick .csv / .txt Files'
                          : 'Browse & Pick .csv / .txt Files',
                    ),
                  ),
                  if (store.indexedCount > 0) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Active index: ${store.indexedCount} tickers in ${store.folderPath}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.positive,
                      ),
                    ),
                  ],
                  const Divider(color: AppColors.border, height: 24),
                  const Text(
                    '2. Paste Excel / CSV / TSV / Stooq Data & Map Columns',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _tickerCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Ticker Symbol',
                      hintText: 'e.g. XLK',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _csvCtrl,
                    maxLines: 4,
                    onChanged: _onCsvChanged,
                    decoration: const InputDecoration(
                      hintText: 'Paste comma, tab (Excel/Sheets), or semicolon-delimited rows with headers...',
                    ),
                  ),
                  if (_inspection != null) ...[
                    const SizedBox(height: 12),
                    _buildMapperPreview(_inspection!),
                  ],
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonal(
                      onPressed: _inspection != null ? _importMapped : null,
                      child: const Text('Transform & Import Ticker'),
                    ),
                  ),
                  if (_status.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      _status,
                      style: TextStyle(
                        fontSize: 12,
                        color: _isError ? AppColors.negative : AppColors.accent,
                      ),
                    ),
                  ],
                  if (store.importedFunds.isNotEmpty) ...[
                    const Divider(color: AppColors.border, height: 24),
                    Text(
                      'Loaded Custom / Local Tickers (${store.importedFunds.length})',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: store.importedFunds
                          .map(
                            (f) => Chip(
                              label: Text('${f.ticker} (${f.returns.length}M)'),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            if (store.indexedCount > 0 || store.importedFunds.isNotEmpty)
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Done — Search Tickers'),
              )
            else
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
          ],
        );
      },
    );
  }

  Widget _buildMapperPreview(CsvTableInspection info) {
    final headers = info.headers;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _dropdownCol(
                label: 'Date Column',
                value: _dateCol.clamp(0, headers.length - 1),
                headers: headers,
                onChanged: (v) => setState(() => _dateCol = v),
              ),
              _dropdownCol(
                label: 'Value Column',
                value: _valueCol.clamp(0, headers.length - 1),
                headers: headers,
                onChanged: (v) => setState(() => _valueCol = v),
              ),
              DropdownButton<CsvValueKind>(
                value: _valueKind,
                dropdownColor: AppColors.surfaceElevated,
                items: const [
                  DropdownMenuItem(
                    value: CsvValueKind.price,
                    child: Text('Price (Adj Close / Close)'),
                  ),
                  DropdownMenuItem(
                    value: CsvValueKind.returnDecimal,
                    child: Text('Return (Decimal 0.025)'),
                  ),
                  DropdownMenuItem(
                    value: CsvValueKind.returnPercent,
                    child: Text('Return (Percent 2.5%)'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _valueKind = v);
                },
              ),
              DropdownButton<PriceAdjustmentType>(
                value: _adjustmentType,
                dropdownColor: AppColors.surfaceElevated,
                items: const [
                  DropdownMenuItem(
                    value: PriceAdjustmentType.unknown,
                    child: Text('Adjustment: Unknown'),
                  ),
                  DropdownMenuItem(
                    value: PriceAdjustmentType.totalReturnAdj,
                    child: Text('Total Return (Div + Split)'),
                  ),
                  DropdownMenuItem(
                    value: PriceAdjustmentType.splitOnly,
                    child: Text('Split-Adjusted Only'),
                  ),
                  DropdownMenuItem(
                    value: PriceAdjustmentType.priceOnly,
                    child: Text('Price Only (Unadjusted)'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _adjustmentType = v);
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowHeight: 32,
              dataRowMinHeight: 30,
              dataRowMaxHeight: 34,
              columns: [
                for (int c = 0; c < headers.length; c++)
                  DataColumn(
                    label: Text(
                      c == _dateCol
                          ? '${headers[c]} [Date]'
                          : (c == _valueCol
                                ? '${headers[c]} [Value]'
                                : headers[c]),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: (c == _dateCol || c == _valueCol)
                            ? AppColors.accent
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
              ],
              rows: info.previewRows.map((row) {
                return DataRow(
                  cells: [
                    for (int c = 0; c < headers.length; c++)
                      DataCell(
                        Text(
                          c < row.length ? row[c] : '',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dropdownCol({
    required String label,
    required int value,
    required List<String> headers,
    required ValueChanged<int> onChanged,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label: ',
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        DropdownButton<int>(
          value: value,
          dropdownColor: AppColors.surfaceElevated,
          items: [
            for (int i = 0; i < headers.length; i++)
              DropdownMenuItem(
                value: i,
                child: Text(headers[i], style: const TextStyle(fontSize: 13)),
              ),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ],
    );
  }
}

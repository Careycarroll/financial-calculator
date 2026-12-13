import 'package:flutter/material.dart';
import '../engine/factor_engine.dart';
import '../theme/app_theme.dart';
import '../widgets/factor_charts.dart';
import '../widgets/studio_templates.dart';

/// Interactive preview gallery for all reusable studio UI templates.
class TemplateGalleryScreen extends StatefulWidget {
  const TemplateGalleryScreen({super.key});

  @override
  State<TemplateGalleryScreen> createState() => _TemplateGalleryScreenState();
}

class _TemplateGalleryScreenState extends State<TemplateGalleryScreen> {
  final TextEditingController _bulkController = TextEditingController();
  String _bulkStatus = '';
  List<String> _active = ['VOO', 'QQQ', 'IJS'];
  String _focused = 'VOO';
  String _chartMode = 'Bars';

  static const _catalog = [
    ('VOO', 'Vanguard S&P 500 ETF'),
    ('QQQ', 'Invesco QQQ Trust'),
    ('IJS', 'iShares S&P Small-Cap 600 Value'),
    ('SCHD', 'Schwab U.S. Dividend Equity'),
    ('BND', 'Vanguard Total Bond Market'),
  ];

  static const _sampleLoadings = [
    FactorLoadingResult(
      key: 'mkt_rf',
      symbol: 'MKT-RF',
      name: 'Market Excess Return',
      colorHex: '#38bdf8',
      beta: 1.04,
      stdError: 0.03,
      tStat: 34.6,
      pVal: 0.0001,
      stars: '***',
    ),
    FactorLoadingResult(
      key: 'smb',
      symbol: 'SMB',
      name: 'Size (Small Minus Big)',
      colorHex: '#34d399',
      beta: 0.72,
      stdError: 0.05,
      tStat: 14.4,
      pVal: 0.0001,
      stars: '***',
    ),
    FactorLoadingResult(
      key: 'hml',
      symbol: 'HML',
      name: 'Value (High Minus Low)',
      colorHex: '#fbbf24',
      beta: 0.28,
      stdError: 0.06,
      tStat: 4.67,
      pVal: 0.0002,
      stars: '***',
    ),
    FactorLoadingResult(
      key: 'mom',
      symbol: 'MOM',
      name: 'Momentum',
      colorHex: '#06b6d4',
      beta: -0.14,
      stdError: 0.04,
      tStat: -3.50,
      pVal: 0.0012,
      stars: '**',
    ),
  ];

  @override
  void dispose() {
    _bulkController.dispose();
    super.dispose();
  }

  void _handleBulkLoad(String raw) {
    final tokens = raw
        .replaceAll('+', ' ')
        .split(RegExp(r'[,\s]+'))
        .map((s) => s.trim().toUpperCase())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    if (tokens.isEmpty) return;

    final known = _catalog.map((e) => e.$1).toSet();
    final valid = tokens.where(known.contains).toList();
    final unknown = tokens.where((t) => !known.contains(t)).toList();

    setState(() {
      if (valid.isNotEmpty) {
        _active = valid;
        _focused = valid.first;
        _bulkStatus = 'Preview loaded ${valid.length} ticker(s)'
            '${unknown.isNotEmpty ? ' · Unknown: ${unknown.join(', ')}' : ''}';
      } else {
        _bulkStatus = 'No matching sample tickers: ${unknown.join(', ')}';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return StudioScaffold(
      title: 'Template Gallery',
      subtitle: 'Live preview of reusable M3 studio templates (StudioScaffold, TickerUniverseBar, ScorecardGrid, ChartCard, AnalyticsTableCard)',
      headerActions: [
        OutlinedButton.icon(
          onPressed: () {
            setState(() {
              _active = ['VOO', 'QQQ', 'IJS'];
              _focused = 'VOO';
              _bulkController.clear();
              _bulkStatus = '';
              _chartMode = 'Bars';
            });
          },
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Reset Demo'),
        ),
      ],
      sidebar: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: TickerUniverseBar(
            label: '1. TickerUniverseBar',
            items: _catalog
                .map(
                  (e) => UniverseTickerItem(
                    ticker: e.$1,
                    name: e.$2,
                    isActive: _active.contains(e.$1),
                    isFocused: e.$1 == _focused,
                  ),
                )
                .toList(),
            onSelectTicker: (ticker) {
              setState(() {
                if (!_active.contains(ticker)) {
                  _active = [..._active, ticker];
                }
                _focused = ticker;
              });
            },
            bulkController: _bulkController,
            onLoadBulk: _handleBulkLoad,
            bulkStatus: _bulkStatus,
            hintText: 'Try: VOO QQQ SCHD',
          ),
        ),
      ),
      sections: [
        ScorecardGrid(
          metrics: [
            ScorecardMetric(
              title: '2. ScorecardGrid (Focus)',
              value: _focused,
              subtitle: 'Selected sample asset',
              valueColor: AppColors.accent,
            ),
            const ScorecardMetric(
              title: 'Annualized Alpha',
              value: '+2.45%*',
              subtitle: 't = 2.18 (p = 0.031)',
              valueColor: AppColors.positive,
            ),
            const ScorecardMetric(
              title: 'Model R²',
              value: '93.8%',
              subtitle: 'Adj R²: 93.4%',
            ),
            const ScorecardMetric(
              title: 'Max Drawdown',
              value: '-24.4%',
              subtitle: 'Sample downside metric',
              valueColor: AppColors.negative,
            ),
          ],
        ),
        ChartCard(
          title: '3. ChartCard (${_focused} Sample)',
          subtitle: 'Includes optional subtitle and mode/window toggles',
          trailing: Wrap(
            spacing: 6,
            children: ['Bars', 'Empty'].map((mode) {
              return ChoiceChip(
                label: Text(mode),
                selected: _chartMode == mode,
                onSelected: (_) => setState(() => _chartMode = mode),
              );
            }).toList(),
          ),
          child: FactorLoadingsChart(
            loadings: _chartMode == 'Bars' ? _sampleLoadings : const [],
          ),
        ),
        AnalyticsTableCard(
          title: '4. AnalyticsTableCard',
          trailing: const Chip(label: Text('Sample Data')),
          columns: const [
            DataColumn(label: Text('Factor')),
            DataColumn(label: Text('Beta (β)'), numeric: true),
            DataColumn(label: Text('Std Err'), numeric: true),
            DataColumn(label: Text('t-Stat'), numeric: true),
            DataColumn(label: Text('Sig')),
          ],
          rows: _sampleLoadings.map((l) {
            return DataRow(
              cells: [
                DataCell(Text(l.symbol, style: const TextStyle(fontWeight: FontWeight.w600))),
                DataCell(Text(l.beta.toStringAsFixed(2))),
                DataCell(Text(l.stdError.toStringAsFixed(2))),
                DataCell(Text(l.tStat.toStringAsFixed(2))),
                DataCell(Text(l.stars, style: const TextStyle(color: AppColors.warning))),
              ],
            );
          }).toList(),
        ),
      ],
    );
  }
}

import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../engine/factor_xray_engine.dart';
import '../theme/app_theme.dart';
import 'studio_templates.dart';

/// Curated **illustrative sample** top-holding profiles for popular ETFs (#278).
///
/// Local SQLite does not yet ingest live ETF constituent disclosures, so every
/// built-in profile carries an explicit `"Sample / Illustrative Holdings"`
/// provenance label and can be overridden via custom JSON/CSV paste.
const String kSampleHoldingsSource = 'Sample / Illustrative Holdings';

const Map<String, FundHoldingsProfile> kSampleEtfHoldingsProfiles = {
  'VOO': FundHoldingsProfile(
    fundTicker: 'VOO',
    asOfDate: 'Illustrative',
    source: kSampleHoldingsSource,
    holdings: [
      FundConstituent(ticker: 'AAPL', name: 'Apple Inc.', weight: 0.070, sector: 'Tech', assetClass: 'US Equity'),
      FundConstituent(ticker: 'MSFT', name: 'Microsoft Corp.', weight: 0.068, sector: 'Tech', assetClass: 'US Equity'),
      FundConstituent(ticker: 'NVDA', name: 'NVIDIA Corp.', weight: 0.062, sector: 'Tech', assetClass: 'US Equity'),
      FundConstituent(ticker: 'AMZN', name: 'Amazon.com Inc.', weight: 0.038, sector: 'Consumer', assetClass: 'US Equity'),
      FundConstituent(ticker: 'META', name: 'Meta Platforms', weight: 0.025, sector: 'Comm', assetClass: 'US Equity'),
      FundConstituent(ticker: 'GOOGL', name: 'Alphabet Class A', weight: 0.021, sector: 'Comm', assetClass: 'US Equity'),
      FundConstituent(ticker: 'BRK.B', name: 'Berkshire Hathaway', weight: 0.017, sector: 'Financials', assetClass: 'US Equity'),
      FundConstituent(ticker: 'LLY', name: 'Eli Lilly & Co.', weight: 0.016, sector: 'Health', assetClass: 'US Equity'),
      FundConstituent(ticker: 'AVGO', name: 'Broadcom Inc.', weight: 0.015, sector: 'Tech', assetClass: 'US Equity'),
      FundConstituent(ticker: 'JPM', name: 'JPMorgan Chase', weight: 0.014, sector: 'Financials', assetClass: 'US Equity'),
    ],
  ),
  'SPY': FundHoldingsProfile(
    fundTicker: 'SPY',
    asOfDate: 'Illustrative',
    source: kSampleHoldingsSource,
    holdings: [
      FundConstituent(ticker: 'AAPL', name: 'Apple Inc.', weight: 0.070, sector: 'Tech', assetClass: 'US Equity'),
      FundConstituent(ticker: 'MSFT', name: 'Microsoft Corp.', weight: 0.067, sector: 'Tech', assetClass: 'US Equity'),
      FundConstituent(ticker: 'NVDA', name: 'NVIDIA Corp.', weight: 0.061, sector: 'Tech', assetClass: 'US Equity'),
      FundConstituent(ticker: 'AMZN', name: 'Amazon.com Inc.', weight: 0.038, sector: 'Consumer', assetClass: 'US Equity'),
      FundConstituent(ticker: 'META', name: 'Meta Platforms', weight: 0.025, sector: 'Comm', assetClass: 'US Equity'),
      FundConstituent(ticker: 'GOOGL', name: 'Alphabet Class A', weight: 0.021, sector: 'Comm', assetClass: 'US Equity'),
      FundConstituent(ticker: 'BRK.B', name: 'Berkshire Hathaway', weight: 0.017, sector: 'Financials', assetClass: 'US Equity'),
      FundConstituent(ticker: 'LLY', name: 'Eli Lilly & Co.', weight: 0.016, sector: 'Health', assetClass: 'US Equity'),
      FundConstituent(ticker: 'AVGO', name: 'Broadcom Inc.', weight: 0.015, sector: 'Tech', assetClass: 'US Equity'),
      FundConstituent(ticker: 'JPM', name: 'JPMorgan Chase', weight: 0.014, sector: 'Financials', assetClass: 'US Equity'),
    ],
  ),
  'QQQ': FundHoldingsProfile(
    fundTicker: 'QQQ',
    asOfDate: 'Illustrative',
    source: kSampleHoldingsSource,
    holdings: [
      FundConstituent(ticker: 'AAPL', name: 'Apple Inc.', weight: 0.090, sector: 'Tech', assetClass: 'US Equity'),
      FundConstituent(ticker: 'MSFT', name: 'Microsoft Corp.', weight: 0.085, sector: 'Tech', assetClass: 'US Equity'),
      FundConstituent(ticker: 'NVDA', name: 'NVIDIA Corp.', weight: 0.080, sector: 'Tech', assetClass: 'US Equity'),
      FundConstituent(ticker: 'AMZN', name: 'Amazon.com Inc.', weight: 0.055, sector: 'Consumer', assetClass: 'US Equity'),
      FundConstituent(ticker: 'AVGO', name: 'Broadcom Inc.', weight: 0.048, sector: 'Tech', assetClass: 'US Equity'),
      FundConstituent(ticker: 'META', name: 'Meta Platforms', weight: 0.045, sector: 'Comm', assetClass: 'US Equity'),
      FundConstituent(ticker: 'COST', name: 'Costco Wholesale', weight: 0.028, sector: 'Consumer', assetClass: 'US Equity'),
      FundConstituent(ticker: 'GOOGL', name: 'Alphabet Class A', weight: 0.026, sector: 'Comm', assetClass: 'US Equity'),
      FundConstituent(ticker: 'TSLA', name: 'Tesla Inc.', weight: 0.025, sector: 'Consumer', assetClass: 'US Equity'),
    ],
  ),
  'VTI': FundHoldingsProfile(
    fundTicker: 'VTI',
    asOfDate: 'Illustrative',
    source: kSampleHoldingsSource,
    holdings: [
      FundConstituent(ticker: 'AAPL', name: 'Apple Inc.', weight: 0.060, sector: 'Tech', assetClass: 'US Equity'),
      FundConstituent(ticker: 'MSFT', name: 'Microsoft Corp.', weight: 0.058, sector: 'Tech', assetClass: 'US Equity'),
      FundConstituent(ticker: 'NVDA', name: 'NVIDIA Corp.', weight: 0.052, sector: 'Tech', assetClass: 'US Equity'),
      FundConstituent(ticker: 'AMZN', name: 'Amazon.com Inc.', weight: 0.032, sector: 'Consumer', assetClass: 'US Equity'),
      FundConstituent(ticker: 'META', name: 'Meta Platforms', weight: 0.021, sector: 'Comm', assetClass: 'US Equity'),
      FundConstituent(ticker: 'GOOGL', name: 'Alphabet Class A', weight: 0.018, sector: 'Comm', assetClass: 'US Equity'),
      FundConstituent(ticker: 'BRK.B', name: 'Berkshire Hathaway', weight: 0.015, sector: 'Financials', assetClass: 'US Equity'),
      FundConstituent(ticker: 'AVGO', name: 'Broadcom Inc.', weight: 0.013, sector: 'Tech', assetClass: 'US Equity'),
    ],
  ),
  'SCHD': FundHoldingsProfile(
    fundTicker: 'SCHD',
    asOfDate: 'Illustrative',
    source: kSampleHoldingsSource,
    holdings: [
      FundConstituent(ticker: 'ABBV', name: 'AbbVie Inc.', weight: 0.045, sector: 'Health', assetClass: 'US Equity'),
      FundConstituent(ticker: 'HD', name: 'Home Depot', weight: 0.043, sector: 'Consumer', assetClass: 'US Equity'),
      FundConstituent(ticker: 'CSCO', name: 'Cisco Systems', weight: 0.041, sector: 'Tech', assetClass: 'US Equity'),
      FundConstituent(ticker: 'TXN', name: 'Texas Instruments', weight: 0.040, sector: 'Tech', assetClass: 'US Equity'),
      FundConstituent(ticker: 'PEP', name: 'PepsiCo Inc.', weight: 0.039, sector: 'Consumer', assetClass: 'US Equity'),
      FundConstituent(ticker: 'CVX', name: 'Chevron Corp.', weight: 0.038, sector: 'Energy', assetClass: 'US Equity'),
    ],
  ),
  'BND': FundHoldingsProfile(
    fundTicker: 'BND',
    asOfDate: 'Illustrative',
    source: kSampleHoldingsSource,
    holdings: [
      FundConstituent(
        ticker: 'UST_CORE',
        name: 'US Treasury Core Sleeve',
        weight: 0.48,
        sector: 'Government',
        assetClass: 'Fixed Income',
        modifiedDurationYears: 6.2,
      ),
      FundConstituent(
        ticker: 'MBS_CORE',
        name: 'Agency MBS Sleeve',
        weight: 0.25,
        sector: 'Securitized',
        assetClass: 'Fixed Income',
        modifiedDurationYears: 5.8,
      ),
      FundConstituent(
        ticker: 'IG_CORP',
        name: 'IG Corporate Sleeve',
        weight: 0.27,
        sector: 'Corporate',
        assetClass: 'Fixed Income',
        modifiedDurationYears: 6.8,
        creditSpreadBps: 95,
      ),
    ],
  ),
};

/// Parses custom holdings pasted as either JSON or CSV (`TICKER,WEIGHT[,SECTOR[,NAME]]`).
///
/// Weights > 1.0 are treated as percentages (e.g., `7.5` -> `0.075`).
FundHoldingsProfile parseCustomHoldingsInput(
  String raw, {
  required String fundTicker,
}) {
  final cleanFund = fundTicker.trim().toUpperCase();
  if (cleanFund.isEmpty) {
    throw const FormatException('Fund ticker is required.');
  }
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    throw const FormatException('Holdings input is empty.');
  }

  final items = <FundConstituent>[];
  if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
    final decoded = jsonDecode(trimmed);
    final list = decoded is List
        ? decoded
        : (decoded is Map && decoded['holdings'] is List
            ? decoded['holdings'] as List
            : throw const FormatException('JSON must be an array or {holdings: []}.'));
    for (final row in list) {
      if (row is! Map) continue;
      final t = (row['ticker'] ?? '').toString().trim().toUpperCase();
      final rawW = (row['weight'] as num?)?.toDouble();
      if (t.isEmpty || rawW == null || !rawW.isFinite || rawW < 0) continue;
      items.add(
        FundConstituent(
          ticker: t,
          name: (row['name'] ?? '').toString().trim(),
          weight: rawW > 1.0 ? rawW / 100.0 : rawW,
          sector: row['sector']?.toString(),
          assetClass: row['assetClass']?.toString(),
        ),
      );
    }
  } else {
    final lines = trimmed.split(RegExp(r'\r?\n'));
    for (final line in lines) {
      final cleanLine = line.trim();
      if (cleanLine.isEmpty) continue;
      final cols = cleanLine.split(',').map((c) => c.trim()).toList();
      if (cols.length < 2) continue;
      final t = cols[0].toUpperCase();
      if (t == 'TICKER' || t == 'SYMBOL') continue;
      final rawW = double.tryParse(cols[1].replaceAll('%', ''));
      if (rawW == null || !rawW.isFinite || rawW < 0) continue;
      items.add(
        FundConstituent(
          ticker: t,
          weight: rawW > 1.0 ? rawW / 100.0 : rawW,
          sector: cols.length >= 3 && cols[2].isNotEmpty ? cols[2] : null,
          name: cols.length >= 4 ? cols[3] : '',
        ),
      );
    }
  }

  if (items.isEmpty) {
    throw const FormatException(
      'No valid rows found. Use CSV (TICKER,WEIGHT_PCT[,SECTOR[,NAME]]) or JSON.',
    );
  }
  return FundHoldingsProfile(
    fundTicker: cleanFund,
    holdings: items,
    asOfDate: 'Custom',
    source: 'User Pasted Holdings',
  );
}

/// Visual factor beta bars, stats table, and variance decomposition (#278).
class FactorXrayExposureCard extends StatelessWidget {
  final FactorXrayResult result;

  const FactorXrayExposureCard({super.key, required this.result});

  String _fmtPct(double decimal) {
    if (!decimal.isFinite) return '—';
    return '${(decimal * 100).toStringAsFixed(1)}%';
  }

  @override
  Widget build(BuildContext context) {
    final maxAbsBeta = result.exposures
        .where((e) => e.availability == FactorAvailability.available && e.beta != null)
        .fold<double>(1.0, (m, e) => e.beta!.abs() > m ? e.beta!.abs() : m);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: const [
                Flexible(
                  child: Text(
                    'Multi-Factor Return X-Ray',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                  ),
                ),
                SizedBox(width: 6),
                InfoBubbleIcon(
                  title: 'Return-Based Factor X-Ray',
                  message:
                      'Regresses portfolio excess returns onto Fama-French / Carhart factors (plus Duration/Credit when available). '
                      'Missing factors are marked unavailable instead of filled with zeros.',
                  size: 14,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _statChip(
                  'Alpha (Ann.)',
                  '${_fmtPct(result.alphaAnnualized)}${result.alphaStars}',
                  result.alphaAnnualized >= 0
                      ? AppColors.positive
                      : AppColors.negative,
                ),
                _statChip('R²', _fmtPct(result.rSquared), AppColors.accent),
                _statChip(
                  'Factor Var Share',
                  _fmtPct(result.factorVarianceShare),
                  AppColors.textPrimary,
                ),
                _statChip(
                  'Idio. Vol (Ann.)',
                  _fmtPct(result.annualizedResidualStdErr),
                  AppColors.warning,
                ),
                _statChip(
                  'Window',
                  '${result.sampleMonths}M (${result.startDate} → ${result.endDate})',
                  AppColors.textSecondary,
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (final exp in result.exposures)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: exp.availability == FactorAvailability.unavailable
                    ? Row(
                        children: [
                          SizedBox(
                            width: 96,
                            child: Text(
                              '${exp.symbol} (${exp.name})',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textMuted,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              'Unavailable — ${exp.unavailableReason?.description ?? 'no series'}',
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 2,
                            children: [
                              Text(
                                '${exp.symbol} · ${exp.name}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                'β = ${exp.beta!.toStringAsFixed(2)}${exp.stars}  '
                                't = ${exp.tStat!.toStringAsFixed(2)}  '
                                'Var ${_fmtPct(exp.varianceShare ?? 0.0)}  '
                                '[${exp.tiltLabel}]',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: exp.isStatisticallySignificant
                                      ? AppColors.textPrimary
                                      : AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: Container(
                              height: 7,
                              width: double.infinity,
                              color: AppColors.surfaceElevated,
                              child: FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: (exp.beta!.abs() / maxAbsBeta)
                                    .clamp(0.0, 1.0),
                                child: Container(
                                  color: exp.beta! >= 0
                                      ? AppColors.accent
                                      : AppColors.warning,
                                ),
                              ),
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

  Widget _statChip(String label, String val, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
          Text(
            val,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }
}

/// Pairwise ETF overlap matrix, severity badges, and flag banners (#278).
class EtfOverlapSummaryCard extends StatelessWidget {
  final HoldingsOverlapResult overlap;
  final List<XrayFlag> flags;

  const EtfOverlapSummaryCard({
    super.key,
    required this.overlap,
    required this.flags,
  });

  Color _severityColor(OverlapSeverity s) => switch (s) {
        OverlapSeverity.low => AppColors.positive,
        OverlapSeverity.moderate => AppColors.accent,
        OverlapSeverity.high => AppColors.warning,
        OverlapSeverity.redundant => AppColors.negative,
      };

  Color _flagColor(String sev) => switch (sev) {
        'critical' => AppColors.negative,
        'warning' => AppColors.warning,
        _ => AppColors.accent,
      };

  String _fmtPct(double v) => '${(v * 100).toStringAsFixed(1)}%';

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'ETF Overlap & Duplicate Concentration',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _kpi('Disclosed Wt', _fmtPct(overlap.totalDisclosedWeight)),
                _kpi('Duplicate Wt', _fmtPct(overlap.duplicateExposureWeight)),
                _kpi('Duplicate Ratio', _fmtPct(overlap.duplicateExposureRatio)),
                _kpi(
                  'Eff. Holdings',
                  overlap.disclosedEffectiveHoldings.toStringAsFixed(1),
                ),
              ],
            ),
            if (flags.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final f in flags.take(8))
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: _flagColor(f.severity).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: _flagColor(f.severity).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      '[${f.code.name}] ${f.message}',
                      style: TextStyle(
                        fontSize: 11,
                        color: _flagColor(f.severity),
                      ),
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 10),
            if (overlap.topOverlappingPairs.isEmpty)
              const Text(
                'No overlapping fund pairs with holdings profiles loaded. Paste custom holdings or load sample ETFs (e.g., VOO, QQQ, SPY, VTI, SCHD, BND).',
                style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowHeight: 34,
                  dataRowMinHeight: 34,
                  dataRowMaxHeight: 46,
                  horizontalMargin: 10,
                  columnSpacing: 16,
                  columns: const [
                    DataColumn(label: Text('Fund Pair')),
                    DataColumn(label: Text('Overlap %'), numeric: true),
                    DataColumn(label: Text('Portfolio Dup %'), numeric: true),
                    DataColumn(label: Text('Shared #'), numeric: true),
                    DataColumn(label: Text('Severity')),
                    DataColumn(label: Text('Top Shared')),
                  ],
                  rows: [
                    for (final p in overlap.topOverlappingPairs)
                      DataRow(
                        cells: [
                          DataCell(
                            Text(
                              '${p.fundA} / ${p.fundB}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                          DataCell(Text(_fmtPct(p.weightedOverlap))),
                          DataCell(Text(_fmtPct(p.effectivePortfolioOverlap))),
                          DataCell(Text('${p.sharedCount}')),
                          DataCell(
                            Text(
                              p.severity.label,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: _severityColor(p.severity),
                              ),
                            ),
                          ),
                          DataCell(
                            Text(
                              p.topSharedHoldings
                                  .take(3)
                                  .map((h) => h.ticker)
                                  .join(', '),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _kpi(String label, String val) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
          Text(val, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// Top look-through underlying holdings table (#278).
class LookThroughHoldingsCard extends StatelessWidget {
  final HoldingsOverlapResult overlap;

  const LookThroughHoldingsCard({super.key, required this.overlap});

  @override
  Widget build(BuildContext context) {
    final rows = overlap.lookThroughHoldings.take(15).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Top Look-Through Holdings',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowHeight: 34,
                dataRowMinHeight: 34,
                dataRowMaxHeight: 44,
                horizontalMargin: 10,
                columnSpacing: 16,
                columns: const [
                  DataColumn(label: Text('Holding')),
                  DataColumn(label: Text('Eff. Wt %'), numeric: true),
                  DataColumn(label: Text('Funds'), numeric: true),
                  DataColumn(label: Text('Status')),
                  DataColumn(label: Text('Source Breakdown')),
                ],
                rows: [
                  for (final h in rows)
                    DataRow(
                      cells: [
                        DataCell(
                          Text(
                            h.name.isNotEmpty ? '${h.ticker} (${h.name})' : h.ticker,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        DataCell(
                          Text('${(h.effectiveWeight * 100).toStringAsFixed(2)}%'),
                        ),
                        DataCell(Text('${h.fundCount}')),
                        DataCell(
                          Text(
                            !h.isExpanded
                                ? 'Unexpanded'
                                : (h.isDuplicate ? 'Duplicate' : 'Unique'),
                            style: TextStyle(
                              color: !h.isExpanded
                                  ? AppColors.textMuted
                                  : (h.isDuplicate
                                      ? AppColors.warning
                                      : AppColors.positive),
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            h.fundContributions.entries
                                .map((e) =>
                                    '${e.key}: ${(e.value * 100).toStringAsFixed(1)}%')
                                .join(', '),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Modal dialog allowing users to inspect or paste custom CSV/JSON holdings.
Future<FundHoldingsProfile?> showHoldingsEditorDialog({
  required BuildContext context,
  required String defaultTicker,
}) async {
  final tickerCtrl = TextEditingController(text: defaultTicker);
  final bodyCtrl = TextEditingController(
    text: 'AAPL,7.0,Tech,Apple Inc.\n'
        'MSFT,6.5,Tech,Microsoft Corp.\n'
        'NVDA,6.0,Tech,NVIDIA Corp.',
  );
  String? error;

  final result = await showDialog<FundHoldingsProfile>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Paste Custom Fund Holdings'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: tickerCtrl,
                  decoration: const InputDecoration(
                    labelText: 'ETF / Fund Ticker',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: bodyCtrl,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    labelText: 'CSV or JSON Holdings',
                    hintText: 'TICKER,WEIGHT_PCT[,SECTOR[,NAME]]',
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Accepts CSV (TICKER,WEIGHT_PCT,SECTOR,NAME) or JSON array [{ticker, weight, sector, name}].',
                  style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
                if (error != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    error!,
                    style: const TextStyle(fontSize: 11.5, color: AppColors.negative),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              try {
                final parsed = parseCustomHoldingsInput(
                  bodyCtrl.text,
                  fundTicker: tickerCtrl.text,
                );
                Navigator.pop(ctx, parsed);
              } catch (e) {
                setLocal(() => error = e.toString());
              }
            },
            child: const Text('Apply Profile'),
          ),
        ],
      ),
    ),
  );
  tickerCtrl.dispose();
  bodyCtrl.dispose();
  return result;
}

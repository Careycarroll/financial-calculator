import 'package:material_ui/material_ui.dart';

import '../engine/factor_engine.dart';
import '../engine/factor_xray_engine.dart';
import '../models/saved_portfolio.dart';
import '../models/tool_io_envelope.dart';
import '../services/factor_dataset_loader.dart';
import '../services/market_snapshot_service.dart';
import '../services/ticker_universe_store.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/factor_xray_cards.dart';
import '../widgets/portfolio_saver_dialog.dart';
import '../widgets/studio_templates.dart';
import '../widgets/ticker_import_dialog.dart';
import '../widgets/tool_json_io_dialog.dart';

/// Factor X-Ray & ETF Overlap studio (#278).
///
/// Combines live return-based multi-factor OLS X-ray with look-through ETF
/// constituent overlap using curated illustrative sample holdings profiles
/// plus custom CSV/JSON holdings paste.
class FactorXrayScreen extends StatefulWidget {
  const FactorXrayScreen({super.key});

  @override
  State<FactorXrayScreen> createState() => _FactorXrayScreenState();
}

class _FactorXrayScreenState extends State<FactorXrayScreen> {
  FactorDataset? _dataset;
  String? _loadError;

  final Map<String, FundHoldingsProfile> _customProfiles = {};
  final TextEditingController _bulkController = TextEditingController();
  final GlobalKey _pageCaptureKey = GlobalKey();
  String _bulkStatus = '';
  List<String> _suggestions = const [];

  FactorXrayPlan? _cachedFactorPlan;
  String? _cachedFactorPlanKey;
  HoldingsOverlapPlan? _cachedOverlapPlan;
  String? _cachedOverlapPlanKey;

  WorkspaceContext get _ws => WorkspaceContext.instance;

  @override
  void initState() {
    super.initState();
    _ws.addListener(_onWorkspaceChanged);
    _loadData();
  }

  void _onWorkspaceChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ws.removeListener(_onWorkspaceChanged);
    _bulkController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      final ds = await loadFactorDatasetFromAssets();
      if (!mounted) return;
      setState(() => _dataset = ds);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = e.toString());
    }
  }

  Map<String, FundHoldingsProfile> _effectiveProfiles() => {
        ...kSampleEtfHoldingsProfiles,
        ..._customProfiles,
      };

  Future<void> _applyBulkTickers(String raw) async {
    final ds = _dataset;
    if (ds == null) return;
    final tokens = raw
        .replaceAll('+', ' ')
        .split(RegExp(r'[,\s]+'))
        .map((s) => s.trim().toUpperCase())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    if (tokens.isEmpty) return;

    final res = await TickerUniverseStore.instance.resolveTickers(
      tokens,
      ds.preloadedFunds,
    );
    if (!mounted) return;
    setState(() {
      if (res.found.isNotEmpty) {
        final foundTickers = res.found.map((f) => f.ticker).toList();
        _ws.setActiveTickers(foundTickers, focus: foundTickers.first);
        _bulkStatus = 'Loaded ${res.found.length} ticker(s)';
      } else {
        _bulkStatus = 'No matching funds for: ${res.missing.join(', ')}';
      }
    });
  }

  void _onBulkInputChanged(String raw) {
    final tokens = raw.trim().split(RegExp(r'[,\s]+'));
    final lastToken = tokens.isNotEmpty ? tokens.last : '';
    setState(() {
      _suggestions = TickerUniverseStore.instance.searchIndexedTickers(
        lastToken,
      );
    });
  }

  Map<String, double> _normalizedWeights(List<String> tickers) {
    if (tickers.isEmpty) return const {};
    final raw = <String, double>{
      for (final t in tickers)
        t: (_ws.weightsPct[t] ?? (100.0 / tickers.length)).clamp(0.0, 1000.0),
    };
    final sum = raw.values.fold<double>(0.0, (a, b) => a + b);
    if (sum <= 1e-9) {
      return {for (final t in tickers) t: 1.0 / tickers.length};
    }
    return {for (final e in raw.entries) e.key: e.value / sum};
  }

  @override
  Widget build(BuildContext context) {
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Failed to load dataset:\n$_loadError',
            style: const TextStyle(color: AppColors.negative),
          ),
        ),
      );
    }
    final ds = _dataset;
    if (ds == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final asOfYm = _ws.asOfYm;
    final effFactorSeries = trimFactorSeriesAsOf(ds.factorSeries, asOfYm);
    final allFunds = trimFactorFundsAsOf(<FactorFund>[
      ...ds.preloadedFunds,
      ...TickerUniverseStore.instance.importedFunds.where(
        (imp) => !ds.preloadedFunds.any((p) => p.ticker == imp.ticker),
      ),
    ], asOfYm);
    final fundMap = {for (final f in allFunds) f.ticker: f};
    final activeFunds = _ws.activeTickers
        .map((t) => fundMap[t])
        .whereType<FactorFund>()
        .toList();
    final activeTickers = [for (final f in activeFunds) f.ticker];
    final weights = _normalizedWeights(activeTickers);
    final profiles = _effectiveProfiles();

    // Stage 1: memoized return-based factor X-ray plan.
    FactorXrayResult? factorRes;
    String? factorErr;
    if (activeFunds.isNotEmpty) {
      final fpKey = '${activeTickers.join(',')}|${effFactorSeries.length}|${asOfYm ?? ''}';
      try {
        if (_cachedFactorPlan == null || _cachedFactorPlanKey != fpKey) {
          _cachedFactorPlan = prepareFactorXrayPlan(
            funds: activeFunds,
            factorSeries: effFactorSeries,
            definitions: ds.definitions,
          );
          _cachedFactorPlanKey = fpKey;
        }
        factorRes = evaluateFactorXrayWeights(
          _cachedFactorPlan!,
          weights,
          normalizeWeights: true,
        );
      } catch (e) {
        factorErr = e.toString();
      }
    }

    // Stage 2: memoized ETF look-through overlap plan.
    HoldingsOverlapResult? overlapRes;
    if (activeTickers.isNotEmpty) {
      final profSig = [
        for (final t in activeTickers)
          '$t:${profiles[t]?.source ?? 'none'}:${profiles[t]?.holdings.length ?? 0}',
      ].join('|');
      final ovKey = '${activeTickers.join(',')}|$profSig';
      if (_cachedOverlapPlan == null || _cachedOverlapPlanKey != ovKey) {
        _cachedOverlapPlan = prepareHoldingsOverlapPlan(
          fundTickers: activeTickers,
          profiles: profiles,
        );
        _cachedOverlapPlanKey = ovKey;
      }
      overlapRes = evaluateHoldingsOverlap(
        _cachedOverlapPlan!,
        weights,
        normalizeWeights: true,
      );
    }

    final allFlags = <XrayFlag>[
      if (factorRes != null) ...factorRes.flags,
      if (overlapRes != null) ...overlapRes.flags,
    ];
    final usingSampleData = activeTickers.any(
      (t) =>
          !_customProfiles.containsKey(t) &&
          kSampleEtfHoldingsProfiles.containsKey(t),
    );

    return StudioScaffold(
      captureKey: _pageCaptureKey,
      title: 'Factor X-Ray & ETF Overlap',
      subtitle: activeTickers.isEmpty
          ? 'Select active tickers to run X-ray'
          : '${activeTickers.length} funds · '
              '${factorRes != null ? '${factorRes.sampleMonths}M factors' : 'holdings view'}',
      jsonIoButton: ToolJsonIoButton(
        toolId: 'factor_xray',
        buildExportEnvelope: () => ToolIoEnvelope.now(
          tool: 'factor_xray',
          dataSnapshotId: MarketSnapshotService.idForFactorFunds(
            activeFunds,
            asOfDate: asOfYm,
          ),
          asOfDate: asOfYm,
          provenance: buildFundsProvenanceSummary(activeFunds, asOfDate: asOfYm),
          inputs: {
            'tickers': _ws.activeTickers,
            'weightsPct': {
              for (final t in activeTickers) t: (weights[t] ?? 0.0) * 100.0,
            },
          },
          outputs: {
            if (factorRes != null) 'rSquared': factorRes.rSquared,
            if (factorRes != null) 'alphaAnnualized': factorRes.alphaAnnualized,
            if (overlapRes != null)
              'duplicateExposureWeight': overlapRes.duplicateExposureWeight,
            if (overlapRes != null)
              'effectiveHoldings': overlapRes.disclosedEffectiveHoldings,
          },
        ),
        onImportEnvelope: (env) {
          final rawTickers = env.inputs['tickers'];
          final rawWeights = env.inputs['weightsPct'];
          if (rawTickers is List) {
            final parsedTickers = rawTickers
                .map((e) => e.toString().trim().toUpperCase())
                .where((e) => e.isNotEmpty)
                .toList();
            final wMap = <String, double>{};
            if (rawWeights is Map) {
              for (final e in rawWeights.entries) {
                final v = (e.value as num?)?.toDouble();
                if (v != null && v.isFinite) {
                  wMap[e.key.toString().toUpperCase()] = v;
                }
              }
            }
            if (parsedTickers.isNotEmpty) {
              _ws.setActiveTickers(
                parsedTickers,
                focus: parsedTickers.first,
                weightsPct: wMap.isEmpty ? null : wMap,
              );
            }
          }
        },
      ),
      marketDbButton: TickerImportButton(onImported: () => setState(() {})),
      exportButton: ExportMenuButton(
        buildPayload: () => ExportPayload(
          baseFileName: 'factor_xray_overlap',
          pngBoundaryKey: _pageCaptureKey,
          csvHeaders: const ['Kind', 'Key', 'Value'],
          csvRows: [
            if (factorRes != null)
              for (final e in factorRes.exposures)
                [
                  'Factor',
                  e.symbol,
                  e.beta == null ? 'N/A' : e.beta!.toStringAsFixed(4),
                ],
            if (overlapRes != null)
              for (final p in overlapRes.topOverlappingPairs)
                [
                  'PairOverlap',
                  '${p.fundA}/${p.fundB}',
                  (p.weightedOverlap * 100).toStringAsFixed(2),
                ],
            if (overlapRes != null && overlapRes.topOverlappingPairs.isEmpty)
              ['Summary', 'Funds', activeTickers.join(' ')],
          ],
          jsonPayload: {
            'tickers': activeTickers,
            'weights': weights,
            'usingSampleHoldings': usingSampleData,
            if (factorRes != null) 'rSquared': factorRes.rSquared,
            if (overlapRes != null)
              'duplicateExposureWeight': overlapRes.duplicateExposureWeight,
          },
        ),
      ),
      portfoliosButton: PortfolioPickerButton(
        currentHoldings: () => [
          for (final t in activeTickers)
            PortfolioHolding(ticker: t, weightPct: (weights[t] ?? 0.0) * 100.0),
        ],
        currentBenchmark: () => _ws.benchmarkTicker,
        onLoadPortfolio: (pf) async {
          final res = await TickerUniverseStore.instance.resolveTickers(
            pf.holdings.map((h) => h.ticker).toList(),
            ds.preloadedFunds,
          );
          if (!mounted) return;
          final loaded = <String>[];
          final wMap = <String, double>{};
          for (final h in pf.holdings) {
            final sym = h.ticker.toUpperCase();
            if (res.found.any((f) => f.ticker == sym)) {
              loaded.add(sym);
              wMap[sym] = h.weightPct;
            }
          }
          if (loaded.isNotEmpty) {
            _ws.setActiveTickers(loaded, focus: loaded.first, weightsPct: wMap);
          }
        },
      ),
      sidebar: _buildSidebar(allFunds, activeTickers, weights),
      sections: [
        if (usingSampleData)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: AppColors.warning.withValues(alpha: 0.45),
              ),
            ),
            child: const Text(
              'Sample / Illustrative Holdings: Built-in ETF constituent weights (VOO, SPY, QQQ, VTI, SCHD, BND) are illustrative approximations. Use "Paste Custom Holdings" for exact disclosures. Factor exposures use live return regressions.',
              style: TextStyle(fontSize: 11.5, color: AppColors.warning),
            ),
          ),
        if (factorErr != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                'Factor regression: $factorErr',
                style: const TextStyle(color: AppColors.negative, fontSize: 12),
              ),
            ),
          )
        else if (factorRes != null)
          FactorXrayExposureCard(result: factorRes),
        if (overlapRes != null) ...[
          EtfOverlapSummaryCard(overlap: overlapRes, flags: allFlags),
          LookThroughHoldingsCard(overlap: overlapRes),
        ],
      ],
    );
  }

  Widget _buildSidebar(
    List<FactorFund> allFunds,
    List<String> activeTickers,
    Map<String, double> weights,
  ) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FilledButton.icon(
              onPressed: () async {
                final picked = await showHoldingsEditorDialog(
                  context: context,
                  defaultTicker: activeTickers.isNotEmpty
                      ? activeTickers.first
                      : 'VOO',
                );
                if (picked != null && mounted) {
                  setState(() {
                    _customProfiles[picked.fundTicker] = picked;
                    _cachedOverlapPlanKey = null;
                  });
                }
              },
              icon: const Icon(Icons.upload_file, size: 16),
              label: const Text('Paste Custom Holdings'),
            ),
            const SizedBox(height: 6),
            Text(
              'Profiles: ${_customProfiles.length} custom · ${kSampleEtfHoldingsProfiles.length} illustrative samples',
              style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
            ),
            const SizedBox(height: 12),
            if (activeTickers.isNotEmpty) ...[
              WeightAllocationEditor(
                items: [
                  for (final t in activeTickers)
                    WeightAllocationItem(
                      ticker: t,
                      name: allFunds
                          .firstWhere(
                            (f) => f.ticker == t,
                            orElse: () => FactorFund(
                              ticker: t,
                              name: t,
                              returns: const [],
                            ),
                          )
                          .name,
                      weightPct: (weights[t] ?? 0.0) * 100.0,
                    ),
                ],
                onWeightChanged: (ticker, val) {
                  final next = {
                    for (final t in activeTickers)
                      t: t == ticker ? val : (weights[t] ?? 0.0) * 100.0,
                  };
                  _ws.setActiveTickers(_ws.activeTickers, weightsPct: next);
                },
                onNormalize: () {
                  final next = {
                    for (final t in activeTickers)
                      t: (weights[t] ?? 0.0) * 100.0,
                  };
                  _ws.setActiveTickers(_ws.activeTickers, weightsPct: next);
                },
              ),
              const SizedBox(height: 12),
            ],
            TickerUniverseBar(
              label: 'Active Funds',
              items: allFunds
                  .map(
                    (f) => UniverseTickerItem(
                      ticker: f.ticker,
                      name: f.name,
                      isActive: _ws.activeTickers.contains(f.ticker),
                      isFocused: f.ticker == _ws.focusTicker,
                    ),
                  )
                  .toList(),
              onSelectTicker: _ws.setFocusTicker,
              onRemoveTicker: _ws.activeTickers.length > 1
                  ? _ws.removeActiveTicker
                  : null,
              bulkController: _bulkController,
              onLoadBulk: _applyBulkTickers,
              onBulkInputChanged: _onBulkInputChanged,
              suggestions: _suggestions,
              indexBadge: indexed > 0
                  ? '$indexed local tickers indexed — type any ticker to search & load'
                  : null,
              bulkStatus: _bulkStatus,
            ),
          ],
        ),
      ),
    );
  }
}

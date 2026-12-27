import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/tool_schema_registry.dart';
import 'diagnostics_log.dart';

/// Visual canvas coordinate for one pipeline step node.
class PipelineNodePos {
  final double x;
  final double y;

  const PipelineNodePos(this.x, this.y);

  Map<String, dynamic> toJson() => {'x': x, 'y': y};

  factory PipelineNodePos.fromJson(Map<String, dynamic> json) =>
      PipelineNodePos(
        (json['x'] as num?)?.toDouble() ?? 40.0,
        (json['y'] as num?)?.toDouble() ?? 40.0,
      );
}

/// Saved `schemaVersion: 1` `pipeline_runner` JSON recipe plus visual node
/// layout coordinates (#244).
class SavedPipelineRecipe {
  final String id;
  final String name;
  final String updatedAt;
  final Map<String, dynamic> recipe;
  final Map<String, PipelineNodePos> nodePositions;

  const SavedPipelineRecipe({
    required this.id,
    required this.name,
    required this.updatedAt,
    required this.recipe,
    this.nodePositions = const {},
  });

  SavedPipelineRecipe copyWith({
    String? id,
    String? name,
    String? updatedAt,
    Map<String, dynamic>? recipe,
    Map<String, PipelineNodePos>? nodePositions,
  }) =>
      SavedPipelineRecipe(
        id: id ?? this.id,
        name: name ?? this.name,
        updatedAt: updatedAt ?? this.updatedAt,
        recipe: recipe ?? this.recipe,
        nodePositions: nodePositions ?? this.nodePositions,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'updatedAt': updatedAt,
        'recipe': recipe,
        'nodePositions': {
          for (final e in nodePositions.entries) e.key: e.value.toJson(),
        },
      };

  factory SavedPipelineRecipe.fromJson(Map<String, dynamic> json) {
    final rawPos = json['nodePositions'];
    final positions = <String, PipelineNodePos>{};
    if (rawPos is Map) {
      rawPos.forEach((k, v) {
        if (v is Map) {
          positions[k.toString()] =
              PipelineNodePos.fromJson(Map<String, dynamic>.from(v));
        }
      });
    }
    final rawRecipe = json['recipe'];
    final recipeMap = rawRecipe is Map
        ? Map<String, dynamic>.from(rawRecipe)
        : <String, dynamic>{'schemaVersion': 1, 'steps': []};
    return SavedPipelineRecipe(
      id: (json['id'] as String?)?.trim().isNotEmpty == true
          ? (json['id'] as String).trim()
          : 'pipe_${DateTime.now().microsecondsSinceEpoch}',
      name: (json['name'] as String?)?.trim().isNotEmpty == true
          ? (json['name'] as String).trim()
          : ((recipeMap['name'] as String?)?.trim() ?? 'Untitled Pipeline'),
      updatedAt: (json['updatedAt'] as String?) ??
          DateTime.now().toUtc().toIso8601String(),
      recipe: recipeMap,
      nodePositions: positions,
    );
  }
}

/// Built-in starter templates that run out of the box using bundled
/// `factor_data.json` tickers (`IJS`, `IWN`, `VTV`, `VUG`, `IWM`, `MKT`).
List<SavedPipelineRecipe> defaultStarterPipelineRecipes() => [
      SavedPipelineRecipe(
        id: 'tpl_factor_bl_mc',
        name: 'Factor → Black-Litterman → Monte Carlo',
        updatedAt: '2026-12-27T00:00:00Z',
        recipe: {
          'schemaVersion': 1,
          'name': 'Factor → Black-Litterman → Monte Carlo',
          'asOfDate': '2024-12',
          'seed': 42,
          'haltOnCritical': true,
          'steps': [
            {
              'id': 'factor_reg',
              'tool': 'factor_regression',
              'inputs': {
                'tickers': ['IJS'],
                'model': 'ff5',
                'rollingMonths': 36,
                'factorKeys': ['mkt_rf', 'smb', 'hml', 'rmw', 'cma'],
              },
            },
            {
              'id': 'black_litterman',
              'tool': 'black_litterman',
              'inputs': {
                'tickers': ['IJS', 'IWN', 'VTV', 'VUG'],
                'riskAversion': 2.5,
                'tau': 0.05,
                'minWeight': 0.0,
                'maxWeight': 1.0,
              },
              'dependsOn': ['factor_reg'],
            },
            {
              'id': 'monte_carlo',
              'tool': 'monte_carlo',
              'inputs': {
                'initialBalance': 250000,
                'horizonYears': 25,
                'numSimulations': 500,
                'model': 'parameterized',
                'expectedAnnualReturn': 0.08,
                'annualVolatility': 0.14,
                'fixedInflationRate': 0.025,
              },
              'bindings': {
                'noteFromFactor': {r'$ref': 'steps.factor_reg.runId'},
              },
              'dependsOn': ['black_litterman'],
            },
          ],
        },
        nodePositions: const {
          'factor_reg': PipelineNodePos(40, 120),
          'black_litterman': PipelineNodePos(330, 120),
          'monte_carlo': PipelineNodePos(620, 120),
        },
      ),
      SavedPipelineRecipe(
        id: 'tpl_opt_backtest_audit',
        name: 'Optimizer & Backtest Sanity Audit',
        updatedAt: '2026-12-27T00:00:00Z',
        recipe: {
          'schemaVersion': 1,
          'name': 'Optimizer & Backtest Sanity Audit',
          'asOfDate': '2024-12',
          'seed': 42,
          'haltOnCritical': true,
          'steps': [
            {
              'id': 'capm',
              'tool': 'capm',
              'inputs': {
                'tickers': ['IJS'],
                'benchmarkTicker': 'MKT',
                'annualRf': 0.03,
              },
            },
            {
              'id': 'opt',
              'tool': 'portfolio_optimizer',
              'inputs': {
                'tickers': ['IJS', 'IWN', 'VTV', 'VUG'],
                'goal': 'maxSharpe',
                'covEstimator': 'ledoitWolf',
                'rf': 0.03,
              },
            },
            {
              'id': 'backtest',
              'tool': 'portfolio_backtest',
              'inputs': {
                'tickers': ['IJS', 'IWN', 'VTV', 'VUG'],
                'benchmarkTicker': 'MKT',
                'initialBalance': 100000,
                'rebalance': 'annual',
                'reinvestDividends': true,
              },
              'dependsOn': ['opt'],
            },
            {
              'id': 'sanity',
              'tool': 'cross_engine_sanity',
              'inputs': {
                'envelopes': [
                  {r'$ref': 'steps.capm.envelope'},
                  {r'$ref': 'steps.backtest.envelope'},
                ],
              },
            },
          ],
        },
        nodePositions: const {
          'capm': PipelineNodePos(40, 50),
          'opt': PipelineNodePos(40, 220),
          'backtest': PipelineNodePos(330, 220),
          'sanity': PipelineNodePos(630, 130),
        },
      ),
      SavedPipelineRecipe(
        id: 'tpl_retirement_bs',
        name: 'Social Security → TIPS → Balance Sheet',
        updatedAt: '2026-12-27T00:00:00Z',
        recipe: {
          'schemaVersion': 1,
          'name': 'Social Security → TIPS → Balance Sheet',
          'haltOnCritical': true,
          'steps': [
            {
              'id': 'ss',
              'tool': 'social_security',
              'inputs': Map<String, dynamic>.from(
                kToolExampleInputs['social_security']!,
              ),
            },
            {
              'id': 'tips',
              'tool': 'tips_ladder',
              'inputs': Map<String, dynamic>.from(
                kToolExampleInputs['tips_ladder']!,
              ),
              'bindings': {
                'ssReferenceRunId': {r'$ref': 'steps.ss.runId'},
              },
            },
            {
              'id': 'balance_sheet',
              'tool': 'balance_sheet',
              'inputs': Map<String, dynamic>.from(
                kToolExampleInputs['balance_sheet']!,
              ),
              'bindings': {
                'socialSecurity.primaryClaimAge': {
                  r'$ref': 'steps.ss.outputs.optimalPv.primaryClaimAge',
                },
              },
              'dependsOn': ['tips'],
            },
          ],
        },
        nodePositions: const {
          'ss': PipelineNodePos(40, 120),
          'tips': PipelineNodePos(330, 120),
          'balance_sheet': PipelineNodePos(620, 120),
        },
      ),
    ];

/// Persistent workspace store for saved visual pipeline recipes (`#244`).
class PipelineRecipeStore extends ChangeNotifier {
  static const String prefsKey = 'fc_pipeline_recipes_v1';

  PipelineRecipeStore._internal();
  static final PipelineRecipeStore instance = PipelineRecipeStore._internal();

  bool _loaded = false;
  List<SavedPipelineRecipe> _recipes = defaultStarterPipelineRecipes();

  List<SavedPipelineRecipe> get recipes => List.unmodifiable(_recipes);

  Future<void> reload() async {
    _recipes = defaultStarterPipelineRecipes();
    _loaded = false;
    await ensureLoaded();
    notifyListeners();
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List && decoded.isNotEmpty) {
          _recipes = [
            for (final item in decoded)
              if (item is Map)
                SavedPipelineRecipe.fromJson(Map<String, dynamic>.from(item)),
          ];
          notifyListeners();
        }
      }
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'PipelineRecipes',
        'Failed to load saved pipeline recipes',
        e,
      );
    }
  }

  Future<void> upsert(SavedPipelineRecipe entry) async {
    final idx = _recipes.indexWhere((r) => r.id == entry.id);
    if (idx >= 0) {
      _recipes[idx] = entry;
    } else {
      _recipes.add(entry);
    }
    await _persist();
  }

  Future<void> deleteById(String id) async {
    _recipes.removeWhere((r) => r.id == id);
    if (_recipes.isEmpty) {
      _recipes = defaultStarterPipelineRecipes();
    }
    await _persist();
  }

  Future<void> resetToStarters() async {
    _recipes = defaultStarterPipelineRecipes();
    await _persist();
  }

  Future<void> _persist() async {
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        prefsKey,
        jsonEncode([for (final r in _recipes) r.toJson()]),
      );
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'PipelineRecipes',
        'Failed to save pipeline recipes',
        e,
      );
    }
  }
}

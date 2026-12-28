import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/pipeline_dag_engine.dart';
import '../models/tool_io_envelope.dart';
import '../services/market_db_loader_stub.dart'
    if (dart.library.io) '../services/market_db_loader_io.dart'
    as market_db;
import '../services/pipeline_execution_service.dart';
import '../services/pipeline_recipe_store.dart';
import '../theme/app_theme.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/studio_templates.dart';
import '../widgets/tool_json_io_dialog.dart';

/// Visual composable DAG canvas for authoring, validating, and executing
/// `schemaVersion: 1` `pipeline_runner` JSON recipes (#244).
///
/// Strictly delegates DAG validation, edge extraction, `$ref` resolution,
/// audit gating, and execution to pure-Dart [PipelineDagEngine] via
/// [PipelineExecutionService] (zero math/graph execution inside widgets).
class PipelineCanvasScreen extends StatefulWidget {
  const PipelineCanvasScreen({super.key, this.executionService});

  final PipelineExecutionService? executionService;

  @override
  State<PipelineCanvasScreen> createState() => _PipelineCanvasScreenState();
}

class _PipelineCanvasScreenState extends State<PipelineCanvasScreen> {
  static const double _canvasW = 1080;
  static const double _canvasH = 520;
  static const double _nodeW = 220;
  static const double _nodeH = 108;

  static const JsonEncoder _prettyJson = JsonEncoder.withIndent('  ');

  late final PipelineExecutionService _executor;
  late String _activeRecipeId;
  late Map<String, dynamic> _recipe;
  late Map<String, PipelineNodePos> _positions;
  String? _selectedStepId;

  bool _running = false;
  String? _runError;
  PipelineRunResult? _lastResult;

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _asOfCtrl = TextEditingController();
  final TextEditingController _seedCtrl = TextEditingController();
  final TextEditingController _inputsCtrl = TextEditingController();
  final TextEditingController _bindPathCtrl =
      TextEditingController(text: 'runId');
  final TextEditingController _bindTargetCtrl =
      TextEditingController(text: 'noteFromPrev');
  String? _bindSourceStep;
  String? _inputsError;

  PipelineRecipeStore get _store => PipelineRecipeStore.instance;

  @override
  void initState() {
    super.initState();
    _executor = widget.executionService ??
        PipelineExecutionService(
          externalFundResolver: market_db.loadMarketDbTicker,
        );
    final initial = _store.recipes.first;
    _loadSavedIntoEditor(initial, notify: false);
    _store.ensureLoaded().then((_) {
      if (!mounted) return;
      if (!_store.recipes.any((r) => r.id == _activeRecipeId)) {
        _loadSavedIntoEditor(_store.recipes.first);
      }
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _asOfCtrl.dispose();
    _seedCtrl.dispose();
    _inputsCtrl.dispose();
    _bindPathCtrl.dispose();
    _bindTargetCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic> _deepCopyMap(Map<String, dynamic> src) =>
      Map<String, dynamic>.from(jsonDecode(jsonEncode(src)) as Map);

  void _loadSavedIntoEditor(SavedPipelineRecipe saved, {bool notify = true}) {
    final copied = _deepCopyMap(saved.recipe);
    final posCopy = {
      for (final e in saved.nodePositions.entries) e.key: e.value,
    };
    final steps = _rawSteps(copied);
    final firstId = steps.isNotEmpty ? (steps.first['id'] as String?) : null;
    void apply() {
      _activeRecipeId = saved.id;
      _recipe = copied;
      _positions = posCopy;
      _ensureNodePositions();
      _selectedStepId = firstId;
      _nameCtrl.text = (copied['name'] as String?) ?? saved.name;
      _asOfCtrl.text = (copied['asOfDate'] as String?) ?? '';
      _seedCtrl.text = copied['seed']?.toString() ?? '';
      _syncSelectedStepInputsText();
      _lastResult = null;
      _runError = null;
      _inputsError = null;
    }

    if (notify) {
      setState(apply);
    } else {
      apply();
    }
  }

  List<Map<String, dynamic>> _rawSteps([Map<String, dynamic>? target]) {
    final raw = (target ?? _recipe)['steps'];
    if (raw is! List) return [];
    return [
      for (final s in raw)
        if (s is Map) Map<String, dynamic>.from(s),
    ];
  }

  void _writeSteps(List<Map<String, dynamic>> steps) {
    _recipe['steps'] = steps;
  }

  void _ensureNodePositions() {
    final steps = _rawSteps();
    for (var i = 0; i < steps.length; i++) {
      final id = (steps[i]['id'] as String?)?.trim() ?? 'step_$i';
      _positions.putIfAbsent(
        id,
        () => PipelineNodePos(
          40.0 + (i % 4) * 255.0,
          50.0 + (i ~/ 4) * 165.0,
        ),
      );
    }
  }

  Map<String, dynamic>? _findStep(String? id) {
    if (id == null) return null;
    for (final s in _rawSteps()) {
      if (s['id'] == id) return s;
    }
    return null;
  }

  void _syncSelectedStepInputsText() {
    final step = _findStep(_selectedStepId);
    if (step == null) {
      _inputsCtrl.text = '{}';
      _bindSourceStep = null;
      return;
    }
    final inp = step['inputs'];
    _inputsCtrl.text = _prettyJson.convert(inp is Map ? inp : const {});
    final others = _rawSteps()
        .map((s) => (s['id'] as String?) ?? '')
        .where((id) => id.isNotEmpty && id != _selectedStepId)
        .toList();
    if (_bindSourceStep == null || !others.contains(_bindSourceStep)) {
      _bindSourceStep = others.isNotEmpty ? others.first : null;
    }
  }

  void _syncHeaderIntoRecipe() {
    final nm = _nameCtrl.text.trim();
    if (nm.isNotEmpty) {
      _recipe['name'] = nm;
    } else {
      _recipe.remove('name');
    }
    final asOf = _asOfCtrl.text.trim();
    if (asOf.isNotEmpty) {
      _recipe['asOfDate'] = asOf;
    } else {
      _recipe.remove('asOfDate');
    }
    final seedRaw = int.tryParse(_seedCtrl.text.trim());
    if (seedRaw != null) {
      _recipe['seed'] = seedRaw;
    } else {
      _recipe.remove('seed');
    }
    _recipe['schemaVersion'] = PipelineDagEngine.supportedSchemaVersion;
  }

  List<String> get _allAvailableTools {
    final engines = PipelineDagEngine.engineTools.toList()..sort();
    final utils = PipelineDagEngine.utilityTools.toList()..sort();
    return [...engines, ...utils];
  }

  Future<void> _saveCurrentRecipe() async {
    _syncHeaderIntoRecipe();
    final saved = SavedPipelineRecipe(
      id: _activeRecipeId,
      name: (_recipe['name'] as String?) ?? 'Untitled Pipeline',
      updatedAt: DateTime.now().toUtc().toIso8601String(),
      recipe: _deepCopyMap(_recipe),
      nodePositions: Map<String, PipelineNodePos>.from(_positions),
    );
    await _store.upsert(saved);
    if (!mounted) return;
    _showSnack('Saved pipeline "${saved.name}".');
  }

  void _createNewRecipe() {
    final id = 'pipe_${DateTime.now().microsecondsSinceEpoch}';
    final created = SavedPipelineRecipe(
      id: id,
      name: 'New Pipeline',
      updatedAt: DateTime.now().toUtc().toIso8601String(),
      recipe: {
        'schemaVersion': 1,
        'name': 'New Pipeline',
        'seed': 42,
        'haltOnCritical': true,
        'steps': [
          {
            'id': 'step_1',
            'tool': 'fixed_income',
            'inputs': Map<String, dynamic>.from(
              kToolExampleInputs['fixed_income']!,
            ),
          },
        ],
      },
      nodePositions: const {'step_1': PipelineNodePos(80, 120)},
    );
    _loadSavedIntoEditor(created);
  }

  Future<void> _deleteCurrentRecipe() async {
    await _store.deleteById(_activeRecipeId);
    if (!mounted) return;
    _loadSavedIntoEditor(_store.recipes.first);
    _showSnack('Deleted pipeline recipe.');
  }

  Future<void> _showAddStepDialog() async {
    String selectedTool = 'monte_carlo';
    final idCtrl = TextEditingController(
      text: _uniqueStepId('monte_carlo'),
    );
    final tools = _allAvailableTools;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Add Pipeline Step'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedTool,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Tool / Utility'),
                  items: [
                    for (final t in tools)
                      DropdownMenuItem(
                        value: t,
                        child: Text(
                          PipelineDagEngine.utilityTools.contains(t)
                              ? '$t (utility)'
                              : t,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setDlg(() {
                        selectedTool = v;
                        idCtrl.text = _uniqueStepId(v);
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: idCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Step ID (unique)',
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
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Add Step'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      final rawId = idCtrl.text.trim();
      if (rawId.isNotEmpty) {
        final steps = _rawSteps();
        final existing = steps.any((s) => s['id'] == rawId);
        final finalId = existing ? _uniqueStepId(rawId) : rawId;
        final defaults = kToolExampleInputs[selectedTool];
        final initInputs = defaults != null
            ? _deepCopyMap(defaults)
            : <String, dynamic>{};
        steps.add({
          'id': finalId,
          'tool': selectedTool,
          'inputs': initInputs,
        });
        setState(() {
          _writeSteps(steps);
          _positions[finalId] = PipelineNodePos(
            50.0 + ((steps.length - 1) % 4) * 250.0,
            60.0 + ((steps.length - 1) ~/ 4) * 160.0,
          );
          _selectedStepId = finalId;
          _syncSelectedStepInputsText();
          _lastResult = null;
        });
      }
    }
    idCtrl.dispose();
  }

  String _uniqueStepId(String base) {
    final clean = base.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
    final used = {
      for (final s in _rawSteps()) (s['id'] as String?) ?? '',
    };
    if (!used.contains(clean)) return clean;
    var i = 2;
    while (used.contains('${clean}_$i')) {
      i++;
    }
    return '${clean}_$i';
  }

  void _deleteSelectedStep() {
    final id = _selectedStepId;
    if (id == null) return;
    final steps = _rawSteps()..removeWhere((s) => s['id'] == id);
    if (steps.isEmpty) {
      _showSnack('A pipeline needs at least one step.', isError: true);
      return;
    }
    setState(() {
      _writeSteps(steps);
      _positions.remove(id);
      _selectedStepId = steps.first['id'] as String?;
      _syncSelectedStepInputsText();
      _lastResult = null;
    });
  }

  void _toggleDependency(String stepId, String depId) {
    final steps = _rawSteps();
    for (final s in steps) {
      if (s['id'] != stepId) continue;
      final deps = [
        if (s['dependsOn'] is List)
          for (final d in s['dependsOn'] as List)
            if (d is String) d,
      ];
      if (deps.contains(depId)) {
        deps.remove(depId);
      } else {
        deps.add(depId);
      }
      if (deps.isEmpty) {
        s.remove('dependsOn');
      } else {
        s['dependsOn'] = deps;
      }
      break;
    }
    setState(() {
      _writeSteps(steps);
      _lastResult = null;
    });
  }

  void _addBindingToSelectedStep() {
    final id = _selectedStepId;
    final src = _bindSourceStep;
    final path = _bindPathCtrl.text.trim();
    final target = _bindTargetCtrl.text.trim();
    if (id == null || src == null || path.isEmpty || target.isEmpty) return;

    final steps = _rawSteps();
    for (final s in steps) {
      if (s['id'] != id) continue;
      final bindings = s['bindings'] is Map
          ? Map<String, dynamic>.from(s['bindings'] as Map)
          : <String, dynamic>{};
      bindings[target] = {r'$ref': 'steps.$src.$path'};
      s['bindings'] = bindings;
      break;
    }
    setState(() {
      _writeSteps(steps);
      _lastResult = null;
    });
  }

  void _removeBinding(String stepId, String targetKey) {
    final steps = _rawSteps();
    for (final s in steps) {
      if (s['id'] != stepId) continue;
      final bindings = s['bindings'] is Map
          ? Map<String, dynamic>.from(s['bindings'] as Map)
          : <String, dynamic>{};
      bindings.remove(targetKey);
      if (bindings.isEmpty) {
        s.remove('bindings');
      } else {
        s['bindings'] = bindings;
      }
      break;
    }
    setState(() {
      _writeSteps(steps);
      _lastResult = null;
    });
  }

  void _applyInputsJson() {
    final id = _selectedStepId;
    if (id == null) return;
    try {
      final decoded = jsonDecode(_inputsCtrl.text);
      if (decoded is! Map) {
        throw const FormatException('Step inputs must be a JSON object.');
      }
      final steps = _rawSteps();
      for (final s in steps) {
        if (s['id'] == id) {
          s['inputs'] = Map<String, dynamic>.from(decoded);
          break;
        }
      }
      setState(() {
        _writeSteps(steps);
        _inputsError = null;
        _lastResult = null;
      });
      _showSnack('Updated inputs for "$id".');
    } catch (e) {
      setState(() => _inputsError = '$e');
    }
  }

  Future<void> _runPipeline() async {
    _syncHeaderIntoRecipe();
    final validation = PipelineDagEngine.validateRecipe(_recipe);
    if (!validation.isValid) {
      setState(() => _runError = validation.error);
      return;
    }
    setState(() {
      _running = true;
      _runError = null;
    });
    try {
      final res = await _executor.execute(_deepCopyMap(_recipe));
      if (!mounted) return;
      setState(() {
        _lastResult = res;
        _running = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _runError = '$e';
        _running = false;
      });
    }
  }

  Future<void> _showPasteRecipeDialog() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste pipeline_runner JSON Recipe'),
        content: SizedBox(
          width: 480,
          child: TextField(
            controller: ctrl,
            maxLines: 10,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            decoration: const InputDecoration(
              hintText: '{"schemaVersion": 1, "steps": [...]}',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Load Recipe'),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        final raw = ctrl.text.trim();
        final Map<String, dynamic> decoded =
            (raw.startsWith('z1:') || raw.startsWith('j1:'))
                ? PipelineDagEngine.decodeRecipeToken(raw)
                : Map<String, dynamic>.from(jsonDecode(raw) as Map);
        final v = PipelineDagEngine.validateRecipe(decoded);
        if (!v.isValid) {
          throw FormatException(v.error ?? 'Invalid recipe.');
        }
        final entry = SavedPipelineRecipe(
          id: 'pipe_${DateTime.now().microsecondsSinceEpoch}',
          name: (decoded['name'] as String?) ?? 'Imported Recipe',
          updatedAt: DateTime.now().toUtc().toIso8601String(),
          recipe: decoded,
        );
        _loadSavedIntoEditor(entry);
        _showSnack('Loaded pipeline recipe "${entry.name}".');
      } catch (e) {
        if (mounted) _showSnack('Invalid recipe: $e', isError: true);
      }
    }
    ctrl.dispose();
  }

  Future<void> _copyText(String label, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) _showSnack('Copied $label to clipboard.');
  }

  void _showSnack(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Row(
            children: [
              Icon(
                isError ? Icons.error_outline : Icons.check_circle_outline,
                size: 18,
                color: isError ? AppColors.negative : AppColors.positive,
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(msg)),
            ],
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final validation = PipelineDagEngine.validateRecipe(_recipe);
    final result = _lastResult;
    final selectedStep = _findStep(_selectedStepId);
    final haltOnCritical = _recipe['haltOnCritical'] as bool? ?? true;

    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final recipes = _store.recipes;
        final dropdownId = recipes.any((r) => r.id == _activeRecipeId)
            ? _activeRecipeId
            : recipes.first.id;

        return StudioScaffold(
          title: 'Pipeline Studio',
          subtitle:
              'Compose declarative schemaVersion: 1 JSON DAG recipes, bind \$ref outputs across tools, and run with AssumptionAuditor gating.',
          guideId: 'pipeline_studio',
          jsonIoButton: ToolJsonIoButton(
            toolId: 'pipeline_studio',
            buildExportEnvelope: () {
              _syncHeaderIntoRecipe();
              return ToolIoEnvelope.now(
                tool: 'pipeline_studio',
                asOfDate: _recipe['asOfDate'] as String?,
                seed: (_recipe['seed'] as num?)?.toInt(),
                inputs: _deepCopyMap(_recipe),
                outputs: result?.toJson(),
              );
            },
            onImportEnvelope: (env) {
              if (env.tool != 'pipeline_studio') return;
              final nextRecipe = _deepCopyMap(env.inputs);
              final entry = SavedPipelineRecipe(
                id: _activeRecipeId,
                name: (nextRecipe['name'] as String?) ?? 'Imported Pipeline',
                updatedAt: DateTime.now().toUtc().toIso8601String(),
                recipe: nextRecipe,
                nodePositions: Map<String, PipelineNodePos>.from(_positions),
              );
              _loadSavedIntoEditor(entry);
            },
          ),
          exportButton: ExportMenuButton(
            buildPayload: () => ExportPayload(
              baseFileName: 'pipeline_recipe',
              csvHeaders: const ['Order', 'StepId', 'Tool', 'RunId', 'Safety'],
              csvRows: [
                for (var i = 0; i < validation.executionOrder.length; i++)
                  () {
                    final id = validation.executionOrder[i];
                    final spec = validation.steps
                        .where((s) => s.id == id)
                        .firstOrNull;
                    final stepRes = result?.steps[id];
                    final safety = stepRes == null
                        ? 'pending'
                        : (stepRes.audit == null
                            ? 'utility'
                            : (stepRes.audit!.safeForAutomation
                                ? 'PASS'
                                : 'BLOCKED'));
                    return [
                      '${i + 1}',
                      id,
                      spec?.tool ?? '',
                      stepRes?.runId ?? '',
                      safety,
                    ];
                  }(),
              ],
              jsonPayload: {
                'recipe': _deepCopyMap(_recipe),
                if (result != null) 'result': result.toJson(),
              },
            ),
          ),
          sidebar: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Saved Recipes & Starters',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                initialValue: dropdownId,
                isExpanded: true,
                decoration: const InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final r in recipes)
                    DropdownMenuItem(
                      value: r.id,
                      child: Text(r.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (id) {
                  if (id == null) return;
                  final found = recipes.where((r) => r.id == id).firstOrNull;
                  if (found != null) _loadSavedIntoEditor(found);
                },
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  OutlinedButton.icon(
                    onPressed: _createNewRecipe,
                    icon: const Icon(Icons.add, size: 15),
                    label: const Text('New'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _saveCurrentRecipe,
                    icon: const Icon(Icons.save_outlined, size: 15),
                    label: const Text('Save'),
                  ),
                  IconButton(
                    tooltip: 'Delete recipe',
                    onPressed: _deleteCurrentRecipe,
                    icon: const Icon(Icons.delete_outline, size: 18),
                  ),
                ],
              ),
              const Divider(height: 22),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Recipe Name',
                  isDense: true,
                ),
                onChanged: (_) => _syncHeaderIntoRecipe(),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _asOfCtrl,
                decoration: const InputDecoration(
                  labelText: 'As-Of Cutoff (YYYY-MM)',
                  hintText: 'Optional (e.g. 2024-12)',
                  isDense: true,
                ),
                onChanged: (_) => _syncHeaderIntoRecipe(),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _seedCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Seed (deterministic)',
                  hintText: 'Optional (e.g. 42)',
                  isDense: true,
                ),
                onChanged: (_) => _syncHeaderIntoRecipe(),
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Halt on critical audit flag',
                  style: TextStyle(fontSize: 12.5),
                ),
                value: haltOnCritical,
                onChanged: (v) => setState(() => _recipe['haltOnCritical'] = v),
              ),
              const Divider(height: 20),
              FilledButton.icon(
                onPressed: _running ? null : _runPipeline,
                icon: _running
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow, size: 18),
                label: Text(_running ? 'Running DAG…' : 'Run Pipeline'),
              ),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: _showAddStepDialog,
                icon: const Icon(Icons.add_box_outlined, size: 16),
                label: const Text('Add Step'),
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: () {
                  _syncHeaderIntoRecipe();
                  _copyText('recipe JSON', _prettyJson.convert(_recipe));
                },
                icon: const Icon(Icons.data_object, size: 16),
                label: const Text('Copy Recipe JSON'),
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: _showPasteRecipeDialog,
                icon: const Icon(Icons.paste_outlined, size: 16),
                label: const Text('Paste Recipe / Token'),
              ),
              if (result != null) ...[
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed: () =>
                      _copyText('replay token', result.replayToken),
                  icon: const Icon(Icons.link, size: 16),
                  label: const Text('Copy z1: Replay Token'),
                ),
              ],
              const SizedBox(height: 6),
              TextButton.icon(
                onPressed: () async {
                  await _store.resetToStarters();
                  if (mounted) _loadSavedIntoEditor(_store.recipes.first);
                },
                icon: const Icon(Icons.restart_alt, size: 16),
                label: const Text('Reset Starter Templates'),
              ),
            ],
          ),
          sections: [
            if (!validation.isValid)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  border: Border.all(color: AppColors.negative),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, color: AppColors.negative, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'DAG Validation Error: ${validation.error}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.negative,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (_runError != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  border: Border.all(color: AppColors.warning),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Execution Error: $_runError',
                  style: TextStyle(fontSize: 12.5, color: AppColors.warning),
                ),
              ),
            ScorecardGrid(
              metrics: [
                ScorecardMetric(
                  title: 'Steps',
                  value: '${validation.steps.length}',
                  subtitle: '${validation.edges.length} edge(s) / binding(s)',
                ),
                ScorecardMetric(
                  title: 'DAG Status',
                  value: validation.isValid ? 'VALID' : 'ERROR',
                  subtitle: validation.isValid
                      ? 'Order: ${validation.executionOrder.join(' → ')}'
                      : 'Fix cycle or dangling ref',
                  valueColor:
                      validation.isValid ? AppColors.positive : AppColors.negative,
                ),
                ScorecardMetric(
                  title: 'Run Status',
                  value: result == null
                      ? 'READY'
                      : (result.halted ? 'HALTED' : 'DONE'),
                  subtitle: result == null
                      ? 'Click Run Pipeline'
                      : (result.halted
                          ? 'Stopped at ${result.haltedAtStep}'
                          : '${result.steps.length} step(s) finished'),
                  valueColor: result == null
                      ? AppColors.textSecondary
                      : (result.halted ? AppColors.negative : AppColors.positive),
                ),
                ScorecardMetric(
                  title: 'Replay Token',
                  value: result == null ? '—' : '${result.replayToken.length} ch',
                  subtitle: result == null
                      ? 'Generated after run'
                      : result.replayToken.substring(
                          0,
                          math.min(14, result.replayToken.length),
                        ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _buildCanvasCard(validation, result),
            if (selectedStep != null) ...[
              const SizedBox(height: 14),
              _buildStepInspectorCard(selectedStep),
            ],
            if (result != null) ...[
              const SizedBox(height: 14),
              _buildRunOutputCard(result),
            ],
          ],
        );
      },
    );
  }

  Widget _buildCanvasCard(
    PipelineValidationResult validation,
    PipelineRunResult? result,
  ) {
    final orderIndex = <String, int>{
      for (var i = 0; i < validation.executionOrder.length; i++)
        validation.executionOrder[i]: i + 1,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 4,
              children: [
                const Text(
                  'Visual DAG Canvas (Drag nodes · Scroll/pinch to zoom & pan)',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                Text(
                  'Solid arrow = \$ref binding · Dashed arrow = dependsOn',
                  style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              height: 360,
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(10),
              ),
              clipBehavior: Clip.antiAlias,
              child: InteractiveViewer(
                constrained: false,
                boundaryMargin: const EdgeInsets.all(160),
                minScale: 0.5,
                maxScale: 1.8,
                child: SizedBox(
                  width: _canvasW,
                  height: _canvasH,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _PipelineEdgePainter(
                            edges: validation.edges,
                            positions: _positions,
                            nodeW: _nodeW,
                            nodeH: _nodeH,
                            gridColor: AppColors.border.withValues(alpha: 0.35),
                            dataEdgeColor: AppColors.accent,
                            orderEdgeColor: AppColors.textSecondary,
                          ),
                        ),
                      ),
                      for (final step in validation.steps)
                        _buildNodeTile(
                          step: step,
                          orderRank: orderIndex[step.id],
                          stepResult: result?.steps[step.id],
                          isHaltedAt: result?.haltedAtStep == step.id,
                          isSelected: _selectedStepId == step.id,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNodeTile({
    required PipelineStepSpec step,
    required int? orderRank,
    required PipelineStepResult? stepResult,
    required bool isHaltedAt,
    required bool isSelected,
  }) {
    final pos = _positions[step.id] ?? const PipelineNodePos(40, 40);
    final isUtility = PipelineDagEngine.utilityTools.contains(step.tool);
    final badgeText = stepResult == null
        ? (isUtility ? 'UTILITY' : 'PENDING')
        : (stepResult.audit == null
            ? 'UTILITY'
            : (stepResult.audit!.safeForAutomation ? 'PASS' : 'BLOCKED'));
    final badgeColor = stepResult == null
        ? AppColors.textSecondary
        : (stepResult.audit == null
            ? AppColors.accent
            : (stepResult.audit!.safeForAutomation
                ? AppColors.positive
                : AppColors.negative));

    return Positioned(
      left: pos.x,
      top: pos.y,
      child: GestureDetector(
        onTap: () {
          setState(() {
            _selectedStepId = step.id;
            _syncSelectedStepInputsText();
          });
        },
        onPanUpdate: (details) {
          setState(() {
            final cur = _positions[step.id] ?? const PipelineNodePos(40, 40);
            _positions[step.id] = PipelineNodePos(
              (cur.x + details.delta.dx).clamp(0.0, _canvasW - _nodeW),
              (cur.y + details.delta.dy).clamp(0.0, _canvasH - _nodeH),
            );
          });
        },
        child: Container(
          width: _nodeW,
          height: _nodeH,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isHaltedAt
                  ? AppColors.negative
                  : (isSelected ? AppColors.accent : AppColors.border),
              width: isSelected || isHaltedAt ? 2 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.14),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  if (orderRank != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '#$orderRank',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.accent,
                        ),
                      ),
                    ),
                  Expanded(
                    child: Text(
                      step.id,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                step.tool,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontFamily: 'monospace',
                  color: AppColors.textSecondary,
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    badgeText,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: badgeColor,
                    ),
                  ),
                  Text(
                    stepResult?.runId != null
                        ? stepResult!.runId!.substring(
                            0,
                            math.min(8, stepResult.runId!.length),
                          )
                        : '${step.bindings.length} bind',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontFamily: 'monospace',
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepInspectorCard(Map<String, dynamic> step) {
    final stepId = (step['id'] as String?) ?? '';
    final tool = (step['tool'] as String?) ?? '';
    final otherIds = _rawSteps()
        .map((s) => (s['id'] as String?) ?? '')
        .where((id) => id.isNotEmpty && id != stepId)
        .toList();
    final deps = {
      if (step['dependsOn'] is List)
        for (final d in step['dependsOn'] as List)
          if (d is String) d,
    };
    final bindings = step['bindings'] is Map
        ? Map<String, dynamic>.from(step['bindings'] as Map)
        : const <String, dynamic>{};

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text(
                  'Selected Step: $stepId  ($tool)',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                TextButton.icon(
                  onPressed: _deleteSelectedStep,
                  icon: Icon(
                    Icons.delete_outline,
                    size: 16,
                    color: AppColors.negative,
                  ),
                  label: Text(
                    'Remove Step',
                    style: TextStyle(color: AppColors.negative),
                  ),
                ),
              ],
            ),
            if (otherIds.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text(
                'Order Dependencies (dependsOn):',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final other in otherIds)
                    FilterChip(
                      label: Text(other, style: const TextStyle(fontSize: 11.5)),
                      selected: deps.contains(other),
                      onSelected: (_) => _toggleDependency(stepId, other),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                r'$ref Output → Input Bindings:',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              for (final entry in bindings.entries)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${entry.key}  ←  ${jsonEncode(entry.value)}',
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove binding',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close, size: 15),
                        onPressed: () => _removeBinding(stepId, entry.key),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 170,
                    child: DropdownButtonFormField<String>(
                      initialValue: _bindSourceStep != null &&
                              otherIds.contains(_bindSourceStep)
                          ? _bindSourceStep
                          : otherIds.first,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'From Step',
                        isDense: true,
                      ),
                      items: [
                        for (final o in otherIds)
                          DropdownMenuItem(value: o, child: Text(o)),
                      ],
                      onChanged: (v) => setState(() => _bindSourceStep = v),
                    ),
                  ),
                  SizedBox(
                    width: 210,
                    child: TextField(
                      controller: _bindPathCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Source Path',
                        hintText: 'runId or outputs.x',
                        isDense: true,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 190,
                    child: TextField(
                      controller: _bindTargetCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Target Input Key',
                        hintText: 'e.g. socialSecurity.age',
                        isDense: true,
                      ),
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: _addBindingToSelectedStep,
                    child: const Text('Bind'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Step Inputs JSON:',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                FilledButton.tonal(
                  onPressed: _applyInputsJson,
                  child: const Text('Apply JSON'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _inputsCtrl,
              maxLines: 7,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                errorText: _inputsError,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRunOutputCard(PipelineRunResult result) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                const Text(
                  'Execution Audit & Combined RunMemoExporter Markdown',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                OutlinedButton.icon(
                  onPressed: () =>
                      _copyText('Markdown memo', result.memoMarkdown),
                  icon: const Icon(Icons.copy, size: 15),
                  label: const Text('Copy Memo Markdown'),
                ),
              ],
            ),
            if (result.halted && result.haltedReason != null) ...[
              const SizedBox(height: 8),
              Text(
                'Audit Halt: ${result.haltedReason}',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.negative,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final id in result.executionOrder)
                  if (result.steps[id] != null) _buildStepAuditChip(result.steps[id]!),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxHeight: 280),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  result.memoMarkdown,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepAuditChip(PipelineStepResult stepRes) {
    final audit = stepRes.audit;
    final Color color;
    final String label;
    if (stepRes.tool == 'cross_engine_sanity') {
      final disc = (stepRes.payload['discrepancies'] as List?)?.length ?? 0;
      color = disc == 0 ? AppColors.positive : AppColors.warning;
      label = '${stepRes.id}: sanity ($disc disc)';
    } else if (audit == null) {
      color = AppColors.accent;
      label = '${stepRes.id}: utility';
    } else if (audit.safeForAutomation) {
      color = audit.flags.isEmpty ? AppColors.positive : AppColors.warning;
      label = '${stepRes.id}: PASS (${audit.flags.length} flag)';
    } else {
      color = AppColors.negative;
      label = '${stepRes.id}: BLOCKED';
    }
    return Chip(
      avatar: Icon(Icons.verified_outlined, size: 15, color: color),
      label: Text(label, style: const TextStyle(fontSize: 11.5)),
      side: BorderSide(color: color),
    );
  }
}

class _PipelineEdgePainter extends CustomPainter {
  const _PipelineEdgePainter({
    required this.edges,
    required this.positions,
    required this.nodeW,
    required this.nodeH,
    required this.gridColor,
    required this.dataEdgeColor,
    required this.orderEdgeColor,
  });

  final List<PipelineDependencyEdge> edges;
  final Map<String, PipelineNodePos> positions;
  final double nodeW;
  final double nodeH;
  final Color gridColor;
  final Color dataEdgeColor;
  final Color orderEdgeColor;

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle dot grid background.
    final dotPaint = Paint()..color = gridColor;
    for (double x = 24; x < size.width; x += 32) {
      for (double y = 24; y < size.height; y += 32) {
        canvas.drawCircle(Offset(x, y), 1.0, dotPaint);
      }
    }

    for (final edge in edges) {
      final from = positions[edge.fromStep];
      final to = positions[edge.toStep];
      if (from == null || to == null) continue;

      final start = Offset(from.x + nodeW, from.y + nodeH / 2);
      final end = Offset(to.x, to.y + nodeH / 2);
      final dx = math.max(50.0, (end.dx - start.dx).abs() * 0.45);
      final c1 = Offset(start.dx + dx, start.dy);
      final c2 = Offset(end.dx - dx, end.dy);

      final color = edge.isDataBinding ? dataEdgeColor : orderEdgeColor;
      final paint = Paint()
        ..color = color
        ..strokeWidth = edge.isDataBinding ? 2.2 : 1.5
        ..style = PaintingStyle.stroke;

      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);

      if (edge.isDataBinding) {
        canvas.drawPath(path, paint);
      } else {
        for (final metric in path.computeMetrics()) {
          double d = 0;
          while (d < metric.length) {
            final next = math.min(d + 6, metric.length);
            canvas.drawPath(metric.extractPath(d, next), paint);
            d += 11;
          }
        }
      }

      // Arrowhead at target port.
      final arrowPaint = Paint()
        ..color = color
        ..style = PaintingStyle.fill;
      final arrow = Path()
        ..moveTo(end.dx, end.dy)
        ..lineTo(end.dx - 8, end.dy - 5)
        ..lineTo(end.dx - 8, end.dy + 5)
        ..close();
      canvas.drawPath(arrow, arrowPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _PipelineEdgePainter old) => true;
}

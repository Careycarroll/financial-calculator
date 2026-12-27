import 'dart:convert';

import '../models/assumption_auditor.dart';
import '../models/compact_token_codec.dart';
import '../models/cross_engine_sanity.dart';
import '../models/engine_execution_limits.dart';
import '../models/run_diff.dart';
import '../models/run_memo_exporter.dart';
import '../models/tool_io_envelope.dart';
import '../models/tool_schema_registry.dart';

/// Parsed step descriptor from a `schemaVersion: 1` pipeline recipe.
class PipelineStepSpec {
  final String id;
  final String tool;
  final Map<String, dynamic> inputs;
  final Map<String, dynamic> bindings;
  final List<String> dependsOn;

  const PipelineStepSpec({
    required this.id,
    required this.tool,
    this.inputs = const {},
    this.bindings = const {},
    this.dependsOn = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'tool': tool,
        'inputs': inputs,
        if (bindings.isNotEmpty) 'bindings': bindings,
        if (dependsOn.isNotEmpty) 'dependsOn': dependsOn,
      };
}

/// Directed dependency edge derived from `dependsOn` or `{"$ref": ...}` links.
class PipelineDependencyEdge {
  final String fromStep;
  final String toStep;
  final String? refPath;
  final String? targetKey;

  const PipelineDependencyEdge({
    required this.fromStep,
    required this.toStep,
    this.refPath,
    this.targetKey,
  });

  bool get isDataBinding => refPath != null && refPath!.isNotEmpty;
}

/// Validation result for a pipeline recipe DAG (without executing steps).
class PipelineValidationResult {
  final List<PipelineStepSpec> steps;
  final List<String> executionOrder;
  final List<PipelineDependencyEdge> edges;
  final String? error;

  const PipelineValidationResult({
    this.steps = const [],
    this.executionOrder = const [],
    this.edges = const [],
    this.error,
  });

  bool get isValid => error == null;
}

/// Output produced by executing a single engine or utility step.
class PipelineStepResult {
  final String id;
  final String tool;
  final String? runId;
  final Map<String, dynamic> payload;
  final ToolIoEnvelope? envelope;
  final AuditReport? audit;
  final String? memoMarkdown;

  const PipelineStepResult({
    required this.id,
    required this.tool,
    this.runId,
    required this.payload,
    this.envelope,
    this.audit,
    this.memoMarkdown,
  });

  Map<String, dynamic> toContextMap() => {
        'id': id,
        'tool': tool,
        if (runId != null) 'runId': runId,
        if (envelope != null) 'envelope': envelope!.toJson(),
        if (envelope != null) 'inputs': envelope!.inputs,
        if (envelope?.outputs != null) 'outputs': envelope!.outputs,
        if (audit != null) 'audit': audit!.toJson(),
        if (memoMarkdown != null) 'memoMarkdown': memoMarkdown,
        'payload': payload,
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'tool': tool,
        if (runId != null) 'runId': runId,
        if (audit != null) 'safeForAutomation': audit!.safeForAutomation,
        if (audit != null) 'audit': audit!.toJson(),
        if (envelope != null) 'envelope': envelope!.toJson(),
        'payload': payload,
      };
}

/// Combined result returned after executing (or halting) a pipeline recipe.
class PipelineRunResult {
  final String? name;
  final int schemaVersion;
  final String? asOfDate;
  final int? seed;
  final bool halted;
  final String? haltedAtStep;
  final String? haltedReason;
  final List<String> executionOrder;
  final Map<String, String> stepRunIds;
  final Map<String, PipelineStepResult> steps;
  final String memoMarkdown;
  final String replayToken;

  const PipelineRunResult({
    this.name,
    required this.schemaVersion,
    this.asOfDate,
    this.seed,
    required this.halted,
    this.haltedAtStep,
    this.haltedReason,
    required this.executionOrder,
    required this.stepRunIds,
    required this.steps,
    required this.memoMarkdown,
    required this.replayToken,
  });

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        if (name != null) 'name': name,
        if (asOfDate != null) 'asOfDate': asOfDate,
        if (seed != null) 'seed': seed,
        'halted': halted,
        if (haltedAtStep != null) 'haltedAtStep': haltedAtStep,
        if (haltedReason != null) 'haltedReason': haltedReason,
        'executionOrder': executionOrder,
        'stepRunIds': stepRunIds,
        'steps': {
          for (final entry in steps.entries) entry.key: entry.value.toJson(),
        },
        'memoMarkdown': memoMarkdown,
        'replayToken': replayToken,
      };
}

/// Callback invoked by [PipelineDagEngine] for each calculation-engine step.
typedef PipelineEngineExecutor = Future<PipelineStepResult> Function({
  required String stepId,
  required String tool,
  required Map<String, dynamic> inputs,
  required String? asOfDate,
  required int? seed,
});

/// Pure-Dart declarative JSON recipe DAG validator and executor shared across
/// CLI/MCP (`cli/pipeline_runner.dart`) and the Flutter Pipeline Studio
/// (`screens/pipeline_canvas_screen.dart`). Zero `dart:io` or Flutter imports.
class PipelineDagEngine {
  static const int supportedSchemaVersion = 1;
  static const int maxSteps = 25;

  static const Set<String> utilityTools = {
    'audit_envelope',
    'diff_runs',
    'cross_engine_sanity',
    'render_memo',
  };

  static final Set<String> engineTools = {
    for (final spec in kHeadlessToolSpecs)
      if (kToolExampleInputs.containsKey(spec.toolId) &&
          spec.toolId != 'efficient_frontier' &&
          spec.toolId != 'hypothesis_journal')
        spec.toolId,
  };

  static final Set<String> _allHeadlessToolIds = {
    for (final spec in kHeadlessToolSpecs) spec.toolId,
  };

  final PipelineEngineExecutor executeEngine;
  final EngineExecutionLimits limits;

  PipelineDagEngine({
    required this.executeEngine,
    this.limits = EngineExecutionLimits.defaults,
  });

  /// Parses, validates, topologically orders, and extracts graph edges for
  /// [recipe] without executing any calculation step.
  static PipelineValidationResult validateRecipe(Map<String, dynamic> recipe) {
    try {
      final versionRaw = recipe['schemaVersion'];
      final schemaVersion =
          versionRaw is num ? versionRaw.toInt() : supportedSchemaVersion;
      if (schemaVersion != supportedSchemaVersion) {
        throw FormatException(
          'Unsupported pipeline schemaVersion "$versionRaw"; expected $supportedSchemaVersion.',
        );
      }

      final rawSteps = recipe['steps'];
      if (rawSteps is! List || rawSteps.isEmpty) {
        throw const FormatException(
          'Pipeline recipe must include a non-empty "steps" array.',
        );
      }
      if (rawSteps.length > maxSteps) {
        throw FormatException(
          'Pipeline has ${rawSteps.length} steps; maximum allowed is $maxSteps.',
        );
      }

      final parsedSteps = _parseSteps(rawSteps);
      final edges = _extractEdges(parsedSteps);
      final order = _topologicalSort(parsedSteps);
      return PipelineValidationResult(
        steps: parsedSteps,
        executionOrder: order,
        edges: edges,
      );
    } on FormatException catch (e) {
      // Best-effort step/edge parsing so the UI can still render broken graphs.
      final rawSteps = recipe['steps'];
      final bestEffortSteps = <PipelineStepSpec>[];
      if (rawSteps is List) {
        for (var i = 0; i < rawSteps.length; i++) {
          final item = rawSteps[i];
          if (item is! Map) continue;
          final id = (item['id'] as String?)?.trim() ?? 'step_$i';
          final tool = (item['tool'] as String?)?.trim() ?? 'unknown';
          bestEffortSteps.add(
            PipelineStepSpec(
              id: id,
              tool: tool,
              inputs: item['inputs'] is Map
                  ? Map<String, dynamic>.from(item['inputs'] as Map)
                  : const {},
              bindings: item['bindings'] is Map
                  ? Map<String, dynamic>.from(item['bindings'] as Map)
                  : const {},
              dependsOn: [
                if (item['dependsOn'] is List)
                  for (final d in item['dependsOn'] as List)
                    if (d is String && d.trim().isNotEmpty) d.trim(),
              ],
            ),
          );
        }
      }
      final validIds = {for (final s in bestEffortSteps) s.id};
      final bestEffortEdges = <PipelineDependencyEdge>[];
      for (final s in bestEffortSteps) {
        for (final dep in s.dependsOn) {
          if (validIds.contains(dep)) {
            bestEffortEdges.add(
              PipelineDependencyEdge(fromStep: dep, toStep: s.id),
            );
          }
        }
        try {
          _collectBindingEdges(s.inputs, s.id, null, bestEffortEdges, validIds);
          for (final entry in s.bindings.entries) {
            _collectBindingEdges(
              entry.value,
              s.id,
              entry.key,
              bestEffortEdges,
              validIds,
            );
          }
        } catch (_) {}
      }
      return PipelineValidationResult(
        steps: bestEffortSteps,
        edges: bestEffortEdges,
        error: e.message,
      );
    }
  }

  /// Validates and executes a declarative recipe JSON map.
  Future<PipelineRunResult> execute(
    Map<String, dynamic> recipe, {
    String? asOfDateOverride,
    int? seedOverride,
    bool? haltOnCriticalOverride,
  }) async {
    final versionRaw = recipe['schemaVersion'];
    final schemaVersion =
        versionRaw is num ? versionRaw.toInt() : supportedSchemaVersion;
    if (schemaVersion != supportedSchemaVersion) {
      throw FormatException(
        'Unsupported pipeline schemaVersion "$versionRaw"; expected $supportedSchemaVersion.',
      );
    }

    final rawSteps = recipe['steps'];
    if (rawSteps is! List || rawSteps.isEmpty) {
      throw const FormatException(
        'Pipeline recipe must include a non-empty "steps" array.',
      );
    }
    if (rawSteps.length > maxSteps) {
      throw FormatException(
        'Pipeline has ${rawSteps.length} steps; maximum allowed is $maxSteps.',
      );
    }

    final parsedSteps = _parseSteps(rawSteps);
    final orderedIds = _topologicalSort(parsedSteps);
    final stepById = {for (final s in parsedSteps) s.id: s};

    final recipeName = (recipe['name'] as String?)?.trim();
    final effectiveName =
        (recipeName != null && recipeName.isNotEmpty) ? recipeName : null;
    final effectiveAsOf =
        _nonEmpty(asOfDateOverride) ?? _nonEmpty(recipe['asOfDate'] as String?);
    final effectiveSeed = seedOverride ?? (recipe['seed'] as num?)?.toInt();
    final haltOnCritical =
        haltOnCriticalOverride ?? (recipe['haltOnCritical'] as bool? ?? true);

    final canonicalRecipe = <String, dynamic>{
      'schemaVersion': schemaVersion,
      'name': ?effectiveName,
      'asOfDate': ?effectiveAsOf,
      'seed': ?effectiveSeed,
      'haltOnCritical': haltOnCritical,
      'steps': [for (final s in parsedSteps) s.toJson()],
    };
    final replayToken = encodeCompactTokenPayload(
      ToolIoEnvelope.canonicalJsonEncode(canonicalRecipe),
    );

    final completed = <String, PipelineStepResult>{};
    final context = <String, Map<String, dynamic>>{};
    final stepRunIds = <String, String>{};
    final executedOrder = <String>[];
    var halted = false;
    String? haltedAtStep;
    String? haltedReason;

    for (final stepId in orderedIds) {
      final step = stepById[stepId]!;
      final resolvedInputs = _resolveStepInputs(step, context);
      executedOrder.add(step.id);

      if (_allHeadlessToolIds.contains(step.tool) &&
          !utilityTools.contains(step.tool)) {
        _enforceInputLimits(step.id, resolvedInputs);
        final stepSeed =
            (resolvedInputs['seed'] as num?)?.toInt() ?? effectiveSeed;
        if (stepSeed != null && !resolvedInputs.containsKey('seed')) {
          resolvedInputs['seed'] = stepSeed;
        }
        final stepAsOf =
            _nonEmpty(resolvedInputs['asOfDate'] as String?) ?? effectiveAsOf;
        final res = await executeEngine(
          stepId: step.id,
          tool: step.tool,
          inputs: resolvedInputs,
          asOfDate: stepAsOf,
          seed: stepSeed,
        );
        completed[step.id] = res;
        context[step.id] = res.toContextMap();
        if (res.runId != null && res.runId!.isNotEmpty) {
          stepRunIds[step.id] = res.runId!;
        }

        if (haltOnCritical &&
            res.audit != null &&
            !res.audit!.safeForAutomation) {
          final criticalCodes = res.audit!.flags
              .where((f) => f.severity == AuditSeverity.critical)
              .map((f) => f.code)
              .join(', ');
          halted = true;
          haltedAtStep = step.id;
          haltedReason =
              'Step "${step.id}" (${step.tool}) raised critical audit flag(s): $criticalCodes';
          break;
        }
      } else if (utilityTools.contains(step.tool)) {
        final utilityPayload = _runUtilityStep(
          step.tool,
          resolvedInputs,
          completed,
        );
        final res = PipelineStepResult(
          id: step.id,
          tool: step.tool,
          runId: utilityPayload['runId'] as String?,
          payload: utilityPayload,
          memoMarkdown: utilityPayload['memoMarkdown'] as String?,
        );
        completed[step.id] = res;
        context[step.id] = res.toContextMap();
      } else {
        throw FormatException(
          'Step "${step.id}" references unsupported tool "${step.tool}".',
        );
      }
    }

    final memoMarkdown = _renderCombinedMemo(
      name: effectiveName,
      asOfDate: effectiveAsOf,
      seed: effectiveSeed,
      halted: halted,
      haltedAtStep: haltedAtStep,
      haltedReason: haltedReason,
      executedOrder: executedOrder,
      steps: completed,
      replayToken: replayToken,
    );

    return PipelineRunResult(
      name: effectiveName,
      schemaVersion: schemaVersion,
      asOfDate: effectiveAsOf,
      seed: effectiveSeed,
      halted: halted,
      haltedAtStep: haltedAtStep,
      haltedReason: haltedReason,
      executionOrder: executedOrder,
      stepRunIds: stepRunIds,
      steps: completed,
      memoMarkdown: memoMarkdown,
      replayToken: replayToken,
    );
  }

  /// Decodes a compact `z1:`/`j1:` recipe token produced by [execute].
  static Map<String, dynamic> decodeRecipeToken(String token) {
    final raw = jsonDecode(decodeCompactTokenPayload(token.trim()));
    if (raw is! Map || raw['steps'] is! List) {
      throw const FormatException('Token does not contain a pipeline recipe.');
    }
    return Map<String, dynamic>.from(raw);
  }

  static List<PipelineStepSpec> _parseSteps(List<dynamic> rawSteps) {
    final seenIds = <String>{};
    final out = <PipelineStepSpec>[];
    for (var i = 0; i < rawSteps.length; i++) {
      final raw = rawSteps[i];
      if (raw is! Map) {
        throw FormatException('Step at index $i must be a JSON object.');
      }
      final m = Map<String, dynamic>.from(raw);
      final id = (m['id'] as String?)?.trim() ?? '';
      if (id.isEmpty) {
        throw FormatException('Step at index $i is missing a non-empty "id".');
      }
      if (!seenIds.add(id)) {
        throw FormatException('Duplicate pipeline step id "$id".');
      }
      final tool = (m['tool'] as String?)?.trim() ?? '';
      if (tool.isEmpty) {
        throw FormatException('Step "$id" is missing a non-empty "tool".');
      }
      if (!_allHeadlessToolIds.contains(tool) && !utilityTools.contains(tool)) {
        throw FormatException(
          'Step "$id" references unknown or unsupported tool "$tool".',
        );
      }
      final rawInputs = m['inputs'];
      final inputs = rawInputs is Map
          ? Map<String, dynamic>.from(rawInputs)
          : const <String, dynamic>{};
      final rawBindings = m['bindings'];
      final bindings = rawBindings is Map
          ? Map<String, dynamic>.from(rawBindings)
          : const <String, dynamic>{};
      final rawDepends = m['dependsOn'];
      final dependsOn = <String>[
        if (rawDepends is List)
          for (final d in rawDepends)
            if (d is String && d.trim().isNotEmpty) d.trim(),
      ];
      out.add(
        PipelineStepSpec(
          id: id,
          tool: tool,
          inputs: inputs,
          bindings: bindings,
          dependsOn: dependsOn,
        ),
      );
    }
    return out;
  }

  static List<PipelineDependencyEdge> _extractEdges(
    List<PipelineStepSpec> steps,
  ) {
    final ids = {for (final s in steps) s.id};
    final edges = <PipelineDependencyEdge>[];
    for (final s in steps) {
      for (final dep in s.dependsOn) {
        edges.add(PipelineDependencyEdge(fromStep: dep, toStep: s.id));
      }
      _collectBindingEdges(s.inputs, s.id, null, edges, ids);
      for (final entry in s.bindings.entries) {
        _collectBindingEdges(entry.value, s.id, entry.key, edges, ids);
      }
    }
    return edges;
  }

  static void _collectBindingEdges(
    Object? value,
    String toStep,
    String? targetKey,
    List<PipelineDependencyEdge> edges,
    Set<String> validIds,
  ) {
    if (value is Map) {
      if (value.length == 1 && value.containsKey(r'$ref')) {
        final ref = value[r'$ref'];
        if (ref is String) {
          final parsed = _parseRef(ref, toStep);
          if (validIds.contains(parsed.stepId)) {
            edges.add(
              PipelineDependencyEdge(
                fromStep: parsed.stepId,
                toStep: toStep,
                refPath: parsed.path.join('.'),
                targetKey: targetKey,
              ),
            );
          }
        }
        return;
      }
      for (final entry in value.entries) {
        _collectBindingEdges(
          entry.value,
          toStep,
          targetKey ?? entry.key.toString(),
          edges,
          validIds,
        );
      }
    } else if (value is List) {
      for (final item in value) {
        _collectBindingEdges(item, toStep, targetKey, edges, validIds);
      }
    }
  }

  static List<String> _topologicalSort(List<PipelineStepSpec> steps) {
    final orderIndex = <String, int>{
      for (var i = 0; i < steps.length; i++) steps[i].id: i,
    };
    final inDegree = <String, int>{for (final s in steps) s.id: 0};
    final dependents = <String, Set<String>>{
      for (final s in steps) s.id: <String>{},
    };

    for (final step in steps) {
      final deps = <String>{...step.dependsOn};
      _collectRefs(step.inputs, step.id, deps);
      _collectRefs(step.bindings, step.id, deps);

      for (final dep in deps) {
        if (dep == step.id) {
          throw FormatException(
            'Cycle detected: step "${step.id}" references itself.',
          );
        }
        if (!orderIndex.containsKey(dep)) {
          throw FormatException(
            'Step "${step.id}" references unknown step "$dep".',
          );
        }
        if (dependents[dep]!.add(step.id)) {
          inDegree[step.id] = inDegree[step.id]! + 1;
        }
      }
    }

    final ready = <String>[
      for (final s in steps)
        if (inDegree[s.id] == 0) s.id,
    ];
    final sorted = <String>[];

    while (ready.isNotEmpty) {
      ready.sort((a, b) => orderIndex[a]!.compareTo(orderIndex[b]!));
      final current = ready.removeAt(0);
      sorted.add(current);
      for (final next in dependents[current]!) {
        final remaining = inDegree[next]! - 1;
        inDegree[next] = remaining;
        if (remaining == 0) ready.add(next);
      }
    }

    if (sorted.length != steps.length) {
      final stuck = [
        for (final s in steps)
          if (!sorted.contains(s.id)) s.id,
      ];
      throw FormatException(
        'Cycle detected in pipeline DAG involving step(s): ${stuck.join(', ')}.',
      );
    }
    return sorted;
  }

  static void _collectRefs(Object? value, String stepId, Set<String> deps) {
    if (value is Map) {
      if (value.length == 1 && value.containsKey(r'$ref')) {
        final ref = value[r'$ref'];
        if (ref is! String) {
          throw FormatException(
            'Step "$stepId" has non-string "\$ref" binding.',
          );
        }
        deps.add(_parseRef(ref, stepId).stepId);
        return;
      }
      for (final v in value.values) {
        _collectRefs(v, stepId, deps);
      }
    } else if (value is List) {
      for (final item in value) {
        _collectRefs(item, stepId, deps);
      }
    }
  }

  static ({String stepId, List<String> path}) _parseRef(
    String ref,
    String fromStep,
  ) {
    final trimmed = ref.trim();
    final parts = trimmed.split('.');
    if (parts.length < 3 || parts[0] != 'steps' || parts[1].isEmpty) {
      throw FormatException(
        'Step "$fromStep" has invalid \$ref "$ref"; expected "steps.<stepId>.<field>".',
      );
    }
    return (stepId: parts[1], path: parts.sublist(2));
  }

  Map<String, dynamic> _resolveStepInputs(
    PipelineStepSpec step,
    Map<String, Map<String, dynamic>> context,
  ) {
    final base = _resolveValue(step.inputs, step.id, context);
    final merged = base is Map
        ? Map<String, dynamic>.from(base)
        : <String, dynamic>{};

    for (final entry in step.bindings.entries) {
      final resolved = _resolveValue(entry.value, step.id, context);
      _setDotPath(merged, entry.key, resolved);
    }
    return merged;
  }

  Object? _resolveValue(
    Object? value,
    String stepId,
    Map<String, Map<String, dynamic>> context,
  ) {
    if (value is Map) {
      if (value.length == 1 && value.containsKey(r'$ref')) {
        final ref = value[r'$ref'] as String;
        final parsed = _parseRef(ref, stepId);
        final root = context[parsed.stepId];
        if (root == null) {
          throw FormatException(
            'Step "$stepId" cannot resolve \$ref "$ref": step "${parsed.stepId}" has not produced outputs.',
          );
        }
        return _readPath(root, parsed.path, stepId, ref);
      }
      return {
        for (final entry in value.entries)
          entry.key.toString(): _resolveValue(entry.value, stepId, context),
      };
    }
    if (value is List) {
      return [
        for (final item in value) _resolveValue(item, stepId, context),
      ];
    }
    return value;
  }

  Object? _readPath(
    Object? root,
    List<String> segments,
    String stepId,
    String rawRef,
  ) {
    Object? cur = root;
    for (final seg in segments) {
      if (cur is Map) {
        if (!cur.containsKey(seg)) {
          throw FormatException(
            'Step "$stepId" cannot resolve \$ref "$rawRef": missing key "$seg".',
          );
        }
        cur = cur[seg];
      } else if (cur is List) {
        final idx = int.tryParse(seg);
        if (idx == null || idx < 0 || idx >= cur.length) {
          throw FormatException(
            'Step "$stepId" cannot resolve \$ref "$rawRef": invalid list index "$seg".',
          );
        }
        cur = cur[idx];
      } else {
        throw FormatException(
          'Step "$stepId" cannot resolve \$ref "$rawRef": segment "$seg" traverses a non-container value.',
        );
      }
    }
    return cur;
  }

  void _setDotPath(Map<String, dynamic> target, String dotPath, Object? value) {
    final parts = dotPath.split('.').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) {
      throw const FormatException('Binding target key must not be empty.');
    }
    var cur = target;
    for (var i = 0; i < parts.length - 1; i++) {
      final seg = parts[i];
      final existing = cur[seg];
      if (existing is Map<String, dynamic>) {
        cur = existing;
      } else if (existing is Map) {
        final copy = Map<String, dynamic>.from(existing);
        cur[seg] = copy;
        cur = copy;
      } else {
        final created = <String, dynamic>{};
        cur[seg] = created;
        cur = created;
      }
    }
    cur[parts.last] = value;
  }

  void _enforceInputLimits(String stepId, Map<String, dynamic> inputs) {
    final sims = inputs['simulations'];
    if (sims is num) {
      limits.enforceSimulations(sims.toInt(), field: 'steps.$stepId.simulations');
    }
    final iters = inputs['maxIterations'];
    if (iters is num) {
      limits.enforceIterations(
        iters.toInt(),
        field: 'steps.$stepId.maxIterations',
      );
    }
    final tickers = inputs['tickers'];
    if (tickers is List && tickers.isNotEmpty) {
      limits.enforceAssets(tickers.length, field: 'steps.$stepId.tickers');
    }
  }

  Map<String, dynamic> _runUtilityStep(
    String tool,
    Map<String, dynamic> inputs,
    Map<String, PipelineStepResult> completed,
  ) {
    switch (tool) {
      case 'audit_envelope':
        final env = _decodeEnvelopeOrToken(
          envelopeJson: inputs['envelope'] is Map
              ? Map<String, dynamic>.from(inputs['envelope'] as Map)
              : null,
          token: inputs['token'] as String?,
        );
        final report = AssumptionAuditor.audit(env);
        return {
          'tool': env.tool,
          'runId': env.runId,
          'asOfDate': env.asOfDate,
          'audit': report.toJson(),
        };
      case 'diff_runs':
        final beforeRaw = inputs['before'];
        final afterRaw = inputs['after'];
        if (beforeRaw is! Map || afterRaw is! Map) {
          throw const FormatException(
            'diff_runs step requires object "before" and "after" bindings.',
          );
        }
        final before =
            ToolIoEnvelope.fromJson(Map<String, dynamic>.from(beforeRaw));
        final after =
            ToolIoEnvelope.fromJson(Map<String, dynamic>.from(afterRaw));
        final diff = RunDiff.compare(before, after);
        Map<String, dynamic> deltaJson(FieldDelta d) => {
              'key': d.key,
              'before': d.before,
              'after': d.after,
              if (d.numericDelta != null) 'numericDelta': d.numericDelta,
            };
        return {
          'tool': diff.tool,
          'beforeRunId': diff.beforeRunId,
          'afterRunId': diff.afterRunId,
          'hasChanges': diff.hasChanges,
          'inputChanges': [for (final d in diff.inputChanges) deltaJson(d)],
          'outputChanges': [for (final d in diff.outputChanges) deltaJson(d)],
          'warningsAdded': diff.warningsAdded,
          'warningsRemoved': diff.warningsRemoved,
        };
      case 'cross_engine_sanity':
        final rawEnvelopes = inputs['envelopes'];
        final rawList = rawEnvelopes is List
            ? rawEnvelopes
            : [
                for (final res in completed.values)
                  if (res.envelope != null) res.envelope!.toJson(),
              ];
        if (rawList.length < 2) {
          throw const FormatException(
            'cross_engine_sanity step requires at least 2 envelopes.',
          );
        }
        final envelopes = <ToolIoEnvelope>[];
        for (final item in rawList) {
          if (item is String && item.trim().isNotEmpty) {
            envelopes.add(ToolIoEnvelope.decodeCompactToken(item.trim()));
          } else if (item is Map) {
            envelopes.add(
              ToolIoEnvelope.fromJson(Map<String, dynamic>.from(item)),
            );
          } else {
            throw const FormatException(
              'Each item in "envelopes" must be a ToolIoEnvelope object or compact token string.',
            );
          }
        }
        final rawTols = inputs['tolerances'];
        Map<String, double>? tolerances;
        if (rawTols is Map) {
          tolerances = {
            for (final e in rawTols.entries)
              if (e.value is num) e.key.toString(): (e.value as num).toDouble(),
          };
        }
        return CrossEngineSanity.compare(
          envelopes,
          tolerances: tolerances,
        ).toJson();
      case 'render_memo':
        final env = _decodeEnvelopeOrToken(
          envelopeJson: inputs['envelope'] is Map
              ? Map<String, dynamic>.from(inputs['envelope'] as Map)
              : null,
          token: inputs['token'] as String?,
        );
        final report = AssumptionAuditor.audit(env);
        return {
          'tool': env.tool,
          'runId': env.runId,
          'audit': report.toJson(),
          'memoMarkdown': RunMemoExporter.toMarkdown(env, auditReport: report),
        };
      default:
        throw FormatException('Unsupported utility step "$tool".');
    }
  }

  static ToolIoEnvelope _decodeEnvelopeOrToken({
    Map<String, dynamic>? envelopeJson,
    String? token,
  }) {
    if (token != null && token.trim().isNotEmpty) {
      return ToolIoEnvelope.decodeCompactToken(token.trim());
    }
    if (envelopeJson != null) {
      return ToolIoEnvelope.fromJson(envelopeJson);
    }
    throw const FormatException('Provide either "envelope" JSON or "token".');
  }

  String _renderCombinedMemo({
    String? name,
    String? asOfDate,
    int? seed,
    required bool halted,
    String? haltedAtStep,
    String? haltedReason,
    required List<String> executedOrder,
    required Map<String, PipelineStepResult> steps,
    required String replayToken,
  }) {
    final buf = StringBuffer()
      ..writeln('# Pipeline Report: ${name ?? 'Declarative Recipe'}')
      ..writeln()
      ..writeln('| Field | Value |')
      ..writeln('| --- | --- |')
      ..writeln('| As-Of Cutoff | `${asOfDate ?? 'live (latest)'}` |')
      ..writeln('| Seed | `${seed ?? 'default'}` |')
      ..writeln(
        '| Status | ${halted ? 'HALTED at `$haltedAtStep`' : 'COMPLETED'} |',
      )
      ..writeln('| Steps Executed | ${steps.length} |')
      ..writeln();

    if (halted && haltedReason != null) {
      buf
        ..writeln('> **Audit Halt:** $haltedReason')
        ..writeln();
    }

    buf
      ..writeln('## Step Summary')
      ..writeln()
      ..writeln('| Step | Tool | Run ID | Safety |')
      ..writeln('| --- | --- | --- | --- |');
    for (final stepId in executedOrder) {
      final res = steps[stepId];
      if (res == null) continue;
      final safety = res.audit == null
          ? 'utility'
          : (res.audit!.safeForAutomation ? 'PASS' : 'BLOCKED');
      buf.writeln(
        '| `${res.id}` | `${res.tool}` | `${res.runId ?? '-'}` | $safety |',
      );
    }
    buf.writeln();

    for (final stepId in executedOrder) {
      final res = steps[stepId];
      if (res == null) continue;
      buf.writeln('---');
      buf.writeln();
      if (res.envelope != null) {
        buf.writeln(
          RunMemoExporter.toMarkdown(
            res.envelope!,
            title: 'Step `${res.id}` — `${res.tool}`',
            auditReport: res.audit,
            includeToken: false,
          ),
        );
      } else if (res.tool == 'cross_engine_sanity') {
        final discrepancies = res.payload['discrepancies'] as List? ?? const [];
        buf
          ..writeln('## Step `${res.id}` — `cross_engine_sanity`')
          ..writeln()
          ..writeln(
            '- Comparisons Run: `${res.payload['comparisonsRun'] ?? 0}`',
          )
          ..writeln('- Discrepancies: `${discrepancies.length}`')
          ..writeln();
      } else if (res.memoMarkdown != null) {
        buf
          ..writeln(res.memoMarkdown!)
          ..writeln();
      } else {
        buf
          ..writeln('## Step `${res.id}` — `${res.tool}`')
          ..writeln()
          ..writeln('Completed utility step.')
          ..writeln();
      }
    }

    buf
      ..writeln('---')
      ..writeln()
      ..writeln('## Pipeline Replay Token')
      ..writeln()
      ..writeln('```')
      ..writeln(replayToken)
      ..writeln('```');
    return buf.toString();
  }

  static String? _nonEmpty(String? v) {
    if (v == null) return null;
    final t = v.trim();
    return t.isEmpty ? null : t;
  }
}

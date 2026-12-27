import '../engine/pipeline_dag_engine.dart';
import '../models/engine_execution_limits.dart';
import 'tool_runner.dart';

export '../engine/pipeline_dag_engine.dart'
    show
        PipelineDagEngine,
        PipelineDependencyEdge,
        PipelineRunResult,
        PipelineStepResult,
        PipelineStepSpec,
        PipelineValidationResult;

/// Pure-Dart CLI/MCP wrapper executing declarative JSON recipe DAGs over
/// [HeadlessToolRunner] (#318). Core DAG logic lives in [PipelineDagEngine]
/// so Flutter Web/Desktop Pipeline Studio shares the exact same engine.
class PipelineRunner {
  static const int supportedSchemaVersion =
      PipelineDagEngine.supportedSchemaVersion;
  static const int maxSteps = PipelineDagEngine.maxSteps;

  final HeadlessToolRunner runner;
  final EngineExecutionLimits limits;

  PipelineRunner({
    required this.runner,
    this.limits = EngineExecutionLimits.defaults,
  });

  Future<PipelineRunResult> execute(
    Map<String, dynamic> recipe, {
    String? asOfDateOverride,
    int? seedOverride,
    bool? haltOnCriticalOverride,
  }) {
    final dag = PipelineDagEngine(
      limits: limits,
      executeEngine: ({
        required stepId,
        required tool,
        required inputs,
        required asOfDate,
        required seed,
      }) async {
        final runResult = await runner.run(
          tool,
          inputs: inputs,
          asOfDateOverride: asOfDate,
          includeMemo: true,
        );
        final env = runResult.envelope;
        return PipelineStepResult(
          id: stepId,
          tool: tool,
          runId: env.runId,
          payload: runResult.toJson(),
          envelope: env,
          audit: runResult.audit,
          memoMarkdown: runResult.memoMarkdown,
        );
      },
    );
    return dag.execute(
      recipe,
      asOfDateOverride: asOfDateOverride,
      seedOverride: seedOverride,
      haltOnCriticalOverride: haltOnCriticalOverride,
    );
  }

  /// Decodes a compact `z1:`/`j1:` recipe token produced by [execute].
  static Map<String, dynamic> decodeRecipeToken(String token) =>
      PipelineDagEngine.decodeRecipeToken(token);
}

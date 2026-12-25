import 'run_diff.dart';
import 'run_memo_exporter.dart';
import 'tool_io_envelope.dart';

/// A single immutable branch inside a [WhatIfSandbox].
class SandboxBranch {
  final String id;
  final String name;
  final ToolIoEnvelope envelope;
  final bool isBase;
  final String? note;

  const SandboxBranch({
    required this.id,
    required this.name,
    required this.envelope,
    this.isBase = false,
    this.note,
  });

  SandboxBranch copyWith({
    String? name,
    ToolIoEnvelope? envelope,
    String? note,
  }) =>
      SandboxBranch(
        id: id,
        name: name ?? this.name,
        envelope: envelope ?? this.envelope,
        isBase: isBase,
        note: note ?? this.note,
      );
}

/// Non-destructive what-if sandbox (#248) that forks a baseline
/// [ToolIoEnvelope] into parallel scenario branches (e.g., Base Case,
/// Early Retirement, Bear Case) and compares them via [RunDiff] and
/// [RunMemoExporter].
class WhatIfSandbox {
  final String tool;
  final List<SandboxBranch> branches;
  int _nextId;

  WhatIfSandbox._({
    required this.tool,
    required this.branches,
    required this._nextId,
  });

  /// Creates a new sandbox anchored by [baseEnvelope].
  factory WhatIfSandbox.fromBase(
    ToolIoEnvelope baseEnvelope, {
    String baseName = 'Base Case',
    String? note,
  }) {
    return WhatIfSandbox._(
      tool: baseEnvelope.tool,
      branches: [
        SandboxBranch(
          id: 'branch_0',
          name: baseName,
          envelope: baseEnvelope,
          isBase: true,
          note: note,
        ),
      ],
      nextId: 1,
    );
  }

  SandboxBranch get baseBranch => branches.firstWhere((b) => b.isBase);

  SandboxBranch? byId(String id) {
    for (final b in branches) {
      if (b.id == id) return b;
    }
    return null;
  }

  /// Non-destructively forks [sourceBranchId] (defaults to [baseBranch])
  /// with optional [inputOverrides], producing a new branch with a recomputed
  /// deterministic `runId` and cleared outputs.
  SandboxBranch fork({
    required String name,
    String? sourceBranchId,
    Map<String, dynamic> inputOverrides = const {},
    int? seed,
    String? dataSnapshotId,
    String? note,
  }) {
    final source =
        sourceBranchId != null ? byId(sourceBranchId) : baseBranch;
    if (source == null) {
      throw ArgumentError('Unknown source branch "$sourceBranchId".');
    }

    final mergedInputs = <String, dynamic>{
      ...source.envelope.inputs,
      ...inputOverrides,
    };
    final forkedEnvelope = ToolIoEnvelope.now(
      tool: tool,
      engineVersion: source.envelope.engineVersion,
      inputs: mergedInputs,
      seed: seed ?? source.envelope.seed,
      dataSnapshotId: dataSnapshotId ?? source.envelope.dataSnapshotId,
    );

    final branch = SandboxBranch(
      id: 'branch_${_nextId++}',
      name: name,
      envelope: forkedEnvelope,
      note: note,
    );
    branches.add(branch);
    return branch;
  }

  /// Replaces a branch's recorded outputs without mutating any other branch.
  void updateBranchOutputs(String branchId, Map<String, dynamic> outputs) {
    final idx = branches.indexWhere((b) => b.id == branchId);
    if (idx == -1) {
      throw ArgumentError('Unknown branch "$branchId".');
    }
    final current = branches[idx].envelope;
    branches[idx] = branches[idx].copyWith(
      envelope: ToolIoEnvelope(
        schemaVersion: current.schemaVersion,
        engineVersion: current.engineVersion,
        tool: current.tool,
        timestamp: current.timestamp,
        dataSnapshotId: current.dataSnapshotId,
        seed: current.seed,
        runId: current.runId,
        inputs: current.inputs,
        outputs: Map<String, dynamic>.from(outputs),
        warnings: current.warnings,
        errors: current.errors,
      ),
    );
  }

  /// Removes a non-base branch. Returns true if removed.
  bool removeBranch(String branchId) {
    final target = byId(branchId);
    if (target == null || target.isBase) return false;
    branches.removeWhere((b) => b.id == branchId);
    return true;
  }

  /// Computes a [RunDiff] between [baseBranch] and [branchId].
  RunDiff diffFromBase(String branchId) {
    final target = byId(branchId);
    if (target == null) {
      throw ArgumentError('Unknown branch "$branchId".');
    }
    return RunDiff.compare(baseBranch.envelope, target.envelope);
  }

  /// Generates a Markdown comparison memo between [baseBranch] and [branchId].
  String comparisonMemo(String branchId, {String? thesis}) {
    final target = byId(branchId);
    if (target == null) {
      throw ArgumentError('Unknown branch "$branchId".');
    }
    return RunMemoExporter.toComparisonMarkdown(
      baseBranch.envelope,
      target.envelope,
      title: '${baseBranch.name} vs ${target.name}',
      thesis: thesis,
    );
  }
}

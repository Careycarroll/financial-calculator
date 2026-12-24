import 'dart:convert';

/// Canonical machine-readable warning codes emitted by engine adapters.
abstract final class ToolWarningCodes {
  static const String missingTickersDropped = 'missing_tickers_dropped';
  static const String truncatedLookback = 'truncated_lookback';
  static const String shortSample = 'short_sample';
  static const String covarianceRegularized = 'covariance_regularized';
  static const String defaultWeightsApplied = 'default_weights_applied';
}

/// Machine-readable warning emitted alongside tool outputs so automated
/// workflows and AI consumers never mistake a degraded run for a clean one.
class ToolWarning {
  final String code;
  final String message;
  final String? field;

  const ToolWarning({
    required this.code,
    required this.message,
    this.field,
  });

  Map<String, dynamic> toJson() => {
        'code': code,
        'message': message,
        if (field != null) 'field': field,
      };

  factory ToolWarning.fromJson(Map<String, dynamic> json) {
    final code = json['code'];
    final message = json['message'];
    if (code is! String || code.trim().isEmpty) {
      throw const FormatException('ToolWarning missing non-empty string "code".');
    }
    if (message is! String) {
      throw const FormatException('ToolWarning missing string "message".');
    }
    return ToolWarning(
      code: code,
      message: message,
      field: json['field'] as String?,
    );
  }
}

/// Standardized, versioned JSON envelope for injecting inputs into any tool
/// and exporting reproducible execution outputs.
class ToolIoEnvelope {
  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final String tool;
  final String timestamp;
  final String? dataSnapshotId;
  final int? seed;
  final Map<String, dynamic> inputs;
  final Map<String, dynamic>? outputs;
  final List<ToolWarning> warnings;
  final List<String> errors;

  const ToolIoEnvelope({
    this.schemaVersion = currentSchemaVersion,
    required this.tool,
    required this.timestamp,
    this.dataSnapshotId,
    this.seed,
    required this.inputs,
    this.outputs,
    this.warnings = const [],
    this.errors = const [],
  });

  /// Creates a new envelope stamped with the current UTC ISO-8601 time.
  factory ToolIoEnvelope.now({
    required String tool,
    required Map<String, dynamic> inputs,
    Map<String, dynamic>? outputs,
    String? dataSnapshotId,
    int? seed,
    List<ToolWarning> warnings = const [],
    List<String> errors = const [],
  }) {
    return ToolIoEnvelope(
      schemaVersion: currentSchemaVersion,
      tool: tool,
      timestamp: DateTime.now().toUtc().toIso8601String(),
      dataSnapshotId: dataSnapshotId,
      seed: seed,
      inputs: inputs,
      outputs: outputs,
      warnings: warnings,
      errors: errors,
    );
  }

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        'tool': tool,
        'timestamp': timestamp,
        if (dataSnapshotId != null) 'dataSnapshotId': dataSnapshotId,
        if (seed != null) 'seed': seed,
        'inputs': inputs,
        if (outputs != null) 'outputs': outputs,
        'warnings': warnings.map((w) => w.toJson()).toList(),
        'errors': errors,
      };

  String toPrettyJson() =>
      const JsonEncoder.withIndent('  ').convert(toJson());

  factory ToolIoEnvelope.fromJson(Map<String, dynamic> json) {
    final version = json['schemaVersion'];
    if (version is! int || version < 1) {
      throw const FormatException(
        'Envelope missing valid integer "schemaVersion".',
      );
    }
    if (version > currentSchemaVersion) {
      throw FormatException(
        'Unsupported schemaVersion $version (max supported: $currentSchemaVersion).',
      );
    }
    final tool = json['tool'];
    if (tool is! String || tool.trim().isEmpty) {
      throw const FormatException('Envelope missing non-empty string "tool".');
    }
    final inputs = json['inputs'];
    if (inputs is! Map) {
      throw const FormatException('Envelope missing object "inputs".');
    }
    final outputsRaw = json['outputs'];
    if (outputsRaw != null && outputsRaw is! Map) {
      throw const FormatException('Envelope "outputs" must be an object.');
    }
    final warningsRaw = json['warnings'];
    final warnings = <ToolWarning>[
      if (warningsRaw is List)
        for (final w in warningsRaw)
          ToolWarning.fromJson(Map<String, dynamic>.from(w as Map)),
    ];
    final errorsRaw = json['errors'];
    final errors = <String>[
      if (errorsRaw is List)
        for (final e in errorsRaw) e.toString(),
    ];

    return ToolIoEnvelope(
      schemaVersion: version,
      tool: tool.trim(),
      timestamp: (json['timestamp'] as String?) ??
          DateTime.now().toUtc().toIso8601String(),
      dataSnapshotId: json['dataSnapshotId'] as String?,
      seed: json['seed'] as int?,
      inputs: Map<String, dynamic>.from(inputs),
      outputs: outputsRaw == null
          ? null
          : Map<String, dynamic>.from(outputsRaw as Map),
      warnings: warnings,
      errors: errors,
    );
  }

  /// Parses a raw JSON string into a validated [ToolIoEnvelope].
  static ToolIoEnvelope parse(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) {
      throw const FormatException('Envelope root must be a JSON object.');
    }
    return ToolIoEnvelope.fromJson(Map<String, dynamic>.from(decoded));
  }
}

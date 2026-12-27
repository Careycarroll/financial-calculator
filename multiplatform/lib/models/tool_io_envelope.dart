import 'dart:convert';

import 'compact_token_codec.dart';

/// Canonical machine-readable warning codes emitted by engine adapters.
abstract final class ToolWarningCodes {
  static const String missingTickersDropped = 'missing_tickers_dropped';
  static const String truncatedLookback = 'truncated_lookback';
  static const String shortSample = 'short_sample';
  static const String covarianceRegularized = 'covariance_regularized';
  static const String defaultWeightsApplied = 'default_weights_applied';
  static const String asOfCutoffApplied = 'as_of_cutoff_applied';
  static const String adjustmentFallbackDetected =
      'adjustment_fallback_detected';
  static const String syntheticUnadjustedMode = 'synthetic_unadjusted_mode';
  static const String partialMonthDropped = 'partial_month_dropped';
  static const String partialMonthIncluded = 'partial_month_included';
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
  static const String defaultEngineVersion = '1.0.0';

  final int schemaVersion;
  final String engineVersion;
  final String tool;
  final String timestamp;
  final String? dataSnapshotId;
  final String? asOfDate;
  final Map<String, dynamic>? provenance;
  final int? seed;
  final String? runId;
  final Map<String, dynamic> inputs;
  final Map<String, dynamic>? outputs;
  final List<ToolWarning> warnings;
  final List<String> errors;

  const ToolIoEnvelope({
    this.schemaVersion = currentSchemaVersion,
    this.engineVersion = defaultEngineVersion,
    required this.tool,
    required this.timestamp,
    this.dataSnapshotId,
    this.asOfDate,
    this.provenance,
    this.seed,
    this.runId,
    required this.inputs,
    this.outputs,
    this.warnings = const [],
    this.errors = const [],
  });

  /// Canonical JSON encoding with recursively sorted object keys so
  /// identical logical payloads always produce the same byte sequence.
  static String canonicalJsonEncode(Object? value) {
    Object? normalize(Object? v) {
      if (v is Map) {
        final keys = v.keys.map((k) => k.toString()).toList()..sort();
        return {for (final k in keys) k: normalize(v[k])};
      }
      if (v is List) {
        return [for (final e in v) normalize(e)];
      }
      return v;
    }

    return jsonEncode(normalize(value));
  }

  /// Computes a deterministic content-hashed `runId` (64-bit FNV-1a hex)
  /// from `(schemaVersion, engineVersion, tool, canonical inputs,
  /// dataSnapshotId, seed)` for caching, deduplication, and run diffing.
  static String computeRunId({
    int schemaVersion = currentSchemaVersion,
    String engineVersion = defaultEngineVersion,
    required String tool,
    required Map<String, dynamic> inputs,
    String? dataSnapshotId,
    String? asOfDate,
    int? seed,
  }) {
    final payload = canonicalJsonEncode({
      'schemaVersion': schemaVersion,
      'engineVersion': engineVersion,
      'tool': tool,
      'inputs': inputs,
      'dataSnapshotId': ?dataSnapshotId,
      'asOfDate': ?asOfDate,
      'seed': ?seed,
    });
    // Pure-Dart 64-bit FNV-1a hash (no external crypto dependency).
    var hash = BigInt.parse('cbf29ce484222325', radix: 16);
    final prime = BigInt.parse('100000001b3', radix: 16);
    final mask = (BigInt.one << 64) - BigInt.one;
    for (final byte in utf8.encode(payload)) {
      hash = ((hash ^ BigInt.from(byte)) * prime) & mask;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }

  /// Creates a new envelope stamped with the current UTC ISO-8601 time
  /// and a deterministic content-hashed [runId].
  factory ToolIoEnvelope.now({
    required String tool,
    required Map<String, dynamic> inputs,
    Map<String, dynamic>? outputs,
    String engineVersion = defaultEngineVersion,
    String? dataSnapshotId,
    String? asOfDate,
    Map<String, dynamic>? provenance,
    int? seed,
    String? runId,
    List<ToolWarning> warnings = const [],
    List<String> errors = const [],
  }) {
    final normalizedAsOf = (asOfDate != null && asOfDate.trim().isNotEmpty)
        ? asOfDate.trim()
        : null;
    final resolvedRunId = runId ??
        computeRunId(
          schemaVersion: currentSchemaVersion,
          engineVersion: engineVersion,
          tool: tool,
          inputs: inputs,
          dataSnapshotId: dataSnapshotId,
          asOfDate: normalizedAsOf,
          seed: seed,
        );
    return ToolIoEnvelope(
      schemaVersion: currentSchemaVersion,
      engineVersion: engineVersion,
      tool: tool,
      timestamp: DateTime.now().toUtc().toIso8601String(),
      dataSnapshotId: dataSnapshotId,
      asOfDate: normalizedAsOf,
      provenance: provenance,
      seed: seed,
      runId: resolvedRunId,
      inputs: inputs,
      outputs: outputs,
      warnings: warnings,
      errors: errors,
    );
  }

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        'engineVersion': engineVersion,
        'tool': tool,
        'timestamp': timestamp,
        if (runId != null) 'runId': runId,
        if (dataSnapshotId != null) 'dataSnapshotId': dataSnapshotId,
        if (asOfDate != null) 'asOfDate': asOfDate,
        if (provenance != null && provenance!.isNotEmpty)
          'provenance': provenance,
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

    final provRaw = json['provenance'];
    return ToolIoEnvelope(
      schemaVersion: version,
      engineVersion: (json['engineVersion'] as String?) ?? defaultEngineVersion,
      tool: tool.trim(),
      timestamp: (json['timestamp'] as String?) ??
          DateTime.now().toUtc().toIso8601String(),
      dataSnapshotId: json['dataSnapshotId'] as String?,
      asOfDate: (json['asOfDate'] as String?)?.trim().isEmpty == true
          ? null
          : (json['asOfDate'] as String?)?.trim(),
      provenance: provRaw is Map ? Map<String, dynamic>.from(provRaw) : null,
      seed: json['seed'] as int?,
      runId: json['runId'] as String?,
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

  /// Encodes this envelope's canonical deterministic inputs into a compact,
  /// reversible run token (`zlib` + Base64url on native, Base64url on web).
  ///
  /// Strips [outputs], [warnings], and [errors] by default so tokens stay
  /// small and safe to share or embed in URLs.
  String encodeCompactToken({bool includeOutputs = false}) {
    final payload = <String, dynamic>{
      'schemaVersion': schemaVersion,
      'engineVersion': engineVersion,
      'tool': tool,
      'timestamp': timestamp,
      if (dataSnapshotId != null) 'dataSnapshotId': dataSnapshotId,
      if (asOfDate != null) 'asOfDate': asOfDate,
      if (seed != null) 'seed': seed,
      'inputs': inputs,
      if (includeOutputs && outputs != null) 'outputs': outputs,
    };
    return encodeCompactTokenPayload(canonicalJsonEncode(payload));
  }

  /// Decodes a compact run token produced by [encodeCompactToken] and
  /// recomputes its deterministic content-hashed [runId].
  static ToolIoEnvelope decodeCompactToken(String token) {
    final decoded = decodeCompactTokenPayload(token);
    final envelope = parse(decoded);
    final resolvedRunId = computeRunId(
      schemaVersion: envelope.schemaVersion,
      engineVersion: envelope.engineVersion,
      tool: envelope.tool,
      inputs: envelope.inputs,
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: envelope.asOfDate,
      seed: envelope.seed,
    );
    return ToolIoEnvelope(
      schemaVersion: envelope.schemaVersion,
      engineVersion: envelope.engineVersion,
      tool: envelope.tool,
      timestamp: envelope.timestamp,
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: envelope.asOfDate,
      provenance: envelope.provenance,
      seed: envelope.seed,
      runId: resolvedRunId,
      inputs: envelope.inputs,
      outputs: envelope.outputs,
      warnings: envelope.warnings,
      errors: envelope.errors,
    );
  }
}

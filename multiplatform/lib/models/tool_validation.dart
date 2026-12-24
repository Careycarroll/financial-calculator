/// Canonical machine-readable error codes for strict math and unit validation
/// so automated workflows and AI consumers can self-correct rejected inputs.
abstract final class ToolErrorCodes {
  static const String weightsSumInvalid = 'weights_sum_invalid';
  static const String negativeVariance = 'negative_variance';
  static const String negativeVolatility = 'negative_volatility';
  static const String nonPositiveCapital = 'non_positive_capital';
  static const String invalidHorizon = 'invalid_horizon';
  static const String invalidBounds = 'invalid_bounds';
  static const String invertedDateRange = 'inverted_date_range';
  static const String ambiguousUnit = 'ambiguous_unit';
  static const String insufficientAssets = 'insufficient_assets';
  static const String insufficientObservations = 'insufficient_observations';
}

/// Structured exception thrown when engine inputs fail strict unit or math
/// validation before execution.
class ToolValidationException implements Exception {
  final String code;
  final String message;
  final String? field;

  const ToolValidationException({
    required this.code,
    required this.message,
    this.field,
  });

  Map<String, dynamic> toJson() => {
        'code': code,
        'message': message,
        'field': ?field,
      };

  @override
  String toString() =>
      field != null ? '[$code] ($field): $message' : '[$code]: $message';
}

/// Strict unit normalization and math validation helpers for JSON adapters.
abstract final class ToolValidation {
  /// Normalizes a rate to decimal form (e.g. `0.07` for 7%).
  ///
  /// When [unit] is `'percent'`, divides by `100.0`.
  /// When [unit] is `'decimal'`, returns the value as-is.
  /// Any other non-null unit throws [ToolErrorCodes.ambiguousUnit].
  static double normalizeRate(
    num raw, {
    required String field,
    String? unit,
  }) {
    final v = raw.toDouble();
    if (!v.isFinite) {
      throw ToolValidationException(
        code: ToolErrorCodes.ambiguousUnit,
        field: field,
        message: 'Rate must be a finite number.',
      );
    }
    switch (unit) {
      case null:
      case 'decimal':
        return v;
      case 'percent':
        return v / 100.0;
      default:
        throw ToolValidationException(
          code: ToolErrorCodes.ambiguousUnit,
          field: field,
          message:
              'Unsupported unit "$unit"; expected "decimal" or "percent".',
        );
    }
  }

  /// Validates that [value] is finite and strictly greater than 0.
  static double requirePositive(
    num value, {
    required String field,
    required String code,
  }) {
    final v = value.toDouble();
    if (!v.isFinite || v <= 0) {
      throw ToolValidationException(
        code: code,
        field: field,
        message: 'Expected a finite value > 0, got $value.',
      );
    }
    return v;
  }

  /// Validates that [value] is finite and `>= 0`.
  static double requireNonNegative(
    num value, {
    required String field,
    required String code,
  }) {
    final v = value.toDouble();
    if (!v.isFinite || v < 0) {
      throw ToolValidationException(
        code: code,
        field: field,
        message: 'Expected a finite value >= 0, got $value.',
      );
    }
    return v;
  }

  /// Validates that [weights] sum to `1.0` (or `100.0` when [isPercent] is true)
  /// within [tolerance].
  static void validateWeightsSum(
    List<double> weights, {
    required String field,
    bool isPercent = false,
    double tolerance = 0.02,
    bool allowNegative = false,
  }) {
    final target = isPercent ? 100.0 : 1.0;
    final tol = isPercent ? tolerance * 100.0 : tolerance;
    var sum = 0.0;
    for (final w in weights) {
      if (!w.isFinite || (!allowNegative && w < 0)) {
        throw ToolValidationException(
          code: ToolErrorCodes.weightsSumInvalid,
          field: field,
          message: allowNegative
              ? 'Weights must be finite numbers.'
              : 'Weights must be finite and non-negative.',
        );
      }
      sum += w;
    }
    if ((sum - target).abs() > tol) {
      throw ToolValidationException(
        code: ToolErrorCodes.weightsSumInvalid,
        field: field,
        message:
            'Weights sum to ${sum.toStringAsFixed(4)}; expected $target ± $tol.',
      );
    }
  }

  /// Validates that an optional `YYYY-MM` or `YYYY-MM-DD` range is not inverted.
  static void validateDateRange(String? start, String? end) {
    if (start == null || end == null || start.isEmpty || end.isEmpty) return;
    if (start.compareTo(end) > 0) {
      throw ToolValidationException(
        code: ToolErrorCodes.invertedDateRange,
        field: 'inputs.startDate',
        message: 'Start date ($start) must not be after end date ($end).',
      );
    }
  }
}

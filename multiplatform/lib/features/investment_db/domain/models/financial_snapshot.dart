/// Single XBRL financial metric extracted from SEC EDGAR `companyfacts`.
class FinancialMetric {
  const FinancialMetric({
    required this.label,
    required this.value,
    required this.unit,
    required this.periodEnd,
    required this.form,
  });

  final String label;
  final double value;
  final String unit;
  final String periodEnd;
  final String form;

  String get formattedValue {
    if (unit == 'USD/shares') {
      final sign = value < 0 ? '-' : '';
      return '$sign\$${value.abs().toStringAsFixed(2)}';
    }
    return _formatCompactUsd(value);
  }

  Map<String, dynamic> toJson() => {
    'label': label,
    'value': value,
    'unit': unit,
    'periodEnd': periodEnd,
    'form': form,
  };

  factory FinancialMetric.fromJson(Map<String, dynamic> json) {
    return FinancialMetric(
      label: json['label'] as String,
      value: (json['value'] as num).toDouble(),
      unit: json['unit'] as String,
      periodEnd: json['periodEnd'] as String,
      form: json['form'] as String,
    );
  }

  static String _formatCompactUsd(double amount) {
    final sign = amount < 0 ? '-' : '';
    final abs = amount.abs();
    if (abs >= 1e12) return '$sign\$${(abs / 1e12).toStringAsFixed(2)}T';
    if (abs >= 1e9) return '$sign\$${(abs / 1e9).toStringAsFixed(2)}B';
    if (abs >= 1e6) return '$sign\$${(abs / 1e6).toStringAsFixed(2)}M';
    if (abs >= 1e3) return '$sign\$${(abs / 1e3).toStringAsFixed(1)}K';
    return '$sign\$${abs.toStringAsFixed(0)}';
  }
}

/// Summary financial snapshot from SEC EDGAR XBRL `companyfacts`.
class FinancialSnapshot {
  const FinancialSnapshot({
    required this.ticker,
    this.revenue,
    this.netIncome,
    this.epsDiluted,
    this.cashAndEquivalents,
    this.totalDebt,
  });

  final String ticker;
  final FinancialMetric? revenue;
  final FinancialMetric? netIncome;
  final FinancialMetric? epsDiluted;
  final FinancialMetric? cashAndEquivalents;
  final FinancialMetric? totalDebt;

  List<FinancialMetric> get availableMetrics => [
    ?revenue,
    ?netIncome,
    ?epsDiluted,
    ?cashAndEquivalents,
    ?totalDebt,
  ];

  bool get isEmpty => availableMetrics.isEmpty;

  Map<String, dynamic> toJson() => {
    'ticker': ticker,
    if (revenue != null) 'revenue': revenue!.toJson(),
    if (netIncome != null) 'netIncome': netIncome!.toJson(),
    if (epsDiluted != null) 'epsDiluted': epsDiluted!.toJson(),
    if (cashAndEquivalents != null)
      'cashAndEquivalents': cashAndEquivalents!.toJson(),
    if (totalDebt != null) 'totalDebt': totalDebt!.toJson(),
  };

  factory FinancialSnapshot.fromJson(Map<String, dynamic> json) {
    FinancialMetric? parseMetric(String key) {
      final raw = json[key];
      if (raw is Map<String, dynamic>) {
        return FinancialMetric.fromJson(raw);
      }
      return null;
    }

    return FinancialSnapshot(
      ticker: json['ticker'] as String,
      revenue: parseMetric('revenue'),
      netIncome: parseMetric('netIncome'),
      epsDiluted: parseMetric('epsDiluted'),
      cashAndEquivalents: parseMetric('cashAndEquivalents'),
      totalDebt: parseMetric('totalDebt'),
    );
  }
}

import 'dart:convert';

class PortfolioHolding {
  final String ticker;
  final String name;
  final double weightPct;

  const PortfolioHolding({
    required this.ticker,
    this.name = '',
    required this.weightPct,
  });

  PortfolioHolding copyWith({String? ticker, String? name, double? weightPct}) {
    return PortfolioHolding(
      ticker: ticker ?? this.ticker,
      name: name ?? this.name,
      weightPct: weightPct ?? this.weightPct,
    );
  }

  Map<String, dynamic> toJson() => {
        'ticker': ticker,
        'name': name,
        'weightPct': weightPct,
      };

  factory PortfolioHolding.fromJson(Map<String, dynamic> json) {
    return PortfolioHolding(
      ticker: (json['ticker'] as String).toUpperCase(),
      name: (json['name'] as String?) ?? '',
      weightPct: ((json['weightPct'] as num?) ?? 0).toDouble(),
    );
  }
}

class SavedPortfolio {
  final String id;
  final String name;
  final List<PortfolioHolding> holdings;
  final String benchmarkTicker;
  final String notes;
  final DateTime updatedAt;

  const SavedPortfolio({
    required this.id,
    required this.name,
    required this.holdings,
    this.benchmarkTicker = 'VOO',
    this.notes = '',
    required this.updatedAt,
  });

  double get totalWeightPct =>
      holdings.fold<double>(0.0, (sum, h) => sum + h.weightPct);

  SavedPortfolio normalized() {
    final total = totalWeightPct;
    if (total <= 0) return this;
    return copyWith(
      holdings: holdings
          .map((h) => h.copyWith(weightPct: (h.weightPct / total) * 100.0))
          .toList(),
    );
  }

  SavedPortfolio copyWith({
    String? id,
    String? name,
    List<PortfolioHolding>? holdings,
    String? benchmarkTicker,
    String? notes,
    DateTime? updatedAt,
  }) {
    return SavedPortfolio(
      id: id ?? this.id,
      name: name ?? this.name,
      holdings: holdings ?? this.holdings,
      benchmarkTicker: benchmarkTicker ?? this.benchmarkTicker,
      notes: notes ?? this.notes,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'holdings': holdings.map((h) => h.toJson()).toList(),
        'benchmarkTicker': benchmarkTicker,
        'notes': notes,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory SavedPortfolio.fromJson(Map<String, dynamic> json) {
    final rawHoldings = (json['holdings'] as List?) ?? const [];
    return SavedPortfolio(
      id: json['id'] as String,
      name: json['name'] as String,
      holdings: rawHoldings
          .map((e) => PortfolioHolding.fromJson(e as Map<String, dynamic>))
          .toList(),
      benchmarkTicker: (json['benchmarkTicker'] as String?) ?? 'VOO',
      notes: (json['notes'] as String?) ?? '',
      updatedAt: DateTime.tryParse((json['updatedAt'] as String?) ?? '') ??
          DateTime.now(),
    );
  }

  static String encodeList(List<SavedPortfolio> list) =>
      jsonEncode(list.map((p) => p.toJson()).toList());

  static List<SavedPortfolio> decodeList(String raw) {
    final decoded = jsonDecode(raw) as List;
    return decoded
        .map((e) => SavedPortfolio.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}

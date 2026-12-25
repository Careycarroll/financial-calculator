/// Represents a publicly traded company resolved via SEC EDGAR or search.
class Company {
  const Company({
    required this.ticker,
    required this.name,
    required this.cik,
    this.exchange,
  });

  final String ticker;
  final String name;
  final int cik;
  final String? exchange;

  /// 10-digit zero-padded CIK required by SEC EDGAR endpoints.
  String get cik10 => cik.toString().padLeft(10, '0');

  factory Company.fromSecJson(Map<String, dynamic> json) {
    final rawCik = json['cik_str'];
    final cik = rawCik is int ? rawCik : int.parse(rawCik.toString());
    return Company(
      ticker: (json['ticker'] as String).trim().toUpperCase(),
      name: (json['title'] as String).trim(),
      cik: cik,
      exchange: json['exchange'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'cik_str': cik,
    'ticker': ticker,
    'title': name,
    if (exchange != null) 'exchange': exchange,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Company &&
          runtimeType == other.runtimeType &&
          ticker == other.ticker &&
          name == other.name &&
          cik == other.cik &&
          exchange == other.exchange;

  @override
  int get hashCode => Object.hash(ticker, name, cik, exchange);

  @override
  String toString() => 'Company($ticker, $name, cik: $cik10)';
}

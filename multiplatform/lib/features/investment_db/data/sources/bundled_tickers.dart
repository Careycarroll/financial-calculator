import '../../domain/models/company.dart';

/// Curated offline fallback list of major public companies with SEC EDGAR CIKs.
///
/// Ensures instant search startup and graceful fallback when offline or when
/// browser CORS blocks `company_tickers.json`.
const List<Company> bundledTickers = [
  Company(ticker: 'AAPL', name: 'Apple Inc.', cik: 320193),
  Company(ticker: 'MSFT', name: 'MICROSOFT CORP', cik: 789019),
  Company(ticker: 'NVDA', name: 'NVIDIA CORP', cik: 1045810),
  Company(ticker: 'GOOGL', name: 'Alphabet Inc.', cik: 1652044),
  Company(ticker: 'AMZN', name: 'AMAZON COM INC', cik: 1018724),
  Company(ticker: 'META', name: 'Meta Platforms, Inc.', cik: 1326801),
  Company(ticker: 'TSLA', name: 'Tesla, Inc.', cik: 1318605),
  Company(ticker: 'BRK-B', name: 'BERKSHIRE HATHAWAY INC', cik: 1067983),
  Company(ticker: 'JPM', name: 'JPMORGAN CHASE & CO', cik: 19617),
  Company(ticker: 'V', name: 'VISA INC.', cik: 1403161),
  Company(ticker: 'MA', name: 'Mastercard Inc', cik: 1141391),
  Company(ticker: 'UNH', name: 'UNITEDHEALTH GROUP INC', cik: 731766),
  Company(ticker: 'JNJ', name: 'JOHNSON & JOHNSON', cik: 200406),
  Company(ticker: 'WMT', name: 'Walmart Inc.', cik: 104169),
  Company(ticker: 'PG', name: 'PROCTER & GAMBLE Co', cik: 80424),
  Company(ticker: 'HD', name: 'HOME DEPOT, INC.', cik: 354950),
  Company(ticker: 'COST', name: 'COSTCO WHOLESALE CORP /NEW', cik: 909832),
  Company(ticker: 'DIS', name: 'Walt Disney Co', cik: 1744489),
  Company(ticker: 'NFLX', name: 'NETFLIX INC', cik: 1065280),
  Company(ticker: 'AMD', name: 'ADVANCED MICRO DEVICES INC', cik: 2488),
  Company(ticker: 'INTC', name: 'INTEL CORP', cik: 50863),
  Company(ticker: 'CRM', name: 'Salesforce, Inc.', cik: 1108524),
  Company(ticker: 'ORCL', name: 'ORACLE CORP', cik: 1341439),
  Company(ticker: 'ADBE', name: 'ADOBE INC.', cik: 796343),
  Company(ticker: 'CSCO', name: 'CISCO SYSTEMS, INC.', cik: 858877),
  Company(ticker: 'PEP', name: 'PEPSICO INC', cik: 77476),
  Company(ticker: 'KO', name: 'COCA COLA CO', cik: 21344),
  Company(ticker: 'NKE', name: 'NIKE, Inc.', cik: 320187),
  Company(ticker: 'BA', name: 'BOEING CO', cik: 12927),
  Company(ticker: 'XOM', name: 'EXXON MOBIL CORP', cik: 34088),
  Company(ticker: 'CVX', name: 'CHEVRON CORP', cik: 93410),
  Company(ticker: 'PFE', name: 'PFIZER INC', cik: 78003),
  Company(ticker: 'MRK', name: 'Merck & Co., Inc.', cik: 310158),
  Company(ticker: 'PLTR', name: 'Palantir Technologies Inc.', cik: 1321655),
  Company(ticker: 'SHOP', name: 'SHOPIFY INC.', cik: 1594805),
];

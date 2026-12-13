import 'package:flutter_test/flutter_test.dart';
import 'package:financial_calculator/engine/csv_ticker_parser.dart';

void main() {
  group('CSV & Stooq Ticker Parser', () {
    test('extractTickerFromFilename normalizes Stooq and Yahoo filenames', () {
      expect(extractTickerFromFilename('/data/nasdaq etfs/qqq.us.txt'), 'QQQ');
      expect(extractTickerFromFilename('VOO.csv'), 'VOO');
    });

    test('parseCsvToFactorFund parses Stooq compact dates and computes monthly returns', () {
      const stooqSample = '''
<TICKER>,<PER>,<DATE>,<TIME>,<OPEN>,<HIGH>,<LOW>,<CLOSE>,<VOL>,<OPENINT>
XLK.US,D,20230103,000000,124.0,125.0,123.0,100.0,1000,0
XLK.US,D,20230115,000000,125.0,126.0,124.0,105.0,1000,0
XLK.US,D,20230201,000000,110.0,111.0,109.0,110.0,1000,0
XLK.US,D,20230301,000000,120.0,122.0,119.0,121.0,1000,0
''';

      final fund = parseCsvToFactorFund(stooqSample, filename: 'xlk.us.txt');
      expect(fund.ticker, 'XLK');
      expect(fund.returns.length, 2);
      expect(fund.returns[0].date, '2023-02');
      expect(fund.returns[0].ret, closeTo(0.10, 1e-9));
      expect(fund.returns[1].date, '2023-03');
      expect(fund.returns[1].ret, closeTo(0.10, 1e-9));
    });

    test('inspectCsvTable & parseMappedTableToFactorFund support tab-delimited Excel returns', () {
      const tsv = 'Month\tPortfolio Return\tNotes\n'
          '01/15/2024\t2.50%\tJan\n'
          '02/15/2024\t-1.25%\tFeb\n'
          '03/15/2024\t3.00%\tMar';

      final info = inspectCsvTable(tsv);
      expect(info.delimiter, '\t');
      expect(info.dateColIndex, 0);
      expect(info.valueColIndex, 1);
      expect(info.valueKind, CsvValueKind.returnPercent);

      final fund = parseMappedTableToFactorFund(
        tsv,
        dateColIndex: info.dateColIndex,
        valueColIndex: info.valueColIndex,
        valueKind: info.valueKind,
        tickerOverride: 'MYFUND',
      );
      expect(fund.ticker, 'MYFUND');
      expect(fund.returns.length, 3);
      expect(fund.returns[0].date, '2024-01');
      expect(fund.returns[0].ret, closeTo(0.025, 1e-9));
      expect(fund.returns[1].ret, closeTo(-0.0125, 1e-9));
    });
  });
}

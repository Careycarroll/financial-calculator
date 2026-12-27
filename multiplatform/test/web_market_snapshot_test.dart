import 'package:financial_calculator/features/investment_db/data/web_market_snapshot.dart';
import 'package:financial_calculator/features/investment_db/ui/widgets/web_market_db_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('WebMarketSnapshot (#290)', () {
    test('default demo snapshot ships core tickers and FRED series', () {
      final snap = buildDefaultDemoWebMarketSnapshot();
      expect(snap.tickers.map((t) => t.symbol), containsAll(['SPY', 'QQQ', 'BND']));
      expect(snap.fredSeries.map((f) => f.seriesId), containsAll(['DGS10', 'DEXUSEU', 'DEXJPUS']));
      final spy = snap.tickers.firstWhere((t) => t.symbol == 'SPY');
      expect(spy.latestClose, greaterThan(0));
      expect(spy.periodChangePct.isFinite, isTrue);
    });

    test('parses CSV and JSON uploads and merges cleanly', () {
      final csv = parseWebPriceCsv(
        symbol: 'nvda',
        csvText: 'date,close\n2026-09-30,120.5\n2026-10-31,132.55\n',
      );
      expect(csv.symbol, equals('NVDA'));
      expect(csv.source, equals('csv_upload'));
      expect(csv.periodChangePct, closeTo(10.0, 1e-6));

      final jsonList = parseWebMarketSnapshotJson(
        '[{"symbol":"MSFT","points":[{"date":"2026-09","close":410},{"date":"2026-10","close":430}]}]',
      );
      expect(jsonList.single.symbol, equals('MSFT'));

      final merged = buildDefaultDemoWebMarketSnapshot().mergeUploads([csv, ...jsonList]);
      expect(merged.tickers.map((t) => t.symbol), containsAll(['SPY', 'NVDA', 'MSFT']));
    });

    test('rejects empty/malformed CSV and JSON', () {
      expect(() => parseWebPriceCsv(symbol: '', csvText: '2026-01,100'), throwsFormatException);
      expect(() => parseWebPriceCsv(symbol: 'ABC', csvText: 'bad,row'), throwsFormatException);
      expect(() => parseWebMarketSnapshotJson('{}'), throwsFormatException);
    });

    testWidgets('WebMarketDbView renders cleanly at 1.35x text scale', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.35)),
            child: WebMarketDbView(title: 'Markets — Web'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('SPY'), findsOneWidget);
      expect(find.text('DGS10'), findsOneWidget);
      expect(find.text('Upload CSV / JSON'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

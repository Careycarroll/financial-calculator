import 'dart:math' as math;

import 'package:financial_calculator/features/investment_db/data/institutional_chart_prefs.dart';
import 'package:financial_calculator/features/investment_db/data/market_db.dart';
import 'package:financial_calculator/features/investment_db/ui/widgets/institutional_market_chart.dart';
import 'package:financial_calculator/features/investment_db/ui/widgets/sub_pane_charts.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

List<OhlcvPoint> _sampleOhlcv({int count = 220, bool withVolume = true}) {
  final start = DateTime(2025, 1, 2);
  final out = <OhlcvPoint>[];
  double price = 100.0;
  for (int i = 0; i < count; i++) {
    final dt = start.add(Duration(days: i));
    final iso =
        '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    price = math.max(10.0, price + (i % 5 == 0 ? -2.2 : 0.9));
    out.add(
      OhlcvPoint(
        date: iso,
        open: price - 0.6,
        high: price + 1.4,
        low: price - 1.3,
        close: price,
        adjClose: price,
        volume: withVolume ? 1000000.0 + (i % 10) * 150000 : 0.0,
      ),
    );
  }
  return out;
}

Widget _wrap(Widget child, {double width = 920, double textScale = 1.0}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 900),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'InstitutionalMarketChart renders all modes, overlays, markers, and ruler drag',
    (tester) async {
      final pts = _sampleOhlcv(count: 220);
      final bench = [
        for (int i = 0; i < pts.length; i++)
          SeriesPoint(date: pts[i].date, value: 400.0 + i * 0.4),
      ];

      for (final mode in InstitutionalPriceMode.values) {
        await tester.pumpWidget(
          _wrap(
            InstitutionalMarketChart(
              ticker: 'QQQ',
              fullPoints: pts,
              rangeOffset: 0,
              prefs: InstitutionalChartPrefs(
                priceMode: mode,
                logScale: true,
                showVolume: true,
                showSma50: true,
                showSma200: true,
                showEma20: true,
                showBollinger: true,
                show52WeekLines: true,
                showHypothesisMarkers: true,
                showFomcMarkers: true,
              ),
              low52w: 95,
              high52w: 220,
              costBasis: 115,
              invalidationPrice: 102,
              measureMode: true,
              hypothesisMarkers: [
                ChartEventMarker(
                  date: pts[60].date,
                  label: 'Buy: Breakout thesis',
                  detail: 'Below 102 invalidates',
                  color: const Color(0xFFFBBF24),
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      // Drag the two-point ruler and confirm the summary banner renders.
      final rect = tester.getRect(find.byType(InstitutionalMarketChart));
      await tester.dragFrom(
        Offset(rect.left + 140, rect.center.dy),
        const Offset(260, 0),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('CAGR:'), findsOneWidget);
      expect(find.text('Clear'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Hover over the chart with benchmark comparison overlay active.
      await tester.pumpWidget(
        _wrap(
          InstitutionalMarketChart(
            ticker: 'QQQ',
            fullPoints: pts,
            rangeOffset: 0,
            prefs: const InstitutionalChartPrefs(
              benchmarkTicker: 'SPY',
              rebaseAsPercent: true,
            ),
            benchmarkTicker: 'SPY',
            benchmarkSeries: bench,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await g.addPointer(location: rect.center);
      addTearDown(g.removePointer);
      await tester.pump();
      await g.moveTo(rect.center + const Offset(20, 0));
      await tester.pump();
      expect(find.textContaining('Rebased to 0%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Sub-panes render safely with hover and 1.35x text scaling',
    (tester) async {
      final pts = _sampleOhlcv(count: 80, withVolume: false);
      final bench = [
        for (int i = 0; i < pts.length; i++)
          SeriesPoint(date: pts[i].date, value: 400.0 + i * 0.2),
      ];

      await tester.pumpWidget(
        _wrap(
          Column(
            children: [
              DrawdownSubPane(points: pts),
              RelativeStrengthSubPane(
                ticker: 'AAPL',
                benchmarkTicker: 'SPY',
                points: pts,
                benchmarkSeries: bench,
              ),
            ],
          ),
          width: 480,
          textScale: 1.35,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Underwater Drawdown'), findsOneWidget);
      expect(find.textContaining('Relative Strength (AAPL / SPY'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'InstitutionalMarketChart supports scroll zoom, horizontal drag pan, and reset',
    (tester) async {
      final pts = _sampleOhlcv(count: 200);
      int start = 0;
      int end = pts.length;
      bool zoomed = false;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => _wrap(
            InstitutionalMarketChart(
              ticker: 'SPY',
              fullPoints: pts,
              rangeOffset: start,
              rangeEnd: end,
              isZoomed: zoomed,
              prefs: const InstitutionalChartPrefs(),
              onZoomWindowChanged: (s, e) => setState(() {
                start = s;
                end = e;
                zoomed = true;
              }),
              onResetZoom: () => setState(() {
                start = 0;
                end = pts.length;
                zoomed = false;
              }),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rect = tester.getRect(find.byType(InstitutionalMarketChart));
      // Simulate scroll-up wheel event to zoom in: local pill updates
      // immediately with zero parent rebuild during active gestures, then
      // parent sync flushes after the 180ms trailing debounce.
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(rect.center));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
      await tester.pump();
      expect(find.textContaining('bars · Reset'), findsOneWidget);
      expect(zoomed, isFalse);
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pumpAndSettle();
      expect(zoomed, isTrue);
      final zoomedLen = end - start;
      expect(zoomedLen, lessThan(pts.length));
      expect(find.textContaining('bars · Reset'), findsOneWidget);

      // Drag left to pan forward in time while preserving window width.
      final beforeStart = start;
      await tester.dragFrom(rect.center, const Offset(-140, 0));
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pumpAndSettle();
      expect(end - start, zoomedLen);
      expect(start, greaterThan(beforeStart));

      // Click the Reset pill to restore the full series (and verify no pending
      // debounce timer re-applies the old zoomed window afterward).
      await tester.tap(find.textContaining('bars · Reset'));
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pumpAndSettle();
      expect(zoomed, isFalse);
      expect(start, 0);
      expect(end, pts.length);
      expect(tester.takeException(), isNull);

      // Zoom in again and immediately tap Reset before the 180ms debounce fires.
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
      await tester.pump();
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
      await tester.pump();
      expect(find.textContaining('bars · Reset'), findsOneWidget);
      await tester.tap(find.textContaining('bars · Reset'));
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pumpAndSettle();
      expect(zoomed, isFalse);
      expect(start, 0);
      expect(end, pts.length);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'InstitutionalMarketChart does not snap back on delayed parent echoes or pan-to-pinch',
    (tester) async {
      final pts = _sampleOhlcv(count: 250);
      int propStart = 50;
      int propEnd = 200;
      final emitted = <(int, int)>[];
      late StateSetter hostSetState;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            hostSetState = setState;
            return _wrap(
              InstitutionalMarketChart(
                ticker: 'AAPL',
                fullPoints: pts,
                rangeOffset: propStart,
                rangeEnd: propEnd,
                isZoomed: true,
                prefs: const InstitutionalChartPrefs(),
                onZoomWindowChanged: (s, e) => emitted.add((s, e)),
                onResetZoom: () {},
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      final rect = tester.getRect(find.byType(InstitutionalMarketChart));
      // Pan right-to-left (forward) so flush emits (s1, e1).
      final p = TestPointer(7, PointerDeviceKind.trackpad);
      await tester.sendEventToBinding(p.panZoomStart(rect.center));
      await tester.sendEventToBinding(
        p.panZoomUpdate(rect.center, pan: const Offset(-100, 0)),
      );
      await tester.sendEventToBinding(p.panZoomEnd());
      await tester.pump(const Duration(milliseconds: 220));
      expect(emitted.length, 1);
      final firstEmit = emitted.last;
      expect(firstEmit.$1, greaterThan(50));

      // Before the host echoes firstEmit back, start another swipe forward.
      await tester.sendEventToBinding(p.panZoomStart(rect.center));
      await tester.sendEventToBinding(
        p.panZoomUpdate(rect.center, pan: const Offset(-60, 0)),
      );
      // Slight scale jitter (1.009) during pan must not switch to pinch mode.
      await tester.sendEventToBinding(
        p.panZoomUpdate(rect.center, pan: const Offset(-80, 0), scale: 1.009),
      );
      // Now deliver the stale firstEmit echo mid-gesture: must be ignored.
      hostSetState(() {
        propStart = firstEmit.$1;
        propEnd = firstEmit.$2;
      });
      await tester.pump();

      // Switch to genuine pinch (scale > 1.02 latches anchor without jumping,
      // then subsequent scale zooms smoothly from the panned position).
      await tester.sendEventToBinding(
        p.panZoomUpdate(rect.center, pan: const Offset(-80, 0), scale: 1.25),
      );
      await tester.sendEventToBinding(
        p.panZoomUpdate(rect.center, pan: const Offset(-80, 0), scale: 1.50),
      );
      await tester.sendEventToBinding(p.panZoomEnd());
      await tester.pump(const Duration(milliseconds: 220));
      expect(emitted.length, 2);
      final secondEmit = emitted.last;
      expect(secondEmit.$1, greaterThan(firstEmit.$1));
      expect(secondEmit.$2 - secondEmit.$1, lessThan(150));
      expect(tester.takeException(), isNull);
    },
  );
}

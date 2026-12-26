import 'dart:convert';

import 'package:financial_calculator/services/display_settings.dart';
import 'package:financial_calculator/widgets/customizable_dashboard_grid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Rect _cardRect(WidgetTester tester, String id) {
  final finder = find.byKey(ValueKey(id));
  expect(finder, findsOneWidget, reason: 'Expected card "$id" to be rendered');
  return tester.getRect(finder);
}

void _assertNoOverlap(Map<String, Rect> rects) {
  final entries = rects.entries.toList();
  for (int i = 0; i < entries.length; i++) {
    for (int j = i + 1; j < entries.length; j++) {
      final a = entries[i].value.deflate(0.5);
      final b = entries[j].value.deflate(0.5);
      expect(
        a.overlaps(b),
        isFalse,
        reason:
            'Cards "${entries[i].key}" (${entries[i].value}) and "${entries[j].key}" (${entries[j].value}) overlap',
      );
    }
  }
}

void _setTestViewport(WidgetTester tester, {double width = 1200, double height = 900}) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _wrapGrid(
  Widget grid, {
  double width = 1200,
  double textScale = 1.0,
}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 900),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(width: width, child: grid),
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await DisplaySettings.instance.setGridColumns(24);
    await DisplaySettings.instance.setGridRowHeight(28);
  });

  group('CustomizableDashboardGrid scaling & Reset', () {
    for (final cols in [12, 24, 36]) {
      testWidgets(
        'scales 12-col defaultSpan and defaultFullWidth cleanly on $cols columns',
        (tester) async {
          _setTestViewport(tester);
          await DisplaySettings.instance.setGridColumns(cols);

          await tester.pumpWidget(
            _wrapGrid(
              CustomizableDashboardGrid(
                storageKey: 'scale_test_$cols',
                items: const [
                  DashboardItem(
                    id: 'd1',
                    title: 'Donut 1',
                    defaultSpan: 4,
                    defaultRows: 6,
                    child: SizedBox(key: Key('child_d1')),
                  ),
                  DashboardItem(
                    id: 'd2',
                    title: 'Donut 2',
                    defaultSpan: 4,
                    defaultRows: 6,
                    child: SizedBox(key: Key('child_d2')),
                  ),
                  DashboardItem(
                    id: 'd3',
                    title: 'Donut 3',
                    defaultSpan: 4,
                    defaultRows: 6,
                    child: SizedBox(key: Key('child_d3')),
                  ),
                  DashboardItem(
                    id: 'full',
                    title: 'Full Chart',
                    defaultFullWidth: true,
                    defaultRows: 8,
                    child: SizedBox(key: Key('child_full')),
                  ),
                ],
              ),
              width: 1200,
            ),
          );
          await tester.pumpAndSettle();

          final d1 = _cardRect(tester, 'd1');
          final d2 = _cardRect(tester, 'd2');
          final d3 = _cardRect(tester, 'd3');
          final full = _cardRect(tester, 'full');

          _assertNoOverlap({'d1': d1, 'd2': d2, 'd3': d3, 'full': full});

          // Three 1/3 cards share row 0 and have equal widths.
          expect(d1.top, closeTo(d2.top, 0.5));
          expect(d2.top, closeTo(d3.top, 0.5));
          expect(d1.width, closeTo(d2.width, 1.0));
          expect(d2.width, closeTo(d3.width, 1.0));

          // Full-width card spans the entire container below the donuts.
          expect(full.width, closeTo(1200, 1.0));
          expect(full.top, greaterThanOrEqualTo(d1.bottom));
        },
      );
    }

    testWidgets('Reset restores default packing after column count changes',
        (tester) async {
      _setTestViewport(tester);
      await tester.pumpWidget(
        _wrapGrid(
          const CustomizableDashboardGrid(
            storageKey: 'reset_cols_test',
            items: [
              DashboardItem(
                id: 'left',
                title: 'Left',
                defaultSpan: 6,
                defaultRows: 6,
                child: SizedBox(),
              ),
              DashboardItem(
                id: 'right',
                title: 'Right',
                defaultSpan: 6,
                defaultRows: 6,
                child: SizedBox(),
              ),
            ],
          ),
          width: 1200,
        ),
      );
      await tester.pumpAndSettle();

      await DisplaySettings.instance.setGridColumns(36);
      await tester.pumpAndSettle();

      // Open edit mode and trigger Reset.
      await tester.tap(find.text('Customize Grid'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();

      final left = _cardRect(tester, 'left');
      final right = _cardRect(tester, 'right');
      _assertNoOverlap({'left': left, 'right': right});
      expect(left.width, closeTo(right.width, 1.5));
      expect(left.top, closeTo(right.top, 0.5));

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('fc_dash_grid_v2_reset_cols_test');
      expect(raw, isNotNull);
      final saved = jsonDecode(raw!) as List<dynamic>;
      expect(saved.length, 2);
      expect((saved[0] as Map<String, dynamic>)['w'], 18);
      expect((saved[1] as Map<String, dynamic>)['w'], 18);
    });
  });

  group('CustomizableDashboardGrid bin-packing & Auto-Fit', () {
    testWidgets('first-fit packing fills gap beneath shorter card',
        (tester) async {
      _setTestViewport(tester);
      await tester.pumpWidget(
        _wrapGrid(
          const CustomizableDashboardGrid(
            storageKey: 'bin_pack_test',
            items: [
              DashboardItem(
                id: 'tall',
                title: 'Tall',
                defaultSpan: 6,
                defaultRows: 12,
                child: SizedBox(),
              ),
              DashboardItem(
                id: 'short_top',
                title: 'Short Top',
                defaultSpan: 6,
                defaultRows: 4,
                child: SizedBox(),
              ),
              DashboardItem(
                id: 'short_fill',
                title: 'Short Fill',
                defaultSpan: 6,
                defaultRows: 4,
                child: SizedBox(),
              ),
            ],
          ),
          width: 1200,
        ),
      );
      await tester.pumpAndSettle();

      final tall = _cardRect(tester, 'tall');
      final shortTop = _cardRect(tester, 'short_top');
      final shortFill = _cardRect(tester, 'short_fill');

      _assertNoOverlap({
        'tall': tall,
        'short_top': shortTop,
        'short_fill': shortFill,
      });

      // short_fill should tuck right under short_top, not wait below tall.
      expect(shortFill.left, closeTo(shortTop.left, 0.5));
      expect(shortFill.top, closeTo(shortTop.bottom + 8, 1.0));
      expect(shortFill.bottom, lessThan(tall.bottom));
    });

    testWidgets(
        'Auto-Fit snaps canAutoFit table and aspect-ratio chart without overlaps',
        (tester) async {
      _setTestViewport(tester);
      await tester.pumpWidget(
        _wrapGrid(
          const CustomizableDashboardGrid(
            storageKey: 'autofit_collision_test',
            items: [
              DashboardItem(
                id: 'table',
                title: 'Auto Table',
                defaultSpan: 6,
                defaultRows: 4,
                canAutoFit: true,
                child: SizedBox(height: 260, child: Text('Tall table')),
              ),
              DashboardItem(
                id: 'chart',
                title: 'Wide Chart',
                defaultSpan: 6,
                defaultRows: 4,
                preferredAspectRatio: 2.0,
                child: SizedBox(child: Text('Chart')),
              ),
              DashboardItem(
                id: 'below',
                title: 'Below Card',
                defaultSpan: 12,
                defaultRows: 4,
                child: SizedBox(child: Text('Below')),
              ),
            ],
          ),
          width: 1200,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Customize Grid'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Auto-Fit'));
      await tester.pumpAndSettle();

      final table = _cardRect(tester, 'table');
      final chart = _cardRect(tester, 'chart');
      final below = _cardRect(tester, 'below');

      _assertNoOverlap({'table': table, 'chart': chart, 'below': below});

      // Table should have expanded past its 4-row default to fit 260px + bar.
      expect(table.height, greaterThan(260));
      // Chart should have resized according to aspect ratio (~600 / 2.0 = 300px).
      expect(chart.height, greaterThan(250));
      // Below card is pushed cleanly beneath the taller of the two cards.
      expect(below.top, greaterThanOrEqualTo(table.bottom));
      expect(below.top, greaterThanOrEqualTo(chart.bottom));
    });

    testWidgets('changing row height automatically re-runs Auto-Fit',
        (tester) async {
      _setTestViewport(tester);
      await tester.pumpWidget(
        _wrapGrid(
          const CustomizableDashboardGrid(
            storageKey: 'auto_refit_row_height_test',
            items: [
              DashboardItem(
                id: 'chart',
                title: 'Chart',
                defaultSpan: 12,
                defaultRows: 6,
                preferredAspectRatio: 4.0,
                child: SizedBox(child: Text('Chart')),
              ),
              DashboardItem(
                id: 'table',
                title: 'Table',
                defaultSpan: 12,
                defaultRows: 4,
                canAutoFit: true,
                child: SizedBox(height: 220, child: Text('Table')),
              ),
            ],
          ),
          width: 1200,
        ),
      );
      await tester.pumpAndSettle();

      // Double the row height via DisplaySettings without clicking Auto-Fit.
      await DisplaySettings.instance.setGridRowHeight(56);
      await tester.pumpAndSettle();

      final chart = _cardRect(tester, 'chart');
      final table = _cardRect(tester, 'table');
      _assertNoOverlap({'chart': chart, 'table': table});

      // Chart target height is ~1200 / 4.0 = 300px; must not blow up to ~600px.
      expect(chart.height, inInclusiveRange(220, 420));
      // Table still fits its 220px natural content height.
      expect(table.height, greaterThanOrEqualTo(220));
    });

    testWidgets(
        'pixel-derived row caps prevent clipping tall tables at 16px row height',
        (tester) async {
      _setTestViewport(tester);
      await DisplaySettings.instance.setGridRowHeight(16);

      await tester.pumpWidget(
        _wrapGrid(
          const CustomizableDashboardGrid(
            storageKey: 'pixel_cap_16px_test',
            items: [
              DashboardItem(
                id: 'tall_table',
                title: 'Tall Table',
                defaultSpan: 12,
                defaultRows: 6,
                canAutoFit: true,
                child: SizedBox(height: 680, child: Text('Tall content')),
              ),
            ],
          ),
          width: 1200,
        ),
      );
      await tester.pumpAndSettle();

      final table = _cardRect(tester, 'tall_table');
      // At 16px row height, old 24-row cap would clip around ~568px;
      // pixel-derived cap allows the full 680px content height.
      expect(table.height, greaterThanOrEqualTo(680));
    });
  });

  group('CustomizableDashboardGrid SharedPreferences persistence', () {
    testWidgets(
        'restores 24-column widths/positions without 12-col truncation and preserves hidden',
        (tester) async {
      _setTestViewport(tester);
      final initialSaved = [
        {'id': 'wide', 'x': 0, 'y': 0, 'w': 24, 'h': 6, 'hidden': false},
        {'id': 'right', 'x': 16, 'y': 6, 'w': 8, 'h': 5, 'hidden': false},
        {'id': 'secret', 'x': 0, 'y': 6, 'w': 8, 'h': 4, 'hidden': true},
      ];
      SharedPreferences.setMockInitialValues({
        'fc_dash_grid_v2_persist_24col': jsonEncode(initialSaved),
      });

      await tester.pumpWidget(
        _wrapGrid(
          const CustomizableDashboardGrid(
            storageKey: 'persist_24col',
            items: [
              DashboardItem(
                id: 'wide',
                title: 'Wide',
                defaultSpan: 6,
                defaultRows: 4,
                child: SizedBox(),
              ),
              DashboardItem(
                id: 'right',
                title: 'Right',
                defaultSpan: 6,
                defaultRows: 4,
                child: SizedBox(),
              ),
              DashboardItem(
                id: 'secret',
                title: 'Secret',
                defaultSpan: 4,
                defaultRows: 4,
                child: SizedBox(),
              ),
            ],
          ),
          width: 1200,
        ),
      );
      await tester.pumpAndSettle();

      final wide = _cardRect(tester, 'wide');
      final right = _cardRect(tester, 'right');

      // Full 24-col width must not be truncated to 12 cols.
      expect(wide.width, closeTo(1200, 1.0));
      // Right card at x=16, w=8 should sit in the rightmost third.
      expect(right.width, closeTo(1200 / 3, 8.0));
      expect(right.right, closeTo(1200, 1.5));
      // Hidden card is not mounted.
      expect(find.byKey(const ValueKey('secret')), findsNothing);

      // Edit mode shows Hidden (1) menu.
      await tester.tap(find.text('Customize Grid'));
      await tester.pumpAndSettle();
      expect(find.text('Hidden (1)'), findsOneWidget);

      // Reset restores all 3 cards visible and overwrites prefs.
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('secret')), findsOneWidget);
      expect(find.text('Hidden (1)'), findsNothing);
    });

    testWidgets('reconciles stale saved IDs and newly added items',
        (tester) async {
      _setTestViewport(tester);
      SharedPreferences.setMockInitialValues({
        'fc_dash_grid_v2_reconcile_test': jsonEncode([
          {'id': 'removed', 'x': 0, 'y': 0, 'w': 12, 'h': 6, 'hidden': false},
          {'id': 'kept', 'x': 0, 'y': 6, 'w': 12, 'h': 5, 'hidden': false},
        ]),
      });

      await tester.pumpWidget(
        _wrapGrid(
          const CustomizableDashboardGrid(
            storageKey: 'reconcile_test',
            items: [
              DashboardItem(
                id: 'kept',
                title: 'Kept',
                defaultSpan: 6,
                defaultRows: 5,
                child: SizedBox(),
              ),
              DashboardItem(
                id: 'added',
                title: 'Added',
                defaultSpan: 6,
                defaultRows: 5,
                child: SizedBox(),
              ),
            ],
          ),
          width: 1200,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('removed')), findsNothing);
      final kept = _cardRect(tester, 'kept');
      final added = _cardRect(tester, 'added');
      _assertNoOverlap({'kept': kept, 'added': added});
    });

    testWidgets('handles empty items and 1.35x text scale safely',
        (tester) async {
      _setTestViewport(tester, width: 1000);
      await tester.pumpWidget(
        _wrapGrid(
          const CustomizableDashboardGrid(
            storageKey: 'empty_test',
            items: [],
          ),
          width: 1000,
          textScale: 1.35,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Customize Grid'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

import 'package:financial_calculator/models/studio_guide_registry.dart';
import 'package:financial_calculator/widgets/studio_templates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() {
    StudioScaffold.clearActiveChrome();
  });

  testWidgets(
    'clearing chrome on switch from cached StudioScaffold to plain view leaves zero stale menu/guide (#304)',
    (tester) async {
      final guideId = kStudioGuides.keys.first;
      int activeIndex = 0;
      late void Function(int) switchTo;

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              switchTo = (idx) {
                if (idx != activeIndex) {
                  StudioScaffold.clearActiveChrome();
                }
                setState(() => activeIndex = idx);
              };
              return Scaffold(
                body: IndexedStack(
                  index: activeIndex,
                  children: [
                    TickerMode(
                      enabled: activeIndex == 0,
                      child: StudioScaffold(
                        title: 'Cached Studio',
                        subtitle: 'Subtitle',
                        guideId: guideId,
                        sections: const [Text('Studio Body')],
                      ),
                    ),
                    TickerMode(
                      enabled: activeIndex == 1,
                      child: const Scaffold(
                        body: Center(child: Text('Non-Studio View')),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(StudioScaffold.activeActionsTrigger.value, isNotNull);
      expect(StudioScaffold.activeGuide.value, isNotNull);

      // Switch to non-StudioScaffold view while StudioScaffold stays mounted.
      switchTo(1);
      await tester.pumpAndSettle();
      expect(StudioScaffold.activeActionsTrigger.value, isNull);
      expect(StudioScaffold.activeGuide.value, isNull);

      // Switch back to the cached StudioScaffold: chrome re-registers cleanly.
      switchTo(0);
      await tester.pumpAndSettle();
      expect(StudioScaffold.activeActionsTrigger.value, isNotNull);
      expect(StudioScaffold.activeGuide.value, isNotNull);
    },
  );
}

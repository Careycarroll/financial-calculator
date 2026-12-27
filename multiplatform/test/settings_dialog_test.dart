import 'package:financial_calculator/services/secure_key_store.dart';
import 'package:financial_calculator/widgets/settings_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SecureKeyStore.instance.setBackendForTesting(MemorySecretBackend());
  });

  tearDown(() {
    SecureKeyStore.instance.setBackendForTesting(null);
  });

  testWidgets('AppSettingsDialog navigates all categories cleanly at 1.35x',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.35),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: AppSettingsDialog(
            onOpenToolId: (_) {},
            onOpenDiagnostics: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Theme Mode'), findsOneWidget);

    await tester.tap(find.text('Workspace'));
    await tester.pumpAndSettle();
    expect(find.text('Dashboard Grid Resolution'), findsOneWidget);
    expect(find.text('Export / Restore Backup'), findsOneWidget);

    await tester.tap(find.text('AI & Keys'));
    await tester.pumpAndSettle();
    expect(find.text('AI Assistant (BYOK)'), findsOneWidget);
    expect(find.text('Fetch Models'), findsOneWidget);
    expect(find.text('FRED Market Data API Key'), findsOneWidget);

    await tester.tap(find.text('Data & Sync'));
    await tester.pumpAndSettle();
    expect(find.text('Background Auto-Import'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('AppSettingsDialog falls back to horizontal chips on narrow width',
      (tester) async {
    tester.view.physicalSize = const Size(480, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppSettingsDialog(
            onOpenToolId: (_) {},
            onOpenDiagnostics: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

import 'package:financial_calculator/features/investment_db/data/api_keys.dart';
import 'package:financial_calculator/services/diagnostics_log.dart';
import 'package:financial_calculator/services/secure_key_store.dart';
import 'package:financial_calculator/services/workspace_backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late MemorySecretBackend mockKeychain;

  setUp(() {
    mockKeychain = MemorySecretBackend();
    SecureKeyStore.instance.setBackendForTesting(mockKeychain);
    DiagnosticsLog.instance.clear();
  });

  tearDown(() {
    SecureKeyStore.instance.setBackendForTesting(null);
  });

  group('SecureKeyStore & ApiKeys (#288)', () {
    test('writes, reads, verifies, and deletes strictly in keychain', () async {
      SharedPreferences.setMockInitialValues({});
      await ApiKeys.setFredKey('  my_secret_fred_key  ');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('api_key_fred'), isFalse);
      expect(await ApiKeys.getFredKey(), equals('my_secret_fred_key'));
      final status = await ApiKeys.getFredKeyStatus();
      expect(status.source, equals(SecretSource.keychain));
      expect(status.hasValue, isTrue);

      await ApiKeys.setFredKey('');
      expect(await ApiKeys.getFredKey(), isEmpty);
      expect((await ApiKeys.getFredKeyStatus()).source, equals(SecretSource.none));
    });

    test('migrates legacy SharedPreferences entry and deletes plaintext copy',
        () async {
      SharedPreferences.setMockInitialValues({
        'api_key_fred': 'legacy_plaintext_key_123',
      });
      final res = await SecureKeyStore.instance.readWithStatus(
        SecureKeyStore.fredApiKey,
        legacyPrefsKey: SecureKeyStore.fredApiKey,
      );
      expect(res.value, equals('legacy_plaintext_key_123'));
      expect(res.status.source, equals(SecretSource.keychain));

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('api_key_fred'), isFalse);
      expect(await mockKeychain.read('api_key_fred'), equals('legacy_plaintext_key_123'));

      // Secret value must NEVER appear in diagnostics logs.
      final logs = DiagnosticsLog.instance.chronological
          .map((e) => e.message)
          .join('\n');
      expect(logs, isNot(contains('legacy_plaintext_key_123')));
    });

    test('preserves legacy key and warns if keychain write fails', () async {
      mockKeychain.shouldFailWrite = true;
      SharedPreferences.setMockInitialValues({
        'api_key_fred': 'keep_me_alive_key',
      });
      final res = await SecureKeyStore.instance.readWithStatus(
        SecureKeyStore.fredApiKey,
        legacyPrefsKey: SecureKeyStore.fredApiKey,
      );
      expect(res.value, equals('keep_me_alive_key'));
      expect(res.status.source, equals(SecretSource.legacyPrefsFallback));
      expect(res.status.warning, isNotNull);
      expect(res.status.warning, isNot(contains('keep_me_alive_key')));

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('api_key_fred'), equals('keep_me_alive_key'));
    });

    test('scrubs leftover plaintext copy when keychain already has key',
        () async {
      await mockKeychain.write('api_key_fred', 'keychain_winner');
      SharedPreferences.setMockInitialValues({
        'api_key_fred': 'stale_plaintext',
      });
      final val = await ApiKeys.getFredKey();
      expect(val, equals('keychain_winner'));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('api_key_fred'), isFalse);
    });

    test('UnsupportedWebSecretBackend disables reads and rejects writes',
        () async {
      SecureKeyStore.instance
          .setBackendForTesting(const UnsupportedWebSecretBackend());
      SharedPreferences.setMockInitialValues({'api_key_fred': 'ignored_on_web'});

      final res = await SecureKeyStore.instance.readWithStatus(
        SecureKeyStore.fredApiKey,
        legacyPrefsKey: SecureKeyStore.fredApiKey,
      );
      expect(res.value, isEmpty);
      expect(res.status.isWebDisabled, isTrue);
      expect(
        () => SecureKeyStore.instance.write(
          SecureKeyStore.fredApiKey,
          'nope',
        ),
        throwsUnsupportedError,
      );
    });

    test('setFredKey empty clears both keychain and legacy pref', () async {
      await mockKeychain.write('api_key_fred', 'kc_val');
      SharedPreferences.setMockInitialValues({'api_key_fred': 'legacy_val'});
      await ApiKeys.setFredKey('');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('api_key_fred'), isFalse);
      expect(await mockKeychain.read('api_key_fred'), isNull);
    });

    test('WorkspaceBackupService keeps excluding api_key_* secrets', () async {
      SharedPreferences.setMockInitialValues({
        'api_key_fred': 'DO_NOT_EXPORT',
        'api_key_ai_gemini': 'DO_NOT_EXPORT_AI',
      });
      final prefs = await SharedPreferences.getInstance();
      final exported = await WorkspaceBackupService.exportBackupJson(prefs: prefs);
      expect(exported, isNot(contains('DO_NOT_EXPORT')));
      expect(exported, isNot(contains('api_key_ai_gemini')));
    });
  });
}

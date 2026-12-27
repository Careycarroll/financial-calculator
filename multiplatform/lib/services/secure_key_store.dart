import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'diagnostics_log.dart';

/// Storage origin reported by [SecureKeyStore] without ever exposing secret values.
enum SecretSource {
  none,
  keychain,
  legacyPrefsFallback,
  webDisabled,
}

/// Non-secret metadata describing where a secret was resolved from.
class SecretStatus {
  final SecretSource source;
  final bool hasValue;
  final String? warning;

  const SecretStatus({
    required this.source,
    required this.hasValue,
    this.warning,
  });

  bool get isWebDisabled => source == SecretSource.webDisabled;
}

/// Minimal backend contract so OS keychain storage stays testable without
/// prompting system dialogs in unit tests.
abstract class SecretBackend {
  bool get isSupported;
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Platform-native backend using `flutter_secure_storage` (macOS Keychain login
/// store for ad-hoc/unsigned sandbox compatibility, Android Keystore AES-GCM).
class FlutterSecureStorageBackend implements SecretBackend {
  FlutterSecureStorageBackend()
      : _storage = const FlutterSecureStorage(
          aOptions: AndroidOptions(),
          mOptions: MacOsOptions(usesDataProtectionKeychain: false),
        );

  final FlutterSecureStorage _storage;

  @override
  bool get isSupported => !kIsWeb;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Web policy backend (#288): API keys are intentionally disabled on Web so
/// secrets are never stored in browser storage or transmitted from a browser.
class UnsupportedWebSecretBackend implements SecretBackend {
  const UnsupportedWebSecretBackend();

  @override
  bool get isSupported => false;

  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {
    throw UnsupportedError(
      'API keys are disabled on Web builds for security. Use desktop or mobile.',
    );
  }

  @override
  Future<void> delete(String key) async {}
}

/// Pure in-memory backend reserved strictly for unit tests.
class MemorySecretBackend implements SecretBackend {
  final Map<String, String> _store = {};
  bool shouldFailWrite;
  bool shouldFailRead;

  MemorySecretBackend({
    this.shouldFailWrite = false,
    this.shouldFailRead = false,
  });

  @override
  bool get isSupported => true;

  @override
  Future<String?> read(String key) async {
    if (shouldFailRead) throw StateError('Simulated keychain read failure');
    return _store[key];
  }

  @override
  Future<void> write(String key, String value) async {
    if (shouldFailWrite) throw StateError('Simulated keychain write failure');
    _store[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _store.remove(key);
  }
}

/// Centralized OS keychain / Android Keystore secret store shared by FRED
/// (`#288`) and upcoming BYOK AI provider keys (`#319`).
///
/// Guarantees:
/// - **Desktop/mobile:** stores secrets in OS Keychain / Keystore via
///   `flutter_secure_storage` (with `usesDataProtectionKeychain: false` on macOS
///   so sandboxed ad-hoc builds never hit `-34018 errSecMissingEntitlement`).
/// - **Web (`kIsWeb`):** disabled completely — returns `''` and refuses writes.
/// - **Never logs secret values** to `DiagnosticsLog` or exception text.
/// - **Safe one-time migration:** copies legacy plaintext `SharedPreferences`
///   entries, reads back to verify equality, and only then removes plaintext.
class SecureKeyStore {
  SecureKeyStore._internal();
  static final SecureKeyStore instance = SecureKeyStore._internal();

  /// Canonical secret keys (all share the `api_key_` prefix excluded by
  /// `WorkspaceBackupService`).
  static const String fredApiKey = 'api_key_fred';
  static const String aiGeminiApiKey = 'api_key_ai_gemini';
  static const String aiOpenAiApiKey = 'api_key_ai_openai';
  static const String aiAnthropicApiKey = 'api_key_ai_anthropic';
  static const String aiCustomApiKey = 'api_key_ai_custom';

  SecretBackend? _overrideBackend;
  SecretBackend get _backend =>
      _overrideBackend ??
      (kIsWeb
          ? const UnsupportedWebSecretBackend()
          : FlutterSecureStorageBackend());

  final Map<String, String?> _lastWarning = {};

  bool get isSupported => _backend.isSupported;

  /// Overrides the storage backend in unit tests.
  void setBackendForTesting(SecretBackend? backend) {
    _overrideBackend = backend;
    _lastWarning.clear();
  }

  /// Reads [key] from OS keychain, optionally migrating a legacy plaintext
  /// `SharedPreferences` copy at [legacyPrefsKey] once and scrubbing it only
  /// after verified read-back.
  Future<({String value, SecretStatus status})> readWithStatus(
    String key, {
    String? legacyPrefsKey,
  }) async {
    if (!isSupported) {
      return const (
        value: '',
        status: SecretStatus(
          source: SecretSource.webDisabled,
          hasValue: false,
          warning: 'API keys are disabled on Web for security.',
        ),
      );
    }

    String? secureValue;
    try {
      secureValue = (await _backend.read(key))?.trim();
      _lastWarning.remove(key);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'SecureKeyStore',
        'Failed to read $key from OS keychain',
        e,
      );
      _lastWarning[key] = 'OS keychain read failed ($e).';
    }

    final prefs = legacyPrefsKey == null
        ? null
        : await SharedPreferences.getInstance();
    final legacyValue = legacyPrefsKey == null
        ? ''
        : (prefs!.getString(legacyPrefsKey) ?? '').trim();

    if (secureValue != null && secureValue.isNotEmpty) {
      // Scrub any leftover plaintext duplicate now that keychain holds the key.
      if (legacyPrefsKey != null && prefs!.containsKey(legacyPrefsKey)) {
        await prefs.remove(legacyPrefsKey);
        DiagnosticsLog.instance.log(
          'SecureKeyStore',
          'Removed leftover plaintext preference for $legacyPrefsKey',
        );
      }
      return (
        value: secureValue,
        status: const SecretStatus(
          source: SecretSource.keychain,
          hasValue: true,
        ),
      );
    }

    if (legacyValue.isNotEmpty && legacyPrefsKey != null) {
      try {
        await _backend.write(key, legacyValue);
        final verified = (await _backend.read(key))?.trim();
        if (verified != legacyValue) {
          throw StateError('Keychain read-back verification mismatch');
        }
        await prefs!.remove(legacyPrefsKey);
        _lastWarning.remove(key);
        DiagnosticsLog.instance.log(
          'SecureKeyStore',
          'Migrated $legacyPrefsKey to OS keychain and deleted plaintext copy',
        );
        return (
          value: legacyValue,
          status: const SecretStatus(
            source: SecretSource.keychain,
            hasValue: true,
          ),
        );
      } catch (e) {
        final msg =
            'Could not migrate $legacyPrefsKey to OS keychain; keeping legacy entry temporarily ($e).';
        _lastWarning[key] = msg;
        DiagnosticsLog.reportRecoverable(
          'SecureKeyStore',
          'Migration failed for $legacyPrefsKey; preserving legacy value',
          e,
        );
        return (
          value: legacyValue,
          status: SecretStatus(
            source: SecretSource.legacyPrefsFallback,
            hasValue: true,
            warning: msg,
          ),
        );
      }
    }

    return (
      value: '',
      status: SecretStatus(
        source: SecretSource.none,
        hasValue: false,
        warning: _lastWarning[key],
      ),
    );
  }

  Future<String> read(String key, {String? legacyPrefsKey}) async =>
      (await readWithStatus(key, legacyPrefsKey: legacyPrefsKey)).value;

  /// Writes [value] to OS keychain (or deletes from both keychain and
  /// [legacyPrefsKey] when empty). Never stores plaintext on Web.
  Future<void> write(
    String key,
    String value, {
    String? legacyPrefsKey,
  }) async {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      await delete(key, legacyPrefsKey: legacyPrefsKey);
      return;
    }
    if (!isSupported) {
      throw UnsupportedError(
        'API keys are disabled on Web builds for security. Use desktop or mobile.',
      );
    }
    await _backend.write(key, trimmed);
    final verified = (await _backend.read(key))?.trim();
    if (verified != trimmed) {
      throw StateError('Keychain read-back verification failed for $key');
    }
    _lastWarning.remove(key);
    if (legacyPrefsKey != null) {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.containsKey(legacyPrefsKey)) {
        await prefs.remove(legacyPrefsKey);
      }
    }
  }

  Future<void> delete(String key, {String? legacyPrefsKey}) async {
    if (isSupported) {
      try {
        await _backend.delete(key);
      } catch (e) {
        DiagnosticsLog.reportRecoverable(
          'SecureKeyStore',
          'Failed to delete $key from OS keychain',
          e,
        );
      }
    }
    _lastWarning.remove(key);
    if (legacyPrefsKey != null) {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.containsKey(legacyPrefsKey)) {
        await prefs.remove(legacyPrefsKey);
      }
    }
  }
}

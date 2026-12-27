import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/secure_key_store.dart';

class ApiKeys {
  static const _fredKeyPref = SecureKeyStore.fredApiKey;
  static const _syncConcurrencyPref = 'sync_concurrency';
  static const _minEquityDollarVolMPref = 'min_equity_dollar_vol_m';
  static const _minEtfDollarVolMPref = 'min_etf_dollar_vol_m';
  static const _autoImportOnStartupPref = 'auto_import_on_startup';
  static const _lastAutoImportAtPref = 'last_auto_import_at';
  static const _lastAutoImportStatusPref = 'last_auto_import_status';

  static Future<bool> getAutoImportOnStartup() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_autoImportOnStartupPref) ?? false;
  }

  static Future<void> setAutoImportOnStartup(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoImportOnStartupPref, enabled);
  }

  static Future<String?> getLastAutoImportAt() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_lastAutoImportAtPref);
  }

  static Future<void> setLastAutoImportAt(String? iso) async {
    final prefs = await SharedPreferences.getInstance();
    if (iso == null || iso.isEmpty) {
      await prefs.remove(_lastAutoImportAtPref);
    } else {
      await prefs.setString(_lastAutoImportAtPref, iso);
    }
  }

  static Future<String> getLastAutoImportStatus() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_lastAutoImportStatusPref) ?? '';
  }

  static Future<void> setLastAutoImportStatus(String status) async {
    final prefs = await SharedPreferences.getInstance();
    if (status.isEmpty) {
      await prefs.remove(_lastAutoImportStatusPref);
    } else {
      await prefs.setString(_lastAutoImportStatusPref, status);
    }
  }

  static Future<String> getFredKey() => SecureKeyStore.instance.read(
        SecureKeyStore.fredApiKey,
        legacyPrefsKey: _fredKeyPref,
      );

  static Future<SecretStatus> getFredKeyStatus() async =>
      (await SecureKeyStore.instance.readWithStatus(
        SecureKeyStore.fredApiKey,
        legacyPrefsKey: _fredKeyPref,
      ))
          .status;

  static Future<void> setFredKey(String value) => SecureKeyStore.instance.write(
        SecureKeyStore.fredApiKey,
        value,
        legacyPrefsKey: _fredKeyPref,
      );

  static Future<int> getSyncConcurrency() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getInt(_syncConcurrencyPref) ?? 20).clamp(1, 30);
  }

  static Future<void> setSyncConcurrency(int value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_syncConcurrencyPref, value.clamp(1, 30));
  }

  static Future<double> getMinEquityDollarVolM() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getDouble(_minEquityDollarVolMPref) ?? 25.0).clamp(1.0, 200.0);
  }

  static Future<void> setMinEquityDollarVolM(double value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_minEquityDollarVolMPref, value.clamp(1.0, 200.0));
  }

  static Future<double> getMinEtfDollarVolM() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getDouble(_minEtfDollarVolMPref) ?? 5.0).clamp(1.0, 100.0);
  }

  static Future<void> setMinEtfDollarVolM(double value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_minEtfDollarVolMPref, value.clamp(1.0, 100.0));
  }
}

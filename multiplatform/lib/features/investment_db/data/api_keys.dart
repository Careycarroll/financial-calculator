import 'package:shared_preferences/shared_preferences.dart';

class ApiKeys {
  static const _fredKeyPref = 'api_key_fred';
  static const _syncConcurrencyPref = 'sync_concurrency';
  static const _minEquityDollarVolMPref = 'min_equity_dollar_vol_m';
  static const _minEtfDollarVolMPref = 'min_etf_dollar_vol_m';

  static Future<String> getFredKey() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(_fredKeyPref) ?? '').trim();
  }

  static Future<void> setFredKey(String value) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      await prefs.remove(_fredKeyPref);
    } else {
      await prefs.setString(_fredKeyPref, trimmed);
    }
  }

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

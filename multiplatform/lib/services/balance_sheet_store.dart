import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/balance_sheet_engine.dart';
import 'diagnostics_log.dart';

/// Persistent local workspace storage for Personal Balance Sheet entries (#239).
class BalanceSheetStore extends ChangeNotifier {
  static const String prefsKey = 'fc_balance_sheet_v1';

  BalanceSheetStore._internal();
  static final BalanceSheetStore instance = BalanceSheetStore._internal();

  bool _loaded = false;
  BalanceSheetInput _data = BalanceSheetInput.defaults();

  BalanceSheetInput get data => _data;

  Future<void> reload() async {
    _data = BalanceSheetInput.defaults();
    _loaded = false;
    await ensureLoaded();
    notifyListeners();
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _data = BalanceSheetInput.fromJson(
            Map<String, dynamic>.from(decoded),
          );
          notifyListeners();
        }
      }
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'BalanceSheet',
        'Failed to load saved balance sheet',
        e,
      );
    }
  }

  Future<void> update(BalanceSheetInput next) async {
    _data = next;
    await save();
  }

  Future<void> save() async {
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefsKey, jsonEncode(_data.toJson()));
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'BalanceSheet',
        'Failed to save balance sheet',
        e,
      );
    }
  }

  Future<void> resetToDefaults() async {
    _data = BalanceSheetInput.defaults();
    await save();
  }
}

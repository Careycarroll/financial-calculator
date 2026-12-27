import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/tax_loss_harvesting_engine.dart';
import 'diagnostics_log.dart';

/// Persistent local workspace storage for Tax-Loss Harvesting tax lots &
/// wash-sale purchase activity (#298).
class TaxLotsStore extends ChangeNotifier {
  static const String prefsKey = 'fc_tax_lots_v1';

  TaxLotsStore._internal();
  static final TaxLotsStore instance = TaxLotsStore._internal();

  bool _loaded = false;
  List<TaxLotEntry> _lots = defaultSampleTaxLots();
  List<WashSaleActivity> _purchases = const [];

  List<TaxLotEntry> get lots => List.unmodifiable(_lots);
  List<WashSaleActivity> get purchases => List.unmodifiable(_purchases);

  Future<void> reload() async {
    _lots = defaultSampleTaxLots();
    _purchases = const [];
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
          final rawLots = decoded['lots'];
          if (rawLots is List) {
            _lots = [
              for (final item in rawLots)
                if (item is Map)
                  TaxLotEntry.fromJson(Map<String, dynamic>.from(item)),
            ];
          }
          final rawTx = decoded['purchases'];
          if (rawTx is List) {
            _purchases = [
              for (final item in rawTx)
                if (item is Map)
                  WashSaleActivity.fromJson(Map<String, dynamic>.from(item)),
            ];
          }
          notifyListeners();
        }
      }
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'TaxLots',
        'Failed to load saved tax lots',
        e,
      );
    }
  }

  Future<void> setData({
    required List<TaxLotEntry> lots,
    required List<WashSaleActivity> purchases,
  }) async {
    _lots = List<TaxLotEntry>.from(lots);
    _purchases = List<WashSaleActivity>.from(purchases);
    await save();
  }

  Future<void> save() async {
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        prefsKey,
        jsonEncode({
          'lots': [for (final l in _lots) l.toJson()],
          'purchases': [for (final p in _purchases) p.toJson()],
        }),
      );
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'TaxLots',
        'Failed to save tax lots',
        e,
      );
    }
  }

  Future<void> resetToDefaults() async {
    _lots = defaultSampleTaxLots();
    _purchases = const [];
    await save();
  }
}

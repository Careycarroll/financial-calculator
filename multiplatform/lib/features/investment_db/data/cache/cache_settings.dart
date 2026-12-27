import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../services/diagnostics_log.dart';

/// Persisted user-adjustable cache retention settings.
class CacheSettings extends ChangeNotifier {
  CacheSettings({
    this._feedCacheMinutes = 15,
    this._snapshotCacheDays = 1,
    this._tickerCacheDays = 7,
  });

  static const String _feedMinutesKey = 'cr_setting_feed_minutes';
  static const String _snapshotDaysKey = 'cr_setting_snapshot_days';
  static const String _tickerDaysKey = 'cr_setting_ticker_days';

  static const List<int> feedMinuteOptions = [
    15,
    60,
    6 * 60,
    24 * 60,
    3 * 24 * 60,
    7 * 24 * 60,
  ];
  static const List<int> dayOptions = [1, 3, 7, 14, 30];

  int _feedCacheMinutes;
  int _snapshotCacheDays;
  int _tickerCacheDays;
  SharedPreferences? _prefs;

  int get feedCacheMinutes => _feedCacheMinutes;
  int get snapshotCacheDays => _snapshotCacheDays;
  int get tickerCacheDays => _tickerCacheDays;

  Duration get feedTtl => Duration(minutes: _feedCacheMinutes);
  Duration get snapshotTtl => Duration(days: _snapshotCacheDays);
  Duration get tickerTtl => Duration(days: _tickerCacheDays);

  /// Loads saved cache settings from `SharedPreferences` without blocking startup.
  Future<void> load() async {
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      final savedFeed = prefs.getInt(_feedMinutesKey);
      final savedSnapshot = prefs.getInt(_snapshotDaysKey);
      final savedTicker = prefs.getInt(_tickerDaysKey);

      var changed = false;
      if (savedFeed != null && feedMinuteOptions.contains(savedFeed)) {
        _feedCacheMinutes = savedFeed;
        changed = true;
      }
      if (savedSnapshot != null && dayOptions.contains(savedSnapshot)) {
        _snapshotCacheDays = savedSnapshot;
        changed = true;
      }
      if (savedTicker != null && dayOptions.contains(savedTicker)) {
        _tickerCacheDays = savedTicker;
        changed = true;
      }
      if (changed) notifyListeners();
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'CacheSettings',
        'Failed to load cache settings',
        e,
      );
    }
  }

  Future<void> setFeedCacheMinutes(int minutes) async {
    if (_feedCacheMinutes == minutes) return;
    _feedCacheMinutes = minutes;
    notifyListeners();
    await _saveInt(_feedMinutesKey, minutes);
  }

  Future<void> setSnapshotCacheDays(int days) async {
    if (_snapshotCacheDays == days) return;
    _snapshotCacheDays = days;
    notifyListeners();
    await _saveInt(_snapshotDaysKey, days);
  }

  Future<void> setTickerCacheDays(int days) async {
    if (_tickerCacheDays == days) return;
    _tickerCacheDays = days;
    notifyListeners();
    await _saveInt(_tickerDaysKey, days);
  }

  Future<void> _saveInt(String key, int value) async {
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      await prefs.setInt(key, value);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'CacheSettings',
        'Failed to save cache setting "$key"',
        e,
      );
    }
  }

  static String formatMinutesLabel(int minutes) {
    if (minutes < 60) return '$minutes min';
    if (minutes < 24 * 60) {
      final hours = minutes ~/ 60;
      return hours == 1 ? '1 hour' : '$hours hours';
    }
    final days = minutes ~/ (24 * 60);
    return days == 1 ? '1 day' : '$days days';
  }

  static String formatDaysLabel(int days) => days == 1 ? '1 day' : '$days days';
}

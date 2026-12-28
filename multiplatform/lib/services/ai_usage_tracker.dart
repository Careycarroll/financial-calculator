import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_chat_service.dart';
import 'ai_provider_config.dart';
import 'diagnostics_log.dart';

/// Device-local aggregate daily usage for a single AI provider.
/// Never stores prompts, chat transcripts, or API keys.
class ProviderDailyUsage {
  final int requests;
  final int inputTokens;
  final int outputTokens;
  final int estimatedTokens;
  final int rateLimits;
  final bool quotaExhausted;
  final AiLimitKind? lastErrorKind;
  final DateTime? cooldownUntil;
  final String? lastQuotaMetric;
  final String? lastQuotaId;
  final String? lastRateLimitMessage;

  const ProviderDailyUsage({
    this.requests = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.estimatedTokens = 0,
    this.rateLimits = 0,
    this.quotaExhausted = false,
    this.lastErrorKind,
    this.cooldownUntil,
    this.lastQuotaMetric,
    this.lastQuotaId,
    this.lastRateLimitMessage,
  });

  int get totalTokens => inputTokens + outputTokens + estimatedTokens;

  ProviderDailyUsage copyWith({
    int? requests,
    int? inputTokens,
    int? outputTokens,
    int? estimatedTokens,
    int? rateLimits,
    bool? quotaExhausted,
    AiLimitKind? lastErrorKind,
    bool clearErrorKind = false,
    DateTime? cooldownUntil,
    bool clearCooldown = false,
    String? lastQuotaMetric,
    String? lastQuotaId,
    String? lastRateLimitMessage,
  }) =>
      ProviderDailyUsage(
        requests: requests ?? this.requests,
        inputTokens: inputTokens ?? this.inputTokens,
        outputTokens: outputTokens ?? this.outputTokens,
        estimatedTokens: estimatedTokens ?? this.estimatedTokens,
        rateLimits: rateLimits ?? this.rateLimits,
        quotaExhausted: quotaExhausted ?? this.quotaExhausted,
        lastErrorKind:
            clearErrorKind ? null : (lastErrorKind ?? this.lastErrorKind),
        cooldownUntil:
            clearCooldown ? null : (cooldownUntil ?? this.cooldownUntil),
        lastQuotaMetric:
            clearErrorKind ? null : (lastQuotaMetric ?? this.lastQuotaMetric),
        lastQuotaId: clearErrorKind ? null : (lastQuotaId ?? this.lastQuotaId),
        lastRateLimitMessage: clearErrorKind
            ? null
            : (lastRateLimitMessage ?? this.lastRateLimitMessage),
      );

  Map<String, dynamic> toJson() => {
        'requests': requests,
        'inputTokens': inputTokens,
        'outputTokens': outputTokens,
        'estimatedTokens': estimatedTokens,
        'rateLimits': rateLimits,
        'quotaExhausted': quotaExhausted,
        if (lastErrorKind != null) 'lastErrorKind': lastErrorKind!.name,
        if (cooldownUntil != null)
          'cooldownUntil': cooldownUntil!.toUtc().toIso8601String(),
        if (lastQuotaMetric != null) 'lastQuotaMetric': lastQuotaMetric,
        if (lastQuotaId != null) 'lastQuotaId': lastQuotaId,
        if (lastRateLimitMessage != null)
          'lastRateLimitMessage': lastRateLimitMessage,
      };

  static int _asInt(Object? raw) => switch (raw) {
        int v => v < 0 ? 0 : v,
        num v => v < 0 ? 0 : v.round(),
        String v => (int.tryParse(v) ?? 0) < 0 ? 0 : (int.tryParse(v) ?? 0),
        _ => 0,
      };

  factory ProviderDailyUsage.fromJson(Map<String, dynamic> json) {
    final kindRaw = json['lastErrorKind']?.toString();
    final kind = kindRaw == null
        ? null
        : AiLimitKind.values.where((k) => k.name == kindRaw).firstOrNull;
    final cooldownRaw = json['cooldownUntil']?.toString();
    final cooldown =
        cooldownRaw == null ? null : DateTime.tryParse(cooldownRaw)?.toUtc();
    return ProviderDailyUsage(
      requests: _asInt(json['requests']),
      inputTokens: _asInt(json['inputTokens']),
      outputTokens: _asInt(json['outputTokens']),
      estimatedTokens: _asInt(json['estimatedTokens']),
      rateLimits: _asInt(json['rateLimits']),
      quotaExhausted: json['quotaExhausted'] == true,
      lastErrorKind: kind,
      cooldownUntil: cooldown,
      lastQuotaMetric: json['lastQuotaMetric']?.toString(),
      lastQuotaId: json['lastQuotaId']?.toString(),
      lastRateLimitMessage: json['lastRateLimitMessage']?.toString(),
    );
  }
}

/// Tracks device-local daily aggregate AI request/token counts and live
/// rate-limit cooldowns across the side drawer, modal dialog, and settings.
///
/// Persisted under `fc_ai_usage_v1` in `SharedPreferences` (explicitly
/// excluded from workspace backups, and stores zero prompts or secrets).
class AiUsageTracker extends ChangeNotifier {
  static const String prefsKey = 'fc_ai_usage_v1';

  AiUsageTracker._internal();
  static final AiUsageTracker instance = AiUsageTracker._internal();

  bool _loaded = false;
  String _dayKey = '';
  final Map<AiProvider, ProviderDailyUsage> _byProvider = {};
  final Map<AiProvider, AiRateLimitSnapshot> _latestHeaders = {};
  DateTime Function()? _nowUtcProvider;

  DateTime _nowUtc() => (_nowUtcProvider?.call() ?? DateTime.now()).toUtc();

  static String dayKeyFor(DateTime utc) {
    final y = utc.year.toString().padLeft(4, '0');
    final m = utc.month.toString().padLeft(2, '0');
    final d = utc.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Overrides clock in unit tests to verify day rollover and cooldown math.
  void setClockForTesting(DateTime Function()? nowUtcProvider) {
    _nowUtcProvider = nowUtcProvider;
  }

  String get currentDayKey {
    _rolloverIfNeeded();
    return _dayKey;
  }

  bool _rolloverIfNeeded() {
    final today = dayKeyFor(_nowUtc());
    if (_dayKey == today) return false;
    _dayKey = today;
    _byProvider.clear();
    _latestHeaders.clear();
    return true;
  }

  Future<void> reload() async {
    _loaded = false;
    _dayKey = '';
    _byProvider.clear();
    _latestHeaders.clear();
    await ensureLoaded();
    notifyListeners();
  }

  Future<void> ensureLoaded() async {
    if (_loaded) {
      if (_rolloverIfNeeded()) {
        unawaited(_persist());
        notifyListeners();
      }
      return;
    }
    _loaded = true;
    final today = dayKeyFor(_nowUtc());
    _dayKey = today;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      if (raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const FormatException('Expected JSON object');
      }
      final storedDay = decoded['dayKey']?.toString() ?? '';
      if (storedDay != today) {
        // Fresh UTC day — discard stale counters cleanly.
        unawaited(_persist());
        return;
      }
      final byProv = decoded['byProvider'];
      if (byProv is Map) {
        for (final entry in byProv.entries) {
          final p = AiProvider.values
              .where((v) => v.name == entry.key.toString())
              .firstOrNull;
          if (p != null && entry.value is Map) {
            _byProvider[p] = ProviderDailyUsage.fromJson(
              Map<String, dynamic>.from(entry.value as Map),
            );
          }
        }
      }
      notifyListeners();
    } catch (e) {
      _byProvider.clear();
      DiagnosticsLog.reportRecoverable(
        'AiUsageTracker',
        'Reset malformed daily AI usage state',
        e,
      );
    }
  }

  ProviderDailyUsage usageFor(AiProvider provider) {
    _rolloverIfNeeded();
    return _byProvider[provider] ?? const ProviderDailyUsage();
  }

  AiRateLimitSnapshot? latestRateLimit(AiProvider provider) {
    _rolloverIfNeeded();
    return _latestHeaders[provider];
  }

  Duration remainingCooldown(AiProvider provider, {DateTime? nowUtc}) {
    final u = usageFor(provider);
    final until = u.cooldownUntil;
    if (until == null) return Duration.zero;
    final diff = until.difference((nowUtc ?? _nowUtc()).toUtc());
    return diff > Duration.zero ? diff : Duration.zero;
  }

  bool isQuotaExhaustedToday(AiProvider provider) =>
      !provider.isLocal && usageFor(provider).quotaExhausted;

  void recordSuccess({
    required AiProvider provider,
    AiTokenUsage? usage,
    int estimatedTokens = 0,
    AiRateLimitSnapshot? rateLimit,
  }) {
    _rolloverIfNeeded();
    final cur = _byProvider[provider] ?? const ProviderDailyUsage();
    final hasReal = usage != null && usage.hasData;
    final inTok = hasReal ? (usage.inputTokens ?? 0) : 0;
    final outTok = hasReal ? (usage.outputTokens ?? 0) : 0;
    final estTok = hasReal ? 0 : (estimatedTokens > 0 ? estimatedTokens : 0);
    _byProvider[provider] = cur.copyWith(
      requests: cur.requests + 1,
      inputTokens: cur.inputTokens + inTok,
      outputTokens: cur.outputTokens + outTok,
      estimatedTokens: cur.estimatedTokens + estTok,
      quotaExhausted: false,
      clearErrorKind: true,
      clearCooldown: true,
    );
    if (rateLimit != null && rateLimit.hasData) {
      _latestHeaders[provider] = rateLimit;
    }
    notifyListeners();
    unawaited(_persist());
  }

  void recordRateLimit(AiRateLimitException e) {
    _rolloverIfNeeded();
    final cur = _byProvider[e.provider] ?? const ProviderDailyUsage();
    final cooldownUntil = (e.retryAfter != null && e.retryAfter! > Duration.zero)
        ? _nowUtc().add(e.retryAfter!)
        : null;
    _byProvider[e.provider] = cur.copyWith(
      rateLimits: cur.rateLimits + 1,
      quotaExhausted: e.isQuotaOrBillingExhausted || cur.quotaExhausted,
      lastErrorKind: e.kind,
      cooldownUntil: cooldownUntil,
      clearCooldown: cooldownUntil == null,
      lastQuotaMetric: e.quotaMetric,
      lastQuotaId: e.quotaId,
      lastRateLimitMessage: e.message,
    );
    if (e.rateLimit != null && e.rateLimit!.hasData) {
      _latestHeaders[e.provider] = e.rateLimit!;
    }
    DiagnosticsLog.instance.log(
      'AiUsage',
      '${e.provider.shortLabel} (${e.model}) ${e.kind.name}: ${e.message}',
      tag: DiagnosticTag.warn,
    );
    notifyListeners();
    unawaited(_persist());
  }

  void clearCooldown(AiProvider provider) {
    _rolloverIfNeeded();
    final cur = _byProvider[provider];
    if (cur == null) return;
    _byProvider[provider] = cur.copyWith(clearCooldown: true);
    notifyListeners();
    unawaited(_persist());
  }

  Future<void> resetToday([AiProvider? provider]) async {
    _rolloverIfNeeded();
    if (provider == null) {
      _byProvider.clear();
      _latestHeaders.clear();
    } else {
      _byProvider.remove(provider);
      _latestHeaders.remove(provider);
    }
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = {
        'dayKey': _dayKey,
        'byProvider': {
          for (final e in _byProvider.entries) e.key.name: e.value.toJson(),
        },
      };
      await prefs.setString(prefsKey, jsonEncode(payload));
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'AiUsageTracker',
        'Failed to persist daily AI usage counters',
        e,
      );
    }
  }
}

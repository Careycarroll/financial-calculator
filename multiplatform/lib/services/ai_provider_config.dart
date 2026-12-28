import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/ai_tool_models.dart';
import 'diagnostics_log.dart';
import 'secure_key_store.dart';

/// Supported BYOK AI providers (#319).
enum AiProvider {
  gemini,
  openAi,
  anthropic,
  ollama,
  openAiCompatible,
}

extension AiProviderMeta on AiProvider {
  String get label => switch (this) {
        AiProvider.gemini => 'Google Gemini',
        AiProvider.openAi => 'OpenAI (GPT)',
        AiProvider.anthropic => 'Anthropic (Claude)',
        AiProvider.ollama => 'Ollama (Local)',
        AiProvider.openAiCompatible => 'OpenAI-Compatible',
      };

  String get shortLabel => switch (this) {
        AiProvider.gemini => 'Gemini',
        AiProvider.openAi => 'OpenAI',
        AiProvider.anthropic => 'Claude',
        AiProvider.ollama => 'Ollama',
        AiProvider.openAiCompatible => 'Custom',
      };

  bool get requiresApiKey => this != AiProvider.ollama;

  bool get isLocal => this == AiProvider.ollama;

  bool get supportsCustomBaseUrl =>
      this == AiProvider.ollama || this == AiProvider.openAiCompatible;

  String get defaultModel => switch (this) {
        AiProvider.gemini => 'gemini-2.5-flash',
        AiProvider.openAi => 'gpt-4o-mini',
        AiProvider.anthropic => 'claude-3-5-sonnet-latest',
        AiProvider.ollama => 'llama3.2',
        AiProvider.openAiCompatible => 'gpt-4o-mini',
      };

  String get defaultBaseUrl => switch (this) {
        AiProvider.gemini => 'https://generativelanguage.googleapis.com',
        AiProvider.openAi => 'https://api.openai.com',
        AiProvider.anthropic => 'https://api.anthropic.com',
        AiProvider.ollama => 'http://localhost:11434',
        AiProvider.openAiCompatible => 'http://localhost:8000',
      };

  String? get keychainKey => switch (this) {
        AiProvider.gemini => SecureKeyStore.aiGeminiApiKey,
        AiProvider.openAi => SecureKeyStore.aiOpenAiApiKey,
        AiProvider.anthropic => SecureKeyStore.aiAnthropicApiKey,
        AiProvider.ollama => null,
        AiProvider.openAiCompatible => SecureKeyStore.aiCustomApiKey,
      };

  /// Official provider usage / rate-limit dashboard URL (null for local/custom).
  String? get usageDashboardUrl => switch (this) {
        AiProvider.gemini => 'https://aistudio.google.com/rate-limit',
        AiProvider.openAi => 'https://platform.openai.com/usage',
        AiProvider.anthropic => 'https://console.anthropic.com/settings/limits',
        AiProvider.ollama => null,
        AiProvider.openAiCompatible => null,
      };
}

/// Non-secret BYOK configuration persisted in `SharedPreferences`
/// (`fc_ai_settings_v1`) and synced via `WorkspaceBackupService`.
/// API keys NEVER live in this object — they live exclusively in [SecureKeyStore].
class AiSettings {
  static const int defaultDailyRequestWarnLimit = 20;
  static const int defaultMaxHistoryMessages = 12;
  static const int defaultMaxOutputTokens = 900;
  static const int defaultMaxGroundingChars = 8000;
  static const int defaultMaxToolRounds = 4;

  final AiProvider activeProvider;
  final Map<AiProvider, String> models;
  final Map<AiProvider, String> baseUrls;
  final int? dailyRequestWarnLimit;
  final int? dailyTokenWarnLimit;
  final int maxHistoryMessages;
  final int maxOutputTokens;
  final int maxGroundingChars;
  final AiToolMode toolMode;
  final int maxToolRounds;

  const AiSettings({
    this.activeProvider = AiProvider.gemini,
    this.models = const {},
    this.baseUrls = const {},
    this.dailyRequestWarnLimit = defaultDailyRequestWarnLimit,
    this.dailyTokenWarnLimit,
    this.maxHistoryMessages = defaultMaxHistoryMessages,
    this.maxOutputTokens = defaultMaxOutputTokens,
    this.maxGroundingChars = defaultMaxGroundingChars,
    this.toolMode = AiToolMode.nativeTools,
    this.maxToolRounds = defaultMaxToolRounds,
  });

  static int? _parsePositiveInt(Object? raw) {
    final n = switch (raw) {
      int v => v,
      num v => v.round(),
      String v => int.tryParse(v.trim()),
      _ => null,
    };
    return (n != null && n > 0) ? n : null;
  }

  String modelFor(AiProvider provider) {
    final m = models[provider]?.trim();
    return (m != null && m.isNotEmpty) ? m : provider.defaultModel;
  }

  String baseUrlFor(AiProvider provider) {
    final u = baseUrls[provider]?.trim();
    return (u != null && u.isNotEmpty) ? u : provider.defaultBaseUrl;
  }

  AiSettings copyWith({
    AiProvider? activeProvider,
    Map<AiProvider, String>? models,
    Map<AiProvider, String>? baseUrls,
    int? dailyRequestWarnLimit,
    bool clearDailyRequestWarnLimit = false,
    int? dailyTokenWarnLimit,
    bool clearDailyTokenWarnLimit = false,
    int? maxHistoryMessages,
    int? maxOutputTokens,
    int? maxGroundingChars,
    AiToolMode? toolMode,
    int? maxToolRounds,
  }) =>
      AiSettings(
        activeProvider: activeProvider ?? this.activeProvider,
        models: models ?? this.models,
        baseUrls: baseUrls ?? this.baseUrls,
        dailyRequestWarnLimit: clearDailyRequestWarnLimit
            ? null
            : (dailyRequestWarnLimit ?? this.dailyRequestWarnLimit),
        dailyTokenWarnLimit: clearDailyTokenWarnLimit
            ? null
            : (dailyTokenWarnLimit ?? this.dailyTokenWarnLimit),
        maxHistoryMessages: (maxHistoryMessages ?? this.maxHistoryMessages)
            .clamp(2, 40),
        maxOutputTokens: (maxOutputTokens ?? this.maxOutputTokens)
            .clamp(128, 4096),
        maxGroundingChars: (maxGroundingChars ?? this.maxGroundingChars)
            .clamp(2000, 32000),
        toolMode: toolMode ?? this.toolMode,
        maxToolRounds: (maxToolRounds ?? this.maxToolRounds).clamp(1, 6),
      );

  Map<String, dynamic> toJson() => {
        'activeProvider': activeProvider.name,
        'models': {
          for (final e in models.entries) e.key.name: e.value,
        },
        'baseUrls': {
          for (final e in baseUrls.entries) e.key.name: e.value,
        },
        'dailyRequestWarnLimit': dailyRequestWarnLimit,
        'dailyTokenWarnLimit': dailyTokenWarnLimit,
        'maxHistoryMessages': maxHistoryMessages,
        'maxOutputTokens': maxOutputTokens,
        'maxGroundingChars': maxGroundingChars,
        'toolMode': toolMode.name,
        'maxToolRounds': maxToolRounds,
      };

  factory AiSettings.fromJson(Map<String, dynamic> json) {
    final rawProvider = (json['activeProvider'] as String?)?.trim();
    final active = AiProvider.values.firstWhere(
      (p) => p.name == rawProvider,
      orElse: () => AiProvider.gemini,
    );
    final models = <AiProvider, String>{};
    final rawModels = json['models'];
    if (rawModels is Map) {
      for (final e in rawModels.entries) {
        final p = AiProvider.values
            .where((v) => v.name == e.key.toString())
            .firstOrNull;
        if (p != null && e.value is String && (e.value as String).trim().isNotEmpty) {
          models[p] = (e.value as String).trim();
        }
      }
    }
    final baseUrls = <AiProvider, String>{};
    final rawUrls = json['baseUrls'];
    if (rawUrls is Map) {
      for (final e in rawUrls.entries) {
        final p = AiProvider.values
            .where((v) => v.name == e.key.toString())
            .firstOrNull;
        if (p != null && e.value is String && (e.value as String).trim().isNotEmpty) {
          baseUrls[p] = (e.value as String).trim();
        }
      }
    }
    final reqWarn = json.containsKey('dailyRequestWarnLimit')
        ? _parsePositiveInt(json['dailyRequestWarnLimit'])
        : defaultDailyRequestWarnLimit;
    final tokWarn = _parsePositiveInt(json['dailyTokenWarnLimit']);
    final maxHist =
        (_parsePositiveInt(json['maxHistoryMessages']) ?? defaultMaxHistoryMessages)
            .clamp(2, 40);
    final maxOut =
        (_parsePositiveInt(json['maxOutputTokens']) ?? defaultMaxOutputTokens)
            .clamp(128, 4096);
    final maxGround =
        (_parsePositiveInt(json['maxGroundingChars']) ?? defaultMaxGroundingChars)
            .clamp(2000, 32000);
    final rawMode = json['toolMode']?.toString();
    final mode = AiToolMode.values
            .where((m) => m.name == rawMode)
            .firstOrNull ??
        AiToolMode.nativeTools;
    final maxRounds =
        (_parsePositiveInt(json['maxToolRounds']) ?? defaultMaxToolRounds)
            .clamp(1, 6);

    return AiSettings(
      activeProvider: active,
      models: models,
      baseUrls: baseUrls,
      dailyRequestWarnLimit: reqWarn,
      dailyTokenWarnLimit: tokWarn,
      maxHistoryMessages: maxHist,
      maxOutputTokens: maxOut,
      maxGroundingChars: maxGround,
      toolMode: mode,
      maxToolRounds: maxRounds,
    );
  }
}

/// Manages non-secret AI settings (`SharedPreferences`) and routes all API keys
/// strictly through `#288` [SecureKeyStore] (disabled on Web).
class AiProviderConfig extends ChangeNotifier {
  static const String prefsKey = 'fc_ai_settings_v1';

  AiProviderConfig._internal();
  static final AiProviderConfig instance = AiProviderConfig._internal();

  bool _loaded = false;
  AiSettings _settings = const AiSettings();

  AiSettings get settings => _settings;
  AiProvider get activeProvider => _settings.activeProvider;
  bool get isWebDisabled => kIsWeb || !SecureKeyStore.instance.isSupported;

  Future<void> reload() async {
    _settings = const AiSettings();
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
          _settings = AiSettings.fromJson(Map<String, dynamic>.from(decoded));
          notifyListeners();
        }
      }
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'AiProviderConfig',
        'Failed to load AI provider settings',
        e,
      );
    }
  }

  Future<void> updateSettings({
    required AiProvider activeProvider,
    required String model,
    String? baseUrl,
    int? dailyRequestWarnLimit,
    bool updateDailyRequestWarnLimit = false,
    int? dailyTokenWarnLimit,
    bool updateDailyTokenWarnLimit = false,
    int? maxHistoryMessages,
    int? maxOutputTokens,
    int? maxGroundingChars,
    AiToolMode? toolMode,
    int? maxToolRounds,
  }) async {
    final nextModels = Map<AiProvider, String>.from(_settings.models);
    final trimmedModel = model.trim();
    if (trimmedModel.isEmpty) {
      nextModels.remove(activeProvider);
    } else {
      nextModels[activeProvider] = trimmedModel;
    }

    final nextUrls = Map<AiProvider, String>.from(_settings.baseUrls);
    if (baseUrl != null) {
      final trimmedUrl = baseUrl.trim();
      if (trimmedUrl.isEmpty) {
        nextUrls.remove(activeProvider);
      } else {
        nextUrls[activeProvider] = trimmedUrl;
      }
    }

    _settings = AiSettings(
      activeProvider: activeProvider,
      models: nextModels,
      baseUrls: nextUrls,
      dailyRequestWarnLimit: updateDailyRequestWarnLimit
          ? ((dailyRequestWarnLimit != null && dailyRequestWarnLimit > 0)
              ? dailyRequestWarnLimit
              : null)
          : _settings.dailyRequestWarnLimit,
      dailyTokenWarnLimit: updateDailyTokenWarnLimit
          ? ((dailyTokenWarnLimit != null && dailyTokenWarnLimit > 0)
              ? dailyTokenWarnLimit
              : null)
          : _settings.dailyTokenWarnLimit,
      maxHistoryMessages:
          (maxHistoryMessages ?? _settings.maxHistoryMessages).clamp(2, 40),
      maxOutputTokens:
          (maxOutputTokens ?? _settings.maxOutputTokens).clamp(128, 4096),
      maxGroundingChars:
          (maxGroundingChars ?? _settings.maxGroundingChars).clamp(2000, 32000),
      toolMode: toolMode ?? _settings.toolMode,
      maxToolRounds: (maxToolRounds ?? _settings.maxToolRounds).clamp(1, 6),
    );
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefsKey, jsonEncode(_settings.toJson()));
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'AiProviderConfig',
        'Failed to save AI provider settings',
        e,
      );
    }
  }

  Future<String> getApiKey(AiProvider provider) async {
    final keyName = provider.keychainKey;
    if (keyName == null) return '';
    return SecureKeyStore.instance.read(keyName);
  }

  Future<void> setApiKey(AiProvider provider, String value) async {
    final keyName = provider.keychainKey;
    if (keyName == null) return;
    await SecureKeyStore.instance.write(keyName, value);
    notifyListeners();
  }

  Future<void> clearApiKey(AiProvider provider) async {
    final keyName = provider.keychainKey;
    if (keyName == null) return;
    await SecureKeyStore.instance.delete(keyName);
    notifyListeners();
  }
}

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
}

/// Non-secret BYOK configuration persisted in `SharedPreferences`
/// (`fc_ai_settings_v1`) and synced via `WorkspaceBackupService`.
/// API keys NEVER live in this object — they live exclusively in [SecureKeyStore].
class AiSettings {
  final AiProvider activeProvider;
  final Map<AiProvider, String> models;
  final Map<AiProvider, String> baseUrls;

  const AiSettings({
    this.activeProvider = AiProvider.gemini,
    this.models = const {},
    this.baseUrls = const {},
  });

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
  }) =>
      AiSettings(
        activeProvider: activeProvider ?? this.activeProvider,
        models: models ?? this.models,
        baseUrls: baseUrls ?? this.baseUrls,
      );

  Map<String, dynamic> toJson() => {
        'activeProvider': activeProvider.name,
        'models': {
          for (final e in models.entries) e.key.name: e.value,
        },
        'baseUrls': {
          for (final e in baseUrls.entries) e.key.name: e.value,
        },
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
    return AiSettings(
      activeProvider: active,
      models: models,
      baseUrls: baseUrls,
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

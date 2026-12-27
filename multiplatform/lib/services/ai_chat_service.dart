import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../cli/scenario_compiler.dart';
import 'ai_provider_config.dart';

/// Output produced by executing a matched `#230` scenario locally before
/// sending verified numbers to the user's chosen AI provider.
class GroundedToolRun {
  final String toolId;
  final String label;
  final String? runId;
  final bool safeForAutomation;
  final String outputJson;
  final List<String> inferredAssumptions;

  const GroundedToolRun({
    required this.toolId,
    required this.label,
    this.runId,
    required this.safeForAutomation,
    required this.outputJson,
    this.inferredAssumptions = const [],
  });
}

typedef AiScenarioGrounder = Future<GroundedToolRun?> Function(
  CompiledScenario scenario,
);

/// Single chat turn stored only in memory for the active session (#319).
class AiChatMessage {
  final String role; // 'user' | 'assistant'
  final String content;
  final String? toolBadge;
  final String? studioToolId;
  final bool isError;

  const AiChatMessage({
    required this.role,
    required this.content,
    this.toolBadge,
    this.studioToolId,
    this.isError = false,
  });
}

/// Result returned from [AiChatService.sendMessage].
class AiChatResult {
  final String reply;
  final AiProvider provider;
  final String model;
  final CompiledScenario? compiledScenario;
  final GroundedToolRun? toolRun;

  const AiChatResult({
    required this.reply,
    required this.provider,
    required this.model,
    this.compiledScenario,
    this.toolRun,
  });
}

/// Pure-Dart multi-provider BYOK chat client supporting Gemini, OpenAI/GPT,
/// Anthropic/Claude, Ollama (local), and OpenAI-compatible endpoints (#319).
///
/// Security guarantees:
/// - Gemini sends the key in `x-goog-api-key` header (never `?key=` in URL).
/// - All thrown error strings scrub the active API key via [sanitizeSecret].
class AiChatService {
  AiChatService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _defaultTimeout = Duration(seconds: 30);
  static const Duration _listModelsTimeout = Duration(seconds: 15);
  static const List<String> _openAiExcludedTokens = [
    'embedding',
    'whisper',
    'tts',
    'dall-e',
    'moderation',
    'sora',
    'gpt-image',
    'babbage',
    'davinci',
  ];

  static const String _baseSystemPrompt =
      'You are an analytical assistant embedded inside the Financial Intelligence '
      'workstation. Explain calculations clearly and concisely. When verified '
      'calculator outputs are provided in the prompt, cite those exact numbers '
      'and runId values and never invent alternative calculations.';

  /// Removes any accidental occurrence of [secret] from diagnostic or UI text.
  static String sanitizeSecret(String text, String? secret) {
    final s = secret?.trim() ?? '';
    if (s.isEmpty) return text;
    return text.replaceAll(s, '[REDACTED]');
  }

  /// Fetches available model IDs from [provider] using [apiKey] (or no key
  /// for local Ollama). Results are deduplicated and sorted alphabetically.
  Future<List<String>> listModels({
    required AiProvider provider,
    required String baseUrl,
    required String apiKey,
  }) async {
    final cleanKey = apiKey.trim();
    if (provider.requiresApiKey &&
        provider != AiProvider.openAiCompatible &&
        cleanKey.isEmpty) {
      throw StateError(
        'No API key entered for ${provider.label}. Enter or save a key first.',
      );
    }
    final cleanBase = baseUrl.trim().endsWith('/')
        ? baseUrl.trim().substring(0, baseUrl.trim().length - 1)
        : baseUrl.trim();

    try {
      final rawIds = switch (provider) {
        AiProvider.gemini => await _listGeminiModels(cleanBase, cleanKey),
        AiProvider.openAi =>
          await _listOpenAiModels(provider, cleanBase, cleanKey, filter: true),
        AiProvider.openAiCompatible =>
          await _listOpenAiModels(provider, cleanBase, cleanKey, filter: false),
        AiProvider.anthropic =>
          await _listAnthropicModels(cleanBase, cleanKey),
        AiProvider.ollama => await _listOllamaModels(cleanBase),
      };
      final unique = rawIds
          .map((id) => id.trim())
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList()
        ..sort();
      return unique;
    } on TimeoutException {
      throw StateError(
        '${provider.label} model list timed out after ${_listModelsTimeout.inSeconds}s.',
      );
    } catch (e) {
      if (e is StateError) rethrow;
      final hint =
          provider.isLocal ? ' Is Ollama running at $cleanBase?' : '';
      throw StateError(
        sanitizeSecret(
          '${provider.label} failed to list models: $e.$hint',
          cleanKey,
        ),
      );
    }
  }

  Future<List<String>> _listGeminiModels(String baseUrl, String apiKey) async {
    final uri = Uri.parse('$baseUrl/v1beta/models');
    final resp = await _client
        .get(
          uri,
          headers: {'x-goog-api-key': apiKey},
        )
        .timeout(_listModelsTimeout);
    _checkHttp(AiProvider.gemini, resp, apiKey);
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final models = (decoded['models'] as List?) ?? const [];
    final out = <String>[];
    for (final item in models) {
      if (item is! Map) continue;
      final methods = (item['supportedGenerationMethods'] as List?) ?? const [];
      final supportsGen = methods.any((m) => m.toString() == 'generateContent');
      if (!supportsGen) continue;
      final name = item['name']?.toString() ?? '';
      if (name.isEmpty) continue;
      out.add(name.startsWith('models/') ? name.substring(7) : name);
    }
    return out;
  }

  Future<List<String>> _listOpenAiModels(
    AiProvider provider,
    String baseUrl,
    String apiKey, {
    required bool filter,
  }) async {
    final uri = Uri.parse('$baseUrl/v1/models');
    final headers = <String, String>{
      if (apiKey.isNotEmpty) 'Authorization': 'Bearer $apiKey',
    };
    final resp = await _client
        .get(uri, headers: headers)
        .timeout(_listModelsTimeout);
    _checkHttp(provider, resp, apiKey);
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final data = (decoded['data'] as List?) ?? const [];
    final out = <String>[];
    for (final item in data) {
      if (item is! Map) continue;
      final id = item['id']?.toString().trim() ?? '';
      if (id.isEmpty) continue;
      if (filter) {
        final lower = id.toLowerCase();
        if (_openAiExcludedTokens.any(lower.contains)) continue;
      }
      out.add(id);
    }
    return out;
  }

  Future<List<String>> _listAnthropicModels(
    String baseUrl,
    String apiKey,
  ) async {
    final uri = Uri.parse('$baseUrl/v1/models');
    final resp = await _client
        .get(
          uri,
          headers: {
            'x-api-key': apiKey,
            'anthropic-version': '2023-06-01',
          },
        )
        .timeout(_listModelsTimeout);
    _checkHttp(AiProvider.anthropic, resp, apiKey);
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final data = (decoded['data'] as List?) ?? const [];
    return [
      for (final item in data)
        if (item is Map && (item['id']?.toString().trim().isNotEmpty ?? false))
          item['id'].toString().trim(),
    ];
  }

  Future<List<String>> _listOllamaModels(String baseUrl) async {
    final uri = Uri.parse('$baseUrl/api/tags');
    final resp = await _client.get(uri).timeout(_listModelsTimeout);
    _checkHttp(AiProvider.ollama, resp, null);
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final models = (decoded['models'] as List?) ?? const [];
    return [
      for (final item in models)
        if (item is Map && (item['name']?.toString().trim().isNotEmpty ?? false))
          item['name'].toString().trim(),
    ];
  }

  /// Sends a tiny ping to verify endpoint URL, model name, and credentials.
  Future<String> testConnection({
    required AiProvider provider,
    required String model,
    required String baseUrl,
    required String apiKey,
  }) async {
    final res = await sendMessage(
      provider: provider,
      model: model,
      baseUrl: baseUrl,
      apiKey: apiKey,
      history: const [],
      userMessage: 'Reply with the single word: OK',
      groundWithCalculators: false,
      maxTokens: 16,
    );
    return res.reply.trim();
  }

  /// Sends [userMessage] (plus optional conversation [history]) to the active
  /// provider, optionally grounding with `#230` + [grounder] first.
  Future<AiChatResult> sendMessage({
    required AiProvider provider,
    required String model,
    required String baseUrl,
    required String apiKey,
    required List<AiChatMessage> history,
    required String userMessage,
    bool groundWithCalculators = true,
    AiScenarioGrounder? grounder,
    int maxTokens = 900,
  }) async {
    final cleanKey = apiKey.trim();
    if (provider.requiresApiKey && cleanKey.isEmpty) {
      throw StateError(
        'No API key stored for ${provider.label}. Open AI Settings to save one in OS Keychain.',
      );
    }

    CompiledScenario? compiled;
    GroundedToolRun? toolRun;
    String systemPrompt = _baseSystemPrompt;

    if (groundWithCalculators && userMessage.trim().isNotEmpty) {
      final candidate = compileNaturalLanguageScenario(userMessage);
      if (candidate.matched) {
        compiled = candidate;
        if (grounder != null) {
          toolRun = await grounder(candidate);
        }
        if (toolRun != null) {
          final buf = StringBuffer()
            ..writeln(_baseSystemPrompt)
            ..writeln()
            ..writeln('VERIFIED LOCAL ENGINE OUTPUT (cite these numbers verbatim):')
            ..writeln('- Tool: ${toolRun.toolId} (${toolRun.label})')
            ..writeln('- Run ID: ${toolRun.runId ?? 'n/a'}')
            ..writeln(
              '- AssumptionAuditor: ${toolRun.safeForAutomation ? 'PASS' : 'BLOCKED (critical flags)'}',
            );
          if (toolRun.inferredAssumptions.isNotEmpty) {
            buf.writeln(
              '- Inferred defaults: ${toolRun.inferredAssumptions.join('; ')}',
            );
          }
          buf
            ..writeln('JSON output:')
            ..writeln(toolRun.outputJson);
          systemPrompt = buf.toString();
        }
      }
    }

    final cleanBase = baseUrl.trim().endsWith('/')
        ? baseUrl.trim().substring(0, baseUrl.trim().length - 1)
        : baseUrl.trim();
    final cleanModel = model.trim().isEmpty ? provider.defaultModel : model.trim();

    try {
      final reply = switch (provider) {
        AiProvider.gemini => await _callGemini(
            baseUrl: cleanBase,
            model: cleanModel,
            apiKey: cleanKey,
            systemPrompt: systemPrompt,
            history: history,
            userMessage: userMessage,
            maxTokens: maxTokens,
          ),
        AiProvider.openAi || AiProvider.openAiCompatible => await _callOpenAi(
            provider: provider,
            baseUrl: cleanBase,
            model: cleanModel,
            apiKey: cleanKey,
            systemPrompt: systemPrompt,
            history: history,
            userMessage: userMessage,
            maxTokens: maxTokens,
          ),
        AiProvider.anthropic => await _callAnthropic(
            baseUrl: cleanBase,
            model: cleanModel,
            apiKey: cleanKey,
            systemPrompt: systemPrompt,
            history: history,
            userMessage: userMessage,
            maxTokens: maxTokens,
          ),
        AiProvider.ollama => await _callOllama(
            baseUrl: cleanBase,
            model: cleanModel,
            systemPrompt: systemPrompt,
            history: history,
            userMessage: userMessage,
          ),
      };

      return AiChatResult(
        reply: sanitizeSecret(reply, cleanKey),
        provider: provider,
        model: cleanModel,
        compiledScenario: compiled,
        toolRun: toolRun,
      );
    } on TimeoutException {
      throw StateError(
        '${provider.label} request timed out after ${_defaultTimeout.inSeconds}s.',
      );
    } catch (e) {
      if (e is StateError) rethrow;
      final hint = provider.isLocal
          ? ' Is Ollama running at $cleanBase?'
          : '';
      throw StateError(
        sanitizeSecret('${provider.label} request failed: $e.$hint', cleanKey),
      );
    }
  }

  Future<String> _callGemini({
    required String baseUrl,
    required String model,
    required String apiKey,
    required String systemPrompt,
    required List<AiChatMessage> history,
    required String userMessage,
    required int maxTokens,
  }) async {
    final uri = Uri.parse(
      '$baseUrl/v1beta/models/${Uri.encodeComponent(model)}:generateContent',
    );
    final contents = <Map<String, dynamic>>[
      for (final m in history)
        if (!m.isError)
          {
            'role': m.role == 'assistant' ? 'model' : 'user',
            'parts': [
              {'text': m.content},
            ],
          },
      {
        'role': 'user',
        'parts': [
          {'text': userMessage},
        ],
      },
    ];
    final resp = await _client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': apiKey,
          },
          body: jsonEncode({
            'systemInstruction': {
              'parts': [
                {'text': systemPrompt},
              ],
            },
            'contents': contents,
            'generationConfig': {'maxOutputTokens': maxTokens},
          }),
        )
        .timeout(_defaultTimeout);
    _checkHttp(AiProvider.gemini, resp, apiKey);
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final candidates = decoded['candidates'] as List?;
    final first = candidates != null && candidates.isNotEmpty
        ? candidates.first as Map<String, dynamic>
        : null;
    final parts = (first?['content'] as Map?)?['parts'] as List?;
    final text = parts
        ?.map((p) => (p as Map)['text']?.toString() ?? '')
        .join('')
        .trim();
    if (text == null || text.isEmpty) {
      throw StateError('Gemini returned an empty response.');
    }
    return text;
  }

  Future<String> _callOpenAi({
    required AiProvider provider,
    required String baseUrl,
    required String model,
    required String apiKey,
    required String systemPrompt,
    required List<AiChatMessage> history,
    required String userMessage,
    required int maxTokens,
  }) async {
    final uri = Uri.parse('$baseUrl/v1/chat/completions');
    final messages = <Map<String, dynamic>>[
      {'role': 'system', 'content': systemPrompt},
      for (final m in history)
        if (!m.isError) {'role': m.role, 'content': m.content},
      {'role': 'user', 'content': userMessage},
    ];
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (apiKey.isNotEmpty) 'Authorization': 'Bearer $apiKey',
    };
    final resp = await _client
        .post(
          uri,
          headers: headers,
          body: jsonEncode({
            'model': model,
            'messages': messages,
            'max_tokens': maxTokens,
          }),
        )
        .timeout(_defaultTimeout);
    _checkHttp(provider, resp, apiKey);
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final choices = decoded['choices'] as List?;
    final msg = choices != null && choices.isNotEmpty
        ? ((choices.first as Map)['message'] as Map?)
        : null;
    final text = msg?['content']?.toString().trim();
    if (text == null || text.isEmpty) {
      throw StateError('${provider.label} returned an empty response.');
    }
    return text;
  }

  Future<String> _callAnthropic({
    required String baseUrl,
    required String model,
    required String apiKey,
    required String systemPrompt,
    required List<AiChatMessage> history,
    required String userMessage,
    required int maxTokens,
  }) async {
    final uri = Uri.parse('$baseUrl/v1/messages');
    final messages = <Map<String, dynamic>>[
      for (final m in history)
        if (!m.isError) {'role': m.role, 'content': m.content},
      {'role': 'user', 'content': userMessage},
    ];
    final resp = await _client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': apiKey,
            'anthropic-version': '2023-06-01',
          },
          body: jsonEncode({
            'model': model,
            'max_tokens': maxTokens,
            'system': systemPrompt,
            'messages': messages,
          }),
        )
        .timeout(_defaultTimeout);
    _checkHttp(AiProvider.anthropic, resp, apiKey);
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final content = decoded['content'] as List?;
    final text = content
        ?.whereType<Map>()
        .where((b) => b['type'] == 'text')
        .map((b) => b['text']?.toString() ?? '')
        .join('')
        .trim();
    if (text == null || text.isEmpty) {
      throw StateError('Anthropic returned an empty response.');
    }
    return text;
  }

  Future<String> _callOllama({
    required String baseUrl,
    required String model,
    required String systemPrompt,
    required List<AiChatMessage> history,
    required String userMessage,
  }) async {
    final uri = Uri.parse('$baseUrl/api/chat');
    final messages = <Map<String, dynamic>>[
      {'role': 'system', 'content': systemPrompt},
      for (final m in history)
        if (!m.isError) {'role': m.role, 'content': m.content},
      {'role': 'user', 'content': userMessage},
    ];
    final resp = await _client
        .post(
          uri,
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'model': model,
            'stream': false,
            'messages': messages,
          }),
        )
        .timeout(_defaultTimeout);
    _checkHttp(AiProvider.ollama, resp, null);
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final text = (decoded['message'] as Map?)?['content']?.toString().trim();
    if (text == null || text.isEmpty) {
      throw StateError('Ollama returned an empty response.');
    }
    return text;
  }

  void _checkHttp(AiProvider provider, http.Response resp, String? apiKey) {
    if (resp.statusCode >= 200 && resp.statusCode < 300) return;
    final cleanSnippet = sanitizeSecret(
      resp.body.length > 240 ? resp.body.substring(0, 240) : resp.body,
      apiKey,
    ).replaceAll('\n', ' ').trim();
    final reason = switch (resp.statusCode) {
      401 || 403 => 'Unauthorized — check your API key.',
      404 => 'Model or endpoint not found — check model name and base URL.',
      429 => 'Rate limited — retry shortly.',
      _ => cleanSnippet.isNotEmpty ? cleanSnippet : 'HTTP error',
    };
    throw StateError('${provider.label} HTTP ${resp.statusCode}: $reason');
  }
}

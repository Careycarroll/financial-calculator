import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../cli/scenario_compiler.dart';
import '../models/ai_tool_models.dart';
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

typedef AiToolExecutor = Future<AiToolResult> Function(
  AiToolCall call, {
  int maxResultChars,
});

/// Single chat turn stored only in memory for the active session (#319).
class AiChatMessage {
  final String role; // 'user' | 'assistant'
  final String content;
  final String? toolBadge;
  final String? studioToolId;
  final List<AiToolCallTrace> toolCalls;
  final bool isError;

  const AiChatMessage({
    required this.role,
    required this.content,
    this.toolBadge,
    this.studioToolId,
    this.toolCalls = const [],
    this.isError = false,
  });
}

/// Token usage metadata returned by an AI provider response.
class AiTokenUsage {
  final int? inputTokens;
  final int? outputTokens;
  final int? totalTokens;

  const AiTokenUsage({
    this.inputTokens,
    this.outputTokens,
    this.totalTokens,
  });

  bool get hasData =>
      inputTokens != null || outputTokens != null || totalTokens != null;

  int get effectiveTotal =>
      totalTokens ?? ((inputTokens ?? 0) + (outputTokens ?? 0));
}

/// Optional rate-limit hints extracted from provider HTTP headers.
class AiRateLimitSnapshot {
  final int? remainingRequests;
  final int? remainingTokens;
  final DateTime? resetAt;

  const AiRateLimitSnapshot({
    this.remainingRequests,
    this.remainingTokens,
    this.resetAt,
  });

  bool get hasData =>
      remainingRequests != null || remainingTokens != null || resetAt != null;
}

/// Classification of HTTP 429 / quota errors across BYOK providers.
enum AiLimitKind {
  perMinuteRateLimit,
  dailyQuotaExhausted,
  billingOrCredits,
  unknownRateLimit,
}

/// Typed exception raised on HTTP 429 responses so the UI can distinguish
/// temporary cooldowns from daily/free-tier quota exhaustion.
class AiRateLimitException implements Exception {
  final AiProvider provider;
  final String model;
  final AiLimitKind kind;
  final Duration? retryAfter;
  final String? quotaMetric;
  final String? quotaId;
  final String message;
  final AiRateLimitSnapshot? rateLimit;

  const AiRateLimitException({
    required this.provider,
    required this.model,
    required this.kind,
    this.retryAfter,
    this.quotaMetric,
    this.quotaId,
    required this.message,
    this.rateLimit,
  });

  bool get isQuotaOrBillingExhausted =>
      kind == AiLimitKind.dailyQuotaExhausted ||
      kind == AiLimitKind.billingOrCredits;

  @override
  String toString() => message;
}

typedef _ProviderTurnResult = ({
  String text,
  List<AiToolCall> toolCalls,
  Map<String, dynamic> rawAssistantMessage,
  AiTokenUsage? usage,
  AiRateLimitSnapshot? rateLimit,
});

/// Result returned from [AiChatService.sendMessage].
class AiChatResult {
  final String reply;
  final AiProvider provider;
  final String model;
  final CompiledScenario? compiledScenario;
  final GroundedToolRun? toolRun;
  final AiTokenUsage? usage;
  final AiRateLimitSnapshot? rateLimit;
  final int historyTrimmedCount;
  final bool groundingTruncated;
  final int estimatedPromptTokens;
  final List<AiToolCallTrace> toolCalls;
  final int roundsUsed;
  final String? note;

  const AiChatResult({
    required this.reply,
    required this.provider,
    required this.model,
    this.compiledScenario,
    this.toolRun,
    this.usage,
    this.rateLimit,
    this.historyTrimmedCount = 0,
    this.groundingTruncated = false,
    this.estimatedPromptTokens = 0,
    this.toolCalls = const [],
    this.roundsUsed = 1,
    this.note,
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
  static const Duration _defaultTimeout = Duration(seconds: 90);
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

  /// Strips `Bad state: ` prefixes from [StateError] and scrubs [secret].
  static String formatError(Object error, String? secret) {
    final raw = error is StateError ? error.message : '$error';
    return sanitizeSecret(raw, secret);
  }

  /// Rough pure-Dart token estimate (~4 characters per token).
  static int estimateTokens(String text) {
    final len = text.length;
    if (len == 0) return 0;
    return (len / 4).ceil();
  }

  /// Formats token counts compactly (e.g. `850`, `2.2k`, `14.5k`).
  static String formatTokenCount(int tokens) {
    if (tokens >= 1000) {
      return '${(tokens / 1000).toStringAsFixed(tokens >= 10000 ? 0 : 1)}k';
    }
    return '$tokens';
  }

  static const Duration _maxUiCooldown = Duration(minutes: 5);
  static const Map<String, int> _httpMonths = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };

  /// Parses retry delays from `Retry-After` headers (seconds or HTTP-date),
  /// Gemini protobuf durations (`"38.5s"`), or ISO-8601 reset timestamps.
  /// Clamped to 5 minutes so malformed headers cannot permanently lock UI.
  static Duration? parseAiRetryDelay(String? raw, {DateTime? nowUtc}) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    Duration clamp(Duration d) {
      if (d <= Duration.zero) return Duration.zero;
      return d > _maxUiCooldown ? _maxUiCooldown : d;
    }

    // Integer seconds (standard Retry-After).
    final intSec = int.tryParse(trimmed);
    if (intSec != null) {
      return clamp(Duration(seconds: intSec));
    }

    // Protobuf duration such as "38.5s" from Gemini google.rpc.RetryInfo.
    final secMatch = RegExp(r'^(\d+(?:\.\d+)?)s$').firstMatch(trimmed);
    if (secMatch != null) {
      final secs = double.tryParse(secMatch.group(1)!);
      if (secs != null && secs.isFinite) {
        return clamp(Duration(milliseconds: (secs * 1000).round()));
      }
    }

    final refNow = nowUtc ?? DateTime.now().toUtc();

    // ISO-8601 timestamp (e.g. Anthropic reset header).
    final iso = DateTime.tryParse(trimmed);
    if (iso != null) {
      return clamp(iso.toUtc().difference(refNow));
    }

    // IMF-fixdate HTTP date (e.g. "Wed, 27 Dec 2026 21:42:38 GMT").
    final httpDate = RegExp(
      r'^[A-Za-z]{3},\s+(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})\s+GMT$',
    ).firstMatch(trimmed);
    if (httpDate != null) {
      final day = int.tryParse(httpDate.group(1)!);
      final month = _httpMonths[httpDate.group(2)!.toLowerCase()];
      final year = int.tryParse(httpDate.group(3)!);
      final hour = int.tryParse(httpDate.group(4)!);
      final min = int.tryParse(httpDate.group(5)!);
      final sec = int.tryParse(httpDate.group(6)!);
      if (day != null &&
          month != null &&
          year != null &&
          hour != null &&
          min != null &&
          sec != null) {
        final target = DateTime.utc(year, month, day, hour, min, sec);
        return clamp(target.difference(refNow));
      }
    }

    return null;
  }

  static String? _headerCI(Map<String, String> headers, String name) {
    final lower = name.toLowerCase();
    for (final e in headers.entries) {
      if (e.key.toLowerCase() == lower) return e.value;
    }
    return null;
  }

  static int? _asInt(Object? raw) => switch (raw) {
        int v => v,
        num v => v.round(),
        String v => int.tryParse(v.trim()),
        _ => null,
      };

  static AiRateLimitSnapshot? _parseRateLimitHeaders(
    Map<String, String> headers, {
    DateTime? nowUtc,
  }) {
    final remReq = _asInt(
      _headerCI(headers, 'x-ratelimit-remaining-requests') ??
          _headerCI(headers, 'anthropic-ratelimit-requests-remaining'),
    );
    final remTok = _asInt(
      _headerCI(headers, 'x-ratelimit-remaining-tokens') ??
          _headerCI(headers, 'anthropic-ratelimit-tokens-remaining'),
    );
    DateTime? resetAt;
    final rawReset = _headerCI(headers, 'anthropic-ratelimit-requests-reset') ??
        _headerCI(headers, 'x-ratelimit-reset-requests');
    if (rawReset != null && rawReset.trim().isNotEmpty) {
      final parsedIso = DateTime.tryParse(rawReset.trim());
      if (parsedIso != null) {
        resetAt = parsedIso.toUtc();
      } else {
        final delay = parseAiRetryDelay(rawReset, nowUtc: nowUtc);
        if (delay != null && delay > Duration.zero) {
          resetAt = (nowUtc ?? DateTime.now().toUtc()).add(delay);
        }
      }
    }
    final snap = AiRateLimitSnapshot(
      remainingRequests: remReq,
      remainingTokens: remTok,
      resetAt: resetAt,
    );
    return snap.hasData ? snap : null;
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
      if (e is StateError || e is AiRateLimitException) rethrow;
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
    _checkHttp(AiProvider.gemini, resp, apiKey, model: '');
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
    _checkHttp(provider, resp, apiKey, model: '');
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
    _checkHttp(AiProvider.anthropic, resp, apiKey, model: '');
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
    _checkHttp(AiProvider.ollama, resp, null, model: '');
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

  Map<String, dynamic> _decodeOrWrapJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      return {'result': decoded};
    } catch (_) {
      return {'text': raw};
    }
  }

  /// Sends [userMessage] (plus optional conversation [history]) to the active
  /// provider, supporting single-shot `#230` grounding or bounded multi-round
  /// native tool/function calling when [tools] and [toolExecutor] are supplied.
  ///
  /// When [onRoundComplete] is provided, callers should record usage inside
  /// that callback instead of double-counting [AiChatResult.usage].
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
    int maxHistoryMessages = 12,
    int maxGroundingChars = 8000,
    List<AiToolDeclaration>? tools,
    AiToolExecutor? toolExecutor,
    int maxToolRounds = 4,
    bool Function()? isCancelled,
    void Function(String status)? onProgress,
    void Function(AiToolCallTrace trace)? onToolTrace,
    void Function({
      AiTokenUsage? usage,
      AiRateLimitSnapshot? rateLimit,
      int estimatedTokens,
    })? onRoundComplete,
  }) async {
    final cleanKey = apiKey.trim();
    if (provider.requiresApiKey && cleanKey.isEmpty) {
      throw StateError(
        'No API key stored for ${provider.label}. Open AI Settings to save one in OS Keychain.',
      );
    }

    final nonErrorHistory = [
      for (final m in history)
        if (!m.isError) m,
    ];
    final histCap = maxHistoryMessages < 2 ? 2 : maxHistoryMessages;
    final trimmedHistory = nonErrorHistory.length > histCap
        ? nonErrorHistory.sublist(nonErrorHistory.length - histCap)
        : nonErrorHistory;
    final historyTrimmedCount = nonErrorHistory.length - trimmedHistory.length;

    var activeTools =
        (tools != null && tools.isNotEmpty && toolExecutor != null)
            ? tools
            : const <AiToolDeclaration>[];
    var useTools = activeTools.isNotEmpty;

    CompiledScenario? compiled;
    GroundedToolRun? toolRun;
    bool groundingTruncated = false;
    String systemPrompt = _baseSystemPrompt;
    String? note;

    Future<void> applyFastGrounding() async {
      if (!groundWithCalculators || userMessage.trim().isEmpty) return;
      final candidate = compileNaturalLanguageScenario(userMessage);
      if (!candidate.matched) return;
      compiled = candidate;
      if (grounder != null) {
        toolRun = await grounder(candidate);
      }
      if (toolRun != null) {
        var jsonPayload = toolRun!.outputJson;
        final groundCap = maxGroundingChars < 500 ? 500 : maxGroundingChars;
        if (jsonPayload.length > groundCap) {
          final omitted = jsonPayload.length - groundCap;
          jsonPayload =
              '${jsonPayload.substring(0, groundCap)}\n... [truncated $omitted chars to stay within token budget]';
          groundingTruncated = true;
        }
        final buf = StringBuffer()
          ..writeln(_baseSystemPrompt)
          ..writeln()
          ..writeln('VERIFIED LOCAL ENGINE OUTPUT (cite these numbers verbatim):')
          ..writeln('- Tool: ${toolRun!.toolId} (${toolRun!.label})')
          ..writeln('- Run ID: ${toolRun!.runId ?? 'n/a'}')
          ..writeln(
            '- AssumptionAuditor: ${toolRun!.safeForAutomation ? 'PASS' : 'BLOCKED (critical flags)'}',
          );
        if (toolRun!.inferredAssumptions.isNotEmpty) {
          buf.writeln(
            '- Inferred defaults: ${toolRun!.inferredAssumptions.join('; ')}',
          );
        }
        buf
          ..writeln('JSON output:')
          ..writeln(jsonPayload);
        systemPrompt = buf.toString();
      }
    }

    if (useTools) {
      systemPrompt = '$_baseSystemPrompt\n\n'
          'You have live read-only tools for all 29 pure-Dart financial engines, '
          'multi-step DAG pipelines (`run_pipeline`), Market DB, and saved workspace stores. '
          'Call tools whenever a prompt asks to compute, run a pipeline, inspect portfolios, '
          'tickers, FRED series, or journal runs—never invent numbers. '
          'Engine toolIds: ${compactEngineCatalogLine()}.';
    } else {
      await applyFastGrounding();
    }

    final estPromptChars = systemPrompt.length +
        userMessage.length +
        trimmedHistory.fold<int>(0, (sum, m) => sum + m.content.length);
    final initialEstimatedTokens = (estPromptChars / 4).ceil();

    final cleanBase = baseUrl.trim().endsWith('/')
        ? baseUrl.trim().substring(0, baseUrl.trim().length - 1)
        : baseUrl.trim();
    final cleanModel = model.trim().isEmpty ? provider.defaultModel : model.trim();
    final roundCap = useTools ? maxToolRounds.clamp(1, 6) : 1;

    List<Map<String, dynamic>> buildTurnMessages() => switch (provider) {
          AiProvider.gemini => [
              for (final m in trimmedHistory)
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
            ],
          AiProvider.anthropic => [
              for (final m in trimmedHistory)
                {'role': m.role, 'content': m.content},
              {'role': 'user', 'content': userMessage},
            ],
          AiProvider.openAi ||
          AiProvider.openAiCompatible ||
          AiProvider.ollama =>
            [
              {'role': 'system', 'content': systemPrompt},
              for (final m in trimmedHistory)
                {'role': m.role, 'content': m.content},
              {'role': 'user', 'content': userMessage},
            ],
        };

    var turnMessages = buildTurnMessages();
    final allTraces = <AiToolCallTrace>[];
    int totalIn = 0;
    int totalOut = 0;
    int totalTok = 0;
    bool sawAnyRealUsage = false;
    AiRateLimitSnapshot? lastRateLimit;
    int roundsUsed = 0;
    bool retriedOllamaNoTools = false;

    try {
      for (int round = 0; round < roundCap; round++) {
        if (isCancelled?.call() == true) {
          throw StateError('Cancelled.');
        }
        roundsUsed = round + 1;
        if (useTools) {
          onProgress?.call(
            round == 0
                ? 'Thinking (round 1/$roundCap)…'
                : 'Synthesizing (round ${round + 1}/$roundCap)…',
          );
        }

        _ProviderTurnResult turn;
        try {
          turn = switch (provider) {
            AiProvider.gemini => await _callGemini(
                baseUrl: cleanBase,
                model: cleanModel,
                apiKey: cleanKey,
                systemPrompt: systemPrompt,
                contents: turnMessages,
                maxTokens: maxTokens,
                tools: useTools ? activeTools : const [],
              ),
            AiProvider.openAi || AiProvider.openAiCompatible => await _callOpenAi(
                provider: provider,
                baseUrl: cleanBase,
                model: cleanModel,
                apiKey: cleanKey,
                messages: turnMessages,
                maxTokens: maxTokens,
                tools: useTools ? activeTools : const [],
              ),
            AiProvider.anthropic => await _callAnthropic(
                baseUrl: cleanBase,
                model: cleanModel,
                apiKey: cleanKey,
                systemPrompt: systemPrompt,
                messages: turnMessages,
                maxTokens: maxTokens,
                tools: useTools ? activeTools : const [],
              ),
            AiProvider.ollama => await _callOllama(
                baseUrl: cleanBase,
                model: cleanModel,
                messages: turnMessages,
                tools: useTools ? activeTools : const [],
              ),
          };
        } on StateError catch (e) {
          // Some local Ollama models do not support native tool calling (HTTP 400).
          final lower = e.message.toLowerCase();
          if (provider == AiProvider.ollama &&
              useTools &&
              !retriedOllamaNoTools &&
              lower.contains('http 400') &&
              (lower.contains('tool') || lower.contains('not support'))) {
            retriedOllamaNoTools = true;
            useTools = false;
            activeTools = const [];
            note = 'Local model does not support native tools — fell back to single-shot mode.';
            systemPrompt = _baseSystemPrompt;
            await applyFastGrounding();
            turnMessages = buildTurnMessages();
            round--;
            continue;
          }
          rethrow;
        }

        if (turn.rateLimit != null) lastRateLimit = turn.rateLimit;
        if (turn.usage != null && turn.usage!.hasData) {
          sawAnyRealUsage = true;
          totalIn += turn.usage!.inputTokens ?? 0;
          totalOut += turn.usage!.outputTokens ?? 0;
          totalTok += turn.usage!.effectiveTotal;
        }
        onRoundComplete?.call(
          usage: turn.usage,
          rateLimit: turn.rateLimit,
          estimatedTokens: round == 0 ? initialEstimatedTokens : 0,
        );

        final wantsTools =
            useTools && turn.toolCalls.isNotEmpty && toolExecutor != null;
        if (!wantsTools) {
          final finalText = turn.text.trim();
          if (finalText.isEmpty) {
            throw StateError('${provider.label} returned an empty response.');
          }
          return AiChatResult(
            reply: sanitizeSecret(finalText, cleanKey),
            provider: provider,
            model: cleanModel,
            compiledScenario: compiled,
            toolRun: toolRun,
            usage: sawAnyRealUsage
                ? AiTokenUsage(
                    inputTokens: totalIn > 0 ? totalIn : null,
                    outputTokens: totalOut > 0 ? totalOut : null,
                    totalTokens: totalTok > 0 ? totalTok : null,
                  )
                : null,
            rateLimit: lastRateLimit,
            historyTrimmedCount: historyTrimmedCount,
            groundingTruncated: groundingTruncated,
            estimatedPromptTokens: initialEstimatedTokens,
            toolCalls: allTraces,
            roundsUsed: roundsUsed,
            note: note,
          );
        }

        if (round == roundCap - 1) {
          final fallbackText = turn.text.trim().isNotEmpty
              ? turn.text.trim()
              : 'Stopped after reaching max tool rounds ($roundCap). Try increasing Max Tool Rounds in AI Settings or switching to a more specific prompt.';
          return AiChatResult(
            reply: sanitizeSecret(fallbackText, cleanKey),
            provider: provider,
            model: cleanModel,
            compiledScenario: compiled,
            toolRun: toolRun,
            usage: sawAnyRealUsage
                ? AiTokenUsage(
                    inputTokens: totalIn > 0 ? totalIn : null,
                    outputTokens: totalOut > 0 ? totalOut : null,
                    totalTokens: totalTok > 0 ? totalTok : null,
                  )
                : null,
            rateLimit: lastRateLimit,
            historyTrimmedCount: historyTrimmedCount,
            groundingTruncated: groundingTruncated,
            estimatedPromptTokens: initialEstimatedTokens,
            toolCalls: allTraces,
            roundsUsed: roundsUsed,
            note: note ?? 'Reached max tool rounds ($roundCap).',
          );
        }

        final callsThisRound = turn.toolCalls.take(4).toList();
        final perResultCap =
            (maxGroundingChars / callsThisRound.length).floor().clamp(400, 8000);
        final results = <AiToolResult>[];
        for (final call in callsThisRound) {
          if (isCancelled?.call() == true) {
            throw StateError('Cancelled.');
          }
          onProgress?.call(
            'Running ${call.name} (round ${round + 1}/$roundCap)…',
          );
          final r = await toolExecutor(call, maxResultChars: perResultCap);
          results.add(r);
          allTraces.add(r.trace);
          onToolTrace?.call(r.trace);
        }

        // Append assistant tool-call turn + tool results in each provider's wire format.
        switch (provider) {
          case AiProvider.gemini:
            turnMessages.add(turn.rawAssistantMessage);
            turnMessages.add({
              'role': 'user',
              'parts': [
                for (final r in results)
                  {
                    'functionResponse': {
                      'name': r.name,
                      'response': _decodeOrWrapJson(r.contentJson),
                    },
                  },
              ],
            });
          case AiProvider.openAi:
          case AiProvider.openAiCompatible:
            turnMessages.add(turn.rawAssistantMessage);
            for (final r in results) {
              turnMessages.add({
                'role': 'tool',
                'tool_call_id': r.callId,
                'content': r.contentJson,
              });
            }
          case AiProvider.anthropic:
            turnMessages.add(turn.rawAssistantMessage);
            turnMessages.add({
              'role': 'user',
              'content': [
                for (final r in results)
                  {
                    'type': 'tool_result',
                    'tool_use_id': r.callId,
                    'content': r.contentJson,
                    if (r.isError) 'is_error': true,
                  },
              ],
            });
          case AiProvider.ollama:
            turnMessages.add(turn.rawAssistantMessage);
            for (final r in results) {
              turnMessages.add({
                'role': 'tool',
                'content': r.contentJson,
              });
            }
        }
      }

      throw StateError('Stopped after reaching max tool rounds ($roundCap).');
    } on TimeoutException {
      throw StateError(
        '${provider.label} ($cleanModel) timed out after ${_defaultTimeout.inSeconds}s. '
        'Thinking models or free-tier queues can be slow — try again or pick a lighter model.',
      );
    } catch (e) {
      if (e is StateError || e is AiRateLimitException) rethrow;
      final hint = provider.isLocal
          ? ' Is Ollama running at $cleanBase?'
          : '';
      throw StateError(
        sanitizeSecret('${provider.label} request failed: $e.$hint', cleanKey),
      );
    }
  }

  Future<_ProviderTurnResult> _callGemini({
    required String baseUrl,
    required String model,
    required String apiKey,
    required String systemPrompt,
    required List<Map<String, dynamic>> contents,
    required int maxTokens,
    required List<AiToolDeclaration> tools,
  }) async {
    final uri = Uri.parse(
      '$baseUrl/v1beta/models/${Uri.encodeComponent(model)}:generateContent',
    );
    final body = <String, dynamic>{
      'systemInstruction': {
        'parts': [
          {'text': systemPrompt},
        ],
      },
      'contents': contents,
      'generationConfig': {'maxOutputTokens': maxTokens},
      if (tools.isNotEmpty)
        'tools': [
          {
            'functionDeclarations': [
              for (final t in tools)
                {
                  'name': t.name,
                  'description': t.description,
                  'parameters': sanitizeSchemaForGemini(t.parameters),
                },
            ],
          },
        ],
    };
    final resp = await _client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': apiKey,
          },
          body: jsonEncode(body),
        )
        .timeout(_defaultTimeout);
    _checkHttp(AiProvider.gemini, resp, apiKey, model: model);
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final candidates = decoded['candidates'] as List?;
    final first = candidates != null && candidates.isNotEmpty
        ? candidates.first as Map<String, dynamic>
        : null;
    final rawContent = first?['content'];
    final rawParts = (rawContent is Map && rawContent['parts'] is List)
        ? [
            for (final p in rawContent['parts'] as List)
              if (p is Map) Map<String, dynamic>.from(p),
          ]
        : const <Map<String, dynamic>>[];

    final textParts = <String>[];
    final toolCalls = <AiToolCall>[];
    for (int i = 0; i < rawParts.length; i++) {
      final p = rawParts[i];
      if (p['text'] is String) {
        textParts.add(p['text'] as String);
      }
      final fc = p['functionCall'];
      if (fc is Map) {
        final name = fc['name']?.toString() ?? '';
        final args = fc['args'] is Map
            ? Map<String, dynamic>.from(fc['args'] as Map)
            : <String, dynamic>{};
        if (name.isNotEmpty) {
          toolCalls.add(
            AiToolCall(
              id: fc['id']?.toString() ?? 'gemini_call_$i',
              name: name,
              arguments: args,
            ),
          );
        }
      }
    }

    final meta = decoded['usageMetadata'];
    final usage = meta is Map
        ? AiTokenUsage(
            inputTokens: _asInt(meta['promptTokenCount']),
            outputTokens: _asInt(meta['candidatesTokenCount']),
            totalTokens: _asInt(meta['totalTokenCount']),
          )
        : null;
    return (
      text: textParts.join('').trim(),
      toolCalls: toolCalls,
      rawAssistantMessage: {
        'role': 'model',
        'parts': rawParts,
      },
      usage: (usage != null && usage.hasData) ? usage : null,
      rateLimit: _parseRateLimitHeaders(resp.headers),
    );
  }

  Future<_ProviderTurnResult> _callOpenAi({
    required AiProvider provider,
    required String baseUrl,
    required String model,
    required String apiKey,
    required List<Map<String, dynamic>> messages,
    required int maxTokens,
    required List<AiToolDeclaration> tools,
  }) async {
    final uri = Uri.parse('$baseUrl/v1/chat/completions');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (apiKey.isNotEmpty) 'Authorization': 'Bearer $apiKey',
    };
    final body = <String, dynamic>{
      'model': model,
      'messages': messages,
      'max_tokens': maxTokens,
      if (tools.isNotEmpty)
        'tools': [
          for (final t in tools)
            {
              'type': 'function',
              'function': {
                'name': t.name,
                'description': t.description,
                'parameters': t.parameters,
              },
            },
        ],
    };
    final resp = await _client
        .post(
          uri,
          headers: headers,
          body: jsonEncode(body),
        )
        .timeout(_defaultTimeout);
    _checkHttp(provider, resp, apiKey, model: model);
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final choices = decoded['choices'] as List?;
    final rawMsg = (choices != null &&
            choices.isNotEmpty &&
            (choices.first as Map)['message'] is Map)
        ? Map<String, dynamic>.from((choices.first as Map)['message'] as Map)
        : <String, dynamic>{};

    final toolCalls = <AiToolCall>[];
    final rawCalls = rawMsg['tool_calls'];
    if (rawCalls is List) {
      for (int i = 0; i < rawCalls.length; i++) {
        final item = rawCalls[i];
        if (item is! Map) continue;
        final fn = item['function'];
        if (fn is! Map) continue;
        final name = fn['name']?.toString() ?? '';
        final id = item['id']?.toString() ?? 'call_$i';
        final rawArgs = fn['arguments'];
        Map<String, dynamic> parsedArgs = const {};
        String? parseErr;
        if (rawArgs is Map) {
          parsedArgs = Map<String, dynamic>.from(rawArgs);
        } else if (rawArgs is String && rawArgs.trim().isNotEmpty) {
          try {
            final d = jsonDecode(rawArgs);
            if (d is Map) {
              parsedArgs = Map<String, dynamic>.from(d);
            } else {
              parseErr = 'Expected JSON object arguments.';
            }
          } catch (e) {
            parseErr = '$e';
          }
        }
        if (name.isNotEmpty) {
          toolCalls.add(
            AiToolCall(
              id: id,
              name: name,
              arguments: parsedArgs,
              rawArgumentsError: parseErr,
            ),
          );
        }
      }
    }

    final text = rawMsg['content']?.toString().trim() ?? '';
    final rawUsage = decoded['usage'];
    final usage = rawUsage is Map
        ? AiTokenUsage(
            inputTokens: _asInt(rawUsage['prompt_tokens']),
            outputTokens: _asInt(rawUsage['completion_tokens']),
            totalTokens: _asInt(rawUsage['total_tokens']),
          )
        : null;
    return (
      text: text,
      toolCalls: toolCalls,
      rawAssistantMessage: rawMsg,
      usage: (usage != null && usage.hasData) ? usage : null,
      rateLimit: _parseRateLimitHeaders(resp.headers),
    );
  }

  Future<_ProviderTurnResult> _callAnthropic({
    required String baseUrl,
    required String model,
    required String apiKey,
    required String systemPrompt,
    required List<Map<String, dynamic>> messages,
    required int maxTokens,
    required List<AiToolDeclaration> tools,
  }) async {
    final uri = Uri.parse('$baseUrl/v1/messages');
    final body = <String, dynamic>{
      'model': model,
      'max_tokens': maxTokens,
      'system': systemPrompt,
      'messages': messages,
      if (tools.isNotEmpty)
        'tools': [
          for (final t in tools)
            {
              'name': t.name,
              'description': t.description,
              'input_schema': t.parameters,
            },
        ],
    };
    final resp = await _client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': apiKey,
            'anthropic-version': '2023-06-01',
          },
          body: jsonEncode(body),
        )
        .timeout(_defaultTimeout);
    _checkHttp(AiProvider.anthropic, resp, apiKey, model: model);
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final rawBlocks = decoded['content'] is List
        ? [
            for (final b in decoded['content'] as List)
              if (b is Map) Map<String, dynamic>.from(b),
          ]
        : const <Map<String, dynamic>>[];

    final textParts = <String>[];
    final toolCalls = <AiToolCall>[];
    for (int i = 0; i < rawBlocks.length; i++) {
      final b = rawBlocks[i];
      if (b['type'] == 'text' && b['text'] != null) {
        textParts.add(b['text'].toString());
      } else if (b['type'] == 'tool_use') {
        final name = b['name']?.toString() ?? '';
        final id = b['id']?.toString() ?? 'toolu_$i';
        final input = b['input'] is Map
            ? Map<String, dynamic>.from(b['input'] as Map)
            : <String, dynamic>{};
        if (name.isNotEmpty) {
          toolCalls.add(AiToolCall(id: id, name: name, arguments: input));
        }
      }
    }

    final rawUsage = decoded['usage'];
    final inTok = rawUsage is Map ? _asInt(rawUsage['input_tokens']) : null;
    final outTok = rawUsage is Map ? _asInt(rawUsage['output_tokens']) : null;
    final total = (inTok != null || outTok != null)
        ? ((inTok ?? 0) + (outTok ?? 0))
        : null;
    final usage = (inTok != null || outTok != null)
        ? AiTokenUsage(
            inputTokens: inTok,
            outputTokens: outTok,
            totalTokens: total,
          )
        : null;
    return (
      text: textParts.join('').trim(),
      toolCalls: toolCalls,
      rawAssistantMessage: {
        'role': 'assistant',
        'content': rawBlocks,
      },
      usage: (usage != null && usage.hasData) ? usage : null,
      rateLimit: _parseRateLimitHeaders(resp.headers),
    );
  }

  Future<_ProviderTurnResult> _callOllama({
    required String baseUrl,
    required String model,
    required List<Map<String, dynamic>> messages,
    required List<AiToolDeclaration> tools,
  }) async {
    final uri = Uri.parse('$baseUrl/api/chat');
    final body = <String, dynamic>{
      'model': model,
      'stream': false,
      'messages': messages,
      if (tools.isNotEmpty)
        'tools': [
          for (final t in tools)
            {
              'type': 'function',
              'function': {
                'name': t.name,
                'description': t.description,
                'parameters': t.parameters,
              },
            },
        ],
    };
    final resp = await _client
        .post(
          uri,
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(_defaultTimeout);
    _checkHttp(AiProvider.ollama, resp, null, model: model);
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final rawMsg = decoded['message'] is Map
        ? Map<String, dynamic>.from(decoded['message'] as Map)
        : <String, dynamic>{};

    final toolCalls = <AiToolCall>[];
    final rawCalls = rawMsg['tool_calls'];
    if (rawCalls is List) {
      for (int i = 0; i < rawCalls.length; i++) {
        final item = rawCalls[i];
        if (item is! Map) continue;
        final fn = item['function'];
        if (fn is! Map) continue;
        final name = fn['name']?.toString() ?? '';
        final rawArgs = fn['arguments'];
        Map<String, dynamic> parsedArgs = const {};
        String? parseErr;
        if (rawArgs is Map) {
          parsedArgs = Map<String, dynamic>.from(rawArgs);
        } else if (rawArgs is String && rawArgs.trim().isNotEmpty) {
          try {
            final d = jsonDecode(rawArgs);
            if (d is Map) {
              parsedArgs = Map<String, dynamic>.from(d);
            } else {
              parseErr = 'Expected JSON object arguments.';
            }
          } catch (e) {
            parseErr = '$e';
          }
        }
        if (name.isNotEmpty) {
          toolCalls.add(
            AiToolCall(
              id: 'ollama_call_$i',
              name: name,
              arguments: parsedArgs,
              rawArgumentsError: parseErr,
            ),
          );
        }
      }
    }

    final text = rawMsg['content']?.toString().trim() ?? '';
    final inTok = _asInt(decoded['prompt_eval_count']);
    final outTok = _asInt(decoded['eval_count']);
    final usage = (inTok != null || outTok != null)
        ? AiTokenUsage(
            inputTokens: inTok,
            outputTokens: outTok,
            totalTokens: (inTok ?? 0) + (outTok ?? 0),
          )
        : null;
    return (
      text: text,
      toolCalls: toolCalls,
      rawAssistantMessage: rawMsg,
      usage: (usage != null && usage.hasData) ? usage : null,
      rateLimit: null,
    );
  }

  AiRateLimitException _parseRateLimitException(
    AiProvider provider,
    http.Response resp,
    String? apiKey, {
    required String model,
  }) {
    final rateLimit = _parseRateLimitHeaders(resp.headers);
    Duration? retryAfter =
        parseAiRetryDelay(_headerCI(resp.headers, 'retry-after'));
    String? quotaMetric;
    String? quotaId;
    String detailMessage = '';
    String errorCode = '';

    try {
      final decoded = jsonDecode(resp.body);
      if (decoded is Map) {
        final err = decoded['error'];
        if (err is Map) {
          detailMessage = (err['message'] ?? '').toString();
          errorCode = (err['code'] ?? err['type'] ?? err['status'] ?? '')
              .toString();
          final details = err['details'];
          if (details is List) {
            for (final item in details) {
              if (item is! Map) continue;
              final type = (item['@type'] ?? '').toString();
              if (type.contains('RetryInfo')) {
                final delayStr = item['retryDelay']?.toString();
                retryAfter ??= parseAiRetryDelay(delayStr);
              } else if (type.contains('QuotaFailure')) {
                final violations = item['violations'];
                if (violations is List && violations.isNotEmpty) {
                  final first = violations.first;
                  if (first is Map) {
                    quotaMetric ??= first['quotaMetric']?.toString();
                    quotaId ??= first['quotaId']?.toString();
                  }
                }
              }
            }
          }
        } else if (decoded['message'] != null) {
          detailMessage = decoded['message'].toString();
        }
      }
    } catch (_) {
      // Non-JSON 429 body — fall back to raw snippet.
    }

    final combined =
        '$errorCode ${quotaId ?? ''} ${quotaMetric ?? ''} $detailMessage'
            .toLowerCase();
    final AiLimitKind kind;
    if (combined.contains('perday') ||
        combined.contains('per_day') ||
        combined.contains('per day') ||
        combined.contains('daily') ||
        combined.contains('rpd')) {
      kind = AiLimitKind.dailyQuotaExhausted;
    } else if (combined.contains('insufficient_quota') ||
        combined.contains('exceeded your current quota') ||
        combined.contains('billing') ||
        combined.contains('credit')) {
      kind = AiLimitKind.billingOrCredits;
    } else if (combined.contains('perminute') ||
        combined.contains('per_minute') ||
        combined.contains('per minute') ||
        combined.contains('rpm') ||
        combined.contains('tpm') ||
        combined.contains('rate_limit') ||
        retryAfter != null) {
      kind = AiLimitKind.perMinuteRateLimit;
    } else {
      kind = AiLimitKind.unknownRateLimit;
    }

    final snippet = sanitizeSecret(
      (detailMessage.isNotEmpty ? detailMessage : resp.body)
          .replaceAll('\n', ' ')
          .trim(),
      apiKey,
    );
    final clipped =
        snippet.length > 220 ? '${snippet.substring(0, 220)}…' : snippet;

    final prefix = switch (kind) {
      AiLimitKind.dailyQuotaExhausted =>
        'Daily quota exhausted for ${provider.shortLabel}${model.isNotEmpty ? ' ($model)' : ''}.',
      AiLimitKind.billingOrCredits =>
        'Quota or billing credits exhausted for ${provider.shortLabel}.',
      AiLimitKind.perMinuteRateLimit => retryAfter != null
          ? 'Rate limited by ${provider.shortLabel} — retry in ${retryAfter.inSeconds}s.'
          : 'Rate limited by ${provider.shortLabel} — retry shortly.',
      AiLimitKind.unknownRateLimit =>
        'Rate limit or quota reached for ${provider.shortLabel}.',
    };
    final detail = clipped.isNotEmpty ? ' $clipped' : '';
    return AiRateLimitException(
      provider: provider,
      model: model,
      kind: kind,
      retryAfter: retryAfter,
      quotaMetric: quotaMetric,
      quotaId: quotaId,
      message: '$prefix$detail',
      rateLimit: rateLimit,
    );
  }

  void _checkHttp(
    AiProvider provider,
    http.Response resp,
    String? apiKey, {
    required String model,
  }) {
    if (resp.statusCode >= 200 && resp.statusCode < 300) return;
    if (resp.statusCode == 429) {
      throw _parseRateLimitException(provider, resp, apiKey, model: model);
    }
    final cleanSnippet = sanitizeSecret(
      resp.body.length > 240 ? resp.body.substring(0, 240) : resp.body,
      apiKey,
    ).replaceAll('\n', ' ').trim();
    final reason = switch (resp.statusCode) {
      401 || 403 => 'Unauthorized — check your API key.',
      404 => 'Model or endpoint not found — check model name and base URL.',
      _ => cleanSnippet.isNotEmpty ? cleanSnippet : 'HTTP error',
    };
    throw StateError('${provider.label} HTTP ${resp.statusCode}: $reason');
  }
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../cli/scenario_compiler.dart';
import '../models/ai_tool_models.dart';
import '../navigation/deep_link.dart';
import '../services/ai_chat_service.dart';
import '../services/ai_provider_config.dart';
import '../services/ai_tool_dispatcher.dart';
import '../services/ai_usage_tracker.dart';
import '../services/diagnostics_log.dart';
import '../services/market_db_loader_stub.dart'
    if (dart.library.io) '../services/market_db_loader_io.dart'
    as market_db;
import '../services/pipeline_execution_service.dart';
import '../theme/app_theme.dart';
import 'ai_settings_dialog.dart';

/// Opens the session-only BYOK AI Assistant chat dialog (#319).
/// Automatically grounds matching `#230` scenario prompts with real outputs
/// from all 29 pure-Dart engines via [PipelineExecutionService].
Future<void> showAiChatDialog(
  BuildContext context, {
  String? initialPrompt,
  void Function(String studioToolId)? onOpenStudio,
  AiChatService? chatService,
  PipelineExecutionService? executionService,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => AiChatDialog(
      initialPrompt: initialPrompt,
      onOpenStudio: onOpenStudio,
      chatService: chatService,
      executionService: executionService,
    ),
  );
}

class AiChatDialog extends StatelessWidget {
  final String? initialPrompt;
  final void Function(String studioToolId)? onOpenStudio;
  final AiChatService? chatService;
  final PipelineExecutionService? executionService;

  const AiChatDialog({
    super.key,
    this.initialPrompt,
    this.onOpenStudio,
    this.chatService,
    this.executionService,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AiProviderConfig.instance,
      builder: (context, _) {
        final provider = AiProviderConfig.instance.activeProvider;
        final privacyBadge = provider.isLocal
            ? 'LOCAL ONLY (${provider.shortLabel})'
            : 'CLOUD: ${provider.shortLabel.toUpperCase()}';

        return AlertDialog(
          title: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              const Text('Ask AI Assistant (BYOK)'),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      privacyBadge,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: provider.isLocal
                            ? AppColors.positive
                            : AppColors.warning,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'AI Provider Settings',
                    icon: const Icon(Icons.settings_outlined, size: 19),
                    onPressed: () => showAiSettingsDialog(
                      context,
                      chatService: chatService,
                    ),
                  ),
                ],
              ),
            ],
          ),
          content: SizedBox(
            width: 600,
            child: AiChatPanel(
              initialPrompt: initialPrompt,
              onOpenStudio: onOpenStudio,
              onClose: () => Navigator.pop(context),
              closeOnOpenStudio: true,
              showHeader: false,
              showFooterActions: true,
              compact: false,
              chatService: chatService,
              executionService: executionService,
            ),
          ),
        );
      },
    );
  }
}

/// Reusable session-only BYOK AI chat panel shared between [AiChatDialog]
/// (narrow viewports & modal triggers) and the non-blocking right-side AI
/// drawer in `AppShell` (#321).
class AiChatPanel extends StatefulWidget {
  final String? initialPrompt;
  final void Function(String studioToolId)? onOpenStudio;
  final VoidCallback? onClose;
  final bool closeOnOpenStudio;
  final bool showHeader;
  final bool showFooterActions;
  final bool compact;
  final AiChatService? chatService;
  final PipelineExecutionService? executionService;

  const AiChatPanel({
    super.key,
    this.initialPrompt,
    this.onOpenStudio,
    this.onClose,
    this.closeOnOpenStudio = false,
    this.showHeader = true,
    this.showFooterActions = false,
    this.compact = false,
    this.chatService,
    this.executionService,
  });

  @override
  State<AiChatPanel> createState() => _AiChatPanelState();
}

class _AiChatPanelState extends State<AiChatPanel> {
  late final AiChatService _chatService = widget.chatService ?? AiChatService();
  late final PipelineExecutionService _execService =
      widget.executionService ??
          PipelineExecutionService(
            externalFundResolver: market_db.loadMarketDbTicker,
          );
  late final AiToolDispatcher _dispatcher =
      AiToolDispatcher(executionService: _execService);
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final List<AiChatMessage> _messages = [];
  final Map<int, String> _msgMeta = {};
  final Set<AiProvider> _dismissedSoftWarn = {};
  final List<AiToolCallTrace> _liveTraces = [];
  Timer? _cooldownTimer;

  bool _sending = false;
  bool _cancelled = false;
  String _progressStatus = '';
  int _draftEstTokens = 0;

  AiProviderConfig get _config => AiProviderConfig.instance;
  AiUsageTracker get _usage => AiUsageTracker.instance;

  @override
  void initState() {
    super.initState();
    _config.ensureLoaded();
    _usage.ensureLoaded();
    _inputCtrl.addListener(_onDraftChanged);
    _applyInitialPrompt(widget.initialPrompt);
    _syncCooldownTimer();
  }

  void _onDraftChanged() {
    final est = AiChatService.estimateTokens(_inputCtrl.text.trim());
    final wasLarge = _draftEstTokens >= 1200;
    final isLarge = est >= 1200;
    if (isLarge != wasLarge || (isLarge && (est - _draftEstTokens).abs() >= 100)) {
      if (mounted) setState(() => _draftEstTokens = est);
    } else if (!isLarge && _draftEstTokens != est) {
      _draftEstTokens = est;
    }
  }

  void _syncCooldownTimer() {
    final remaining = _usage.remainingCooldown(_config.activeProvider);
    if (remaining > Duration.zero) {
      _cooldownTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) {
          _cooldownTimer?.cancel();
          _cooldownTimer = null;
          return;
        }
        final rem = _usage.remainingCooldown(_config.activeProvider);
        if (rem <= Duration.zero) {
          _cooldownTimer?.cancel();
          _cooldownTimer = null;
        }
        setState(() {});
      });
    } else {
      _cooldownTimer?.cancel();
      _cooldownTimer = null;
    }
  }

  @override
  void didUpdateWidget(covariant AiChatPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialPrompt != oldWidget.initialPrompt) {
      _applyInitialPrompt(widget.initialPrompt);
    }
  }

  void _applyInitialPrompt(String? prompt) {
    final trimmed = prompt?.trim() ?? '';
    if (trimmed.isEmpty) return;
    _inputCtrl.text = trimmed;
    _inputCtrl.selection = TextSelection.collapsed(offset: trimmed.length);
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _inputCtrl.removeListener(_onDraftChanged);
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<GroundedToolRun?> _groundScenario(CompiledScenario scenario) async {
    try {
      final Map<String, dynamic> recipe = scenario.pipelineRecipe ??
          {
            'schemaVersion': 1,
            'name': scenario.label,
            'steps': [
              {
                'id': 'step_1',
                'tool': scenario.envelope!.tool,
                'inputs': scenario.envelope!.inputs,
              },
            ],
          };
      final run = await _execService.execute(recipe);
      final firstStep = run.executionOrder.isNotEmpty
          ? run.steps[run.executionOrder.first]
          : null;
      return GroundedToolRun(
        toolId: scenario.toolId ?? (firstStep?.tool ?? 'pipeline_studio'),
        label: scenario.label,
        runId: firstStep?.runId ?? run.stepRunIds.values.firstOrNull,
        safeForAutomation: !run.halted,
        outputJson: jsonEncode(run.toJson()['steps']),
        inferredAssumptions: scenario.inferredAssumptions,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _send() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || _sending) return;

    final provider = _config.activeProvider;
    if (_usage.remainingCooldown(provider) > Duration.zero) {
      _syncCooldownTimer();
      return;
    }

    final settings = _config.settings;
    final mode = settings.toolMode;
    final model = settings.modelFor(provider);
    final baseUrl = settings.baseUrlFor(provider);
    final apiKey = await _config.getApiKey(provider);

    final priorHistory = List<AiChatMessage>.from(_messages);
    setState(() {
      _messages.add(AiChatMessage(role: 'user', content: text));
      _inputCtrl.clear();
      _sending = true;
      _cancelled = false;
      _progressStatus = mode == AiToolMode.nativeTools
          ? 'Thinking (round 1/${settings.maxToolRounds})…'
          : '';
      _liveTraces.clear();
    });
    _scrollToBottom();

    try {
      final res = await _chatService.sendMessage(
        provider: provider,
        model: model,
        baseUrl: baseUrl,
        apiKey: apiKey,
        history: priorHistory,
        userMessage: text,
        groundWithCalculators: mode != AiToolMode.off,
        grounder: _groundScenario,
        maxTokens: settings.maxOutputTokens,
        maxHistoryMessages: settings.maxHistoryMessages,
        maxGroundingChars: settings.maxGroundingChars,
        tools: mode == AiToolMode.nativeTools
            ? selectToolsForPrompt(text)
            : null,
        toolExecutor:
            mode == AiToolMode.nativeTools ? _dispatcher.execute : null,
        maxToolRounds: settings.maxToolRounds,
        isCancelled: () => _cancelled,
        onProgress: (status) {
          if (mounted) setState(() => _progressStatus = status);
        },
        onToolTrace: (trace) {
          if (mounted) setState(() => _liveTraces.add(trace));
        },
        onRoundComplete: ({usage, rateLimit, estimatedTokens = 0}) {
          _usage.recordSuccess(
            provider: provider,
            usage: usage,
            estimatedTokens: estimatedTokens,
            rateLimit: rateLimit,
          );
        },
      );
      if (!mounted) return;
      final run = res.toolRun;
      final metaParts = <String>[
        if (res.usage != null && res.usage!.hasData)
          '${AiChatService.formatTokenCount(res.usage!.effectiveTotal)} tok',
        if (res.roundsUsed > 1) '${res.roundsUsed} rounds',
        if (res.historyTrimmedCount > 0)
          'trimmed ${res.historyTrimmedCount} older msg${res.historyTrimmedCount == 1 ? '' : 's'}',
        if (res.groundingTruncated) 'JSON trimmed',
        if (res.note != null) res.note!,
      ];
      setState(() {
        final idx = _messages.length;
        _messages.add(
          AiChatMessage(
            role: 'assistant',
            content: res.reply,
            toolBadge: run == null
                ? null
                : 'Grounded: ${run.toolId} (${run.runId?.substring(0, 8) ?? 'run'})',
            studioToolId: res.compiledScenario?.toolId,
            toolCalls: res.toolCalls,
          ),
        );
        if (metaParts.isNotEmpty) {
          _msgMeta[idx] = metaParts.join(' · ');
        }
        _sending = false;
        _progressStatus = '';
        _liveTraces.clear();
      });
      _scrollToBottom();
    } on AiRateLimitException catch (e) {
      _usage.recordRateLimit(e);
      if (!mounted) return;
      _syncCooldownTimer();
      setState(() {
        _messages.add(
          AiChatMessage(
            role: 'assistant',
            content: AiChatService.sanitizeSecret(e.message, apiKey),
            toolCalls: List<AiToolCallTrace>.from(_liveTraces),
            isError: true,
          ),
        );
        _sending = false;
        _progressStatus = '';
        _liveTraces.clear();
      });
      _scrollToBottom();
    } catch (e) {
      final msg = AiChatService.formatError(e, apiKey);
      if (msg != 'Cancelled.') {
        DiagnosticsLog.instance.log(
          'AiChat',
          '${provider.shortLabel} ($model): $msg',
          tag: DiagnosticTag.error,
          isError: true,
        );
      }
      if (!mounted) return;
      setState(() {
        _messages.add(
          AiChatMessage(
            role: 'assistant',
            content: msg,
            toolCalls: List<AiToolCallTrace>.from(_liveTraces),
            isError: true,
          ),
        );
        _sending = false;
        _progressStatus = '';
        _liveTraces.clear();
      });
      _scrollToBottom();
    }
  }

  Future<void> _openUsageDashboard(String url) async {
    try {
      final launched = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (launched) return;
    } catch (_) {
      // Fall back to copying URL.
    }
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        duration: Duration(seconds: 2),
        content: Text('Copied provider usage dashboard URL to clipboard.'),
      ),
    );
  }

  void _clearChat() {
    setState(() {
      _messages.clear();
      _msgMeta.clear();
    });
  }

  Widget _usagePill({
    required AiProvider provider,
    required ProviderDailyUsage daily,
    required AiSettings settings,
    required AiRateLimitSnapshot? headers,
    required bool exhausted,
  }) {
    final reqLimit = provider.isLocal ? null : settings.dailyRequestWarnLimit;
    final tokLimit = provider.isLocal ? null : settings.dailyTokenWarnLimit;
    final reqRatio =
        (reqLimit != null && reqLimit > 0) ? daily.requests / reqLimit : 0.0;
    final tokRatio =
        (tokLimit != null && tokLimit > 0) ? daily.totalTokens / tokLimit : 0.0;
    final maxRatio = reqRatio > tokRatio ? reqRatio : tokRatio;
    final Color tint = exhausted || maxRatio >= 1.0
        ? AppColors.negative
        : (maxRatio >= 0.8 ? AppColors.warning : AppColors.textSecondary);

    final parts = <String>[
      if (provider.isLocal)
        'Local · ${daily.requests} req'
      else
        'Today: ${daily.requests}${reqLimit != null ? '/$reqLimit' : ''} req',
      if (daily.totalTokens > 0)
        '${AiChatService.formatTokenCount(daily.totalTokens)} tok',
      if (!provider.isLocal && headers?.remainingRequests != null)
        '${headers!.remainingRequests} left',
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tint.withValues(alpha: 0.35)),
      ),
      child: Text(
        parts.join(' · '),
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: tint,
        ),
      ),
    );
  }

  Widget _limitBanner({
    required BuildContext context,
    required AiProvider provider,
    required ProviderDailyUsage daily,
    required Duration cooldown,
    required bool exhausted,
  }) {
    final cooling = cooldown > Duration.zero;
    final url = provider.usageDashboardUrl;
    final headline = cooling
        ? 'Rate limit hit — retry in ${cooldown.inSeconds}s'
        : (daily.lastErrorKind == AiLimitKind.billingOrCredits
            ? 'Quota or billing credits exhausted for ${provider.shortLabel}.'
            : 'Daily quota exhausted for ${provider.shortLabel}.');
    final detail = daily.lastQuotaId ?? daily.lastQuotaMetric;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: (cooling ? AppColors.warning : AppColors.negative)
            .withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: (cooling ? AppColors.warning : AppColors.negative)
              .withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                cooling ? Icons.timer_outlined : Icons.error_outline,
                size: 15,
                color: cooling ? AppColors.warning : AppColors.negative,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  headline,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: cooling ? AppColors.warning : AppColors.negative,
                  ),
                ),
              ),
            ],
          ),
          if (detail != null && detail.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              detail,
              style: TextStyle(fontSize: 10.5, color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              if (cooling)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: () {
                    _usage.clearCooldown(provider);
                    _syncCooldownTimer();
                  },
                  child: const Text('Override', style: TextStyle(fontSize: 11)),
                ),
              if (url != null)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: () => _openUsageDashboard(url),
                  icon: const Icon(Icons.open_in_new, size: 13),
                  label: const Text(
                    'Usage Dashboard',
                    style: TextStyle(fontSize: 11),
                  ),
                ),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                onPressed: () => showAiSettingsDialog(
                  context,
                  chatService: widget.chatService,
                ),
                child:
                    const Text('AI Settings', style: TextStyle(fontSize: 11)),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                onPressed: _copyFallbackPrompt,
                child:
                    const Text('Copy Prompt', style: TextStyle(fontSize: 11)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _copyFallbackPrompt() async {
    final prompt = _inputCtrl.text.trim().isNotEmpty
        ? _inputCtrl.text.trim()
        : (_messages.where((m) => m.role == 'user').lastOrNull?.content ?? '');
    final compiled = compileNaturalLanguageScenario(prompt);
    await Clipboard.setData(ClipboardData(text: compiled.aiPromptFallback));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        duration: Duration(seconds: 2),
        content: Text('Copied structured AI prompt to clipboard.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_config, _usage]),
      builder: (context, _) {
        final provider = _config.activeProvider;
        final settings = _config.settings;
        final daily = _usage.usageFor(provider);
        final headers = _usage.latestRateLimit(provider);
        final cooldown = _usage.remainingCooldown(provider);
        final exhausted = _usage.isQuotaExhaustedToday(provider);
        final cooling = !provider.isLocal && cooldown > Duration.zero;
        if (cooling && _cooldownTimer == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _syncCooldownTimer();
          });
        }
        final webDisabled = _config.isWebDisabled;
        final privacyBadge = provider.isLocal
            ? 'LOCAL ONLY (${provider.shortLabel})'
            : 'CLOUD: ${provider.shortLabel.toUpperCase()}';
        final reqWarnHit = !provider.isLocal &&
            settings.dailyRequestWarnLimit != null &&
            daily.requests >= settings.dailyRequestWarnLimit!;
        final tokWarnHit = !provider.isLocal &&
            settings.dailyTokenWarnLimit != null &&
            daily.totalTokens >= settings.dailyTokenWarnLimit!;
        final showSoftWarn = !webDisabled &&
            !exhausted &&
            !cooling &&
            (reqWarnHit || tokWarnHit) &&
            !_dismissedSoftWarn.contains(provider);

        final messageList = Container(
          height: widget.compact ? null : 290,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: widget.compact ? AppColors.bg.withValues(alpha: 0.45) : AppColors.surface,
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(8),
          ),
          child: _messages.isEmpty
              ? Center(
                  child: Text(
                    'Session-only chat (never saved to disk).\n'
                    'Try: "retire at 58 with \$80k spend and 3.5% inflation"',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                )
              : ListView.builder(
                  controller: _scrollCtrl,
                  itemCount: _messages.length,
                  itemBuilder: (_, i) {
                    final m = _messages[i];
                    final isUser = m.role == 'user';
                    final meta = _msgMeta[i];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: isUser
                            ? CrossAxisAlignment.end
                            : CrossAxisAlignment.start,
                        children: [
                          if (m.toolBadge != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 3),
                              child: Text(
                                m.toolBadge!,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.positive,
                                ),
                              ),
                            ),
                          if (m.toolCalls.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Wrap(
                                spacing: 4,
                                runSpacing: 4,
                                children: [
                                  for (final tc in m.toolCalls)
                                    _ToolTraceChip(
                                      trace: tc,
                                      onOpenStudio: widget.onOpenStudio == null
                                          ? null
                                          : (id) {
                                              if (widget.closeOnOpenStudio) {
                                                widget.onClose?.call();
                                              }
                                              widget.onOpenStudio!(id);
                                            },
                                    ),
                                ],
                              ),
                            ),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: isUser
                                  ? AppColors.accent.withValues(alpha: 0.16)
                                  : AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(8),
                              border: m.isError
                                  ? Border.all(color: AppColors.negative)
                                  : null,
                            ),
                            child: SelectableText(
                              m.content,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: m.isError
                                    ? AppColors.negative
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                          if (meta != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                meta,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          if (m.studioToolId != null &&
                              widget.onOpenStudio != null)
                            TextButton.icon(
                              onPressed: () {
                                final target = studioToolIdForEnvelopeTool(
                                  m.studioToolId!,
                                );
                                if (widget.closeOnOpenStudio) {
                                  widget.onClose?.call();
                                }
                                widget.onOpenStudio!(target);
                              },
                              icon: const Icon(Icons.open_in_new, size: 14),
                              label: const Text(
                                'Open in Studio',
                                style: TextStyle(fontSize: 11.5),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
        );

        final sendDisabled = _sending || cooling;
        final composer = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!provider.isLocal && _draftEstTokens >= 1200)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '~${AiChatService.formatTokenCount(_draftEstTokens)} est. input tok (cloud)',
                  style: TextStyle(fontSize: 10.5, color: AppColors.warning),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    maxLines: 3,
                    minLines: 1,
                    decoration: InputDecoration(
                      hintText: widget.compact
                          ? 'Ask or paste scenario…'
                          : 'Ask a question or paste a scenario…',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                if (widget.compact)
                  IconButton.filled(
                    tooltip: cooling
                        ? 'Retry in ${cooldown.inSeconds}s'
                        : 'Send message',
                    onPressed: sendDisabled ? null : _send,
                    icon: _sending
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send, size: 16),
                  )
                else
                  FilledButton.icon(
                    onPressed: sendDisabled ? null : _send,
                    icon: _sending
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send, size: 16),
                    label: Text(
                      cooling ? '${cooldown.inSeconds}s' : 'Send',
                    ),
                  ),
              ],
            ),
          ],
        );

        final chatBody = webDisabled
            ? Column(
                mainAxisSize:
                    widget.compact ? MainAxisSize.max : MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'In-app BYOK AI calls and API keys are disabled on Web builds for security. '
                    'Use the desktop/mobile app, or copy a structured prompt below for an external AI client.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _copyFallbackPrompt,
                    icon: const Icon(Icons.copy_all_outlined, size: 16),
                    label: const Text('Copy AI Prompt'),
                  ),
                ],
              )
            : Column(
                mainAxisSize:
                    widget.compact ? MainAxisSize.max : MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!widget.showHeader)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _usagePill(
                            provider: provider,
                            daily: daily,
                            settings: settings,
                            headers: headers,
                            exhausted: exhausted,
                          ),
                        ],
                      ),
                    ),
                  if (cooling || exhausted)
                    _limitBanner(
                      context: context,
                      provider: provider,
                      daily: daily,
                      cooldown: cooldown,
                      exhausted: exhausted,
                    ),
                  if (showSoftWarn)
                    Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.warning.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppColors.warning.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            size: 15,
                            color: AppColors.warning,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              reqWarnHit
                                  ? 'Reached your ${settings.dailyRequestWarnLimit} req/day soft limit for ${provider.shortLabel}.'
                                  : 'Reached your ${AiChatService.formatTokenCount(settings.dailyTokenWarnLimit!)} tok/day soft limit for ${provider.shortLabel}.',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Dismiss warning',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 22,
                              minHeight: 22,
                            ),
                            icon: const Icon(Icons.close, size: 14),
                            onPressed: () => setState(
                              () => _dismissedSoftWarn.add(provider),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: SegmentedButton<AiToolMode>(
                      showSelectedIcon: false,
                      style: ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        padding: WidgetStateProperty.all(
                          const EdgeInsets.symmetric(horizontal: 6),
                        ),
                      ),
                      segments: [
                        for (final m in AiToolMode.values)
                          ButtonSegment(
                            value: m,
                            tooltip: m.description,
                            label: Text(
                              m.label,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                      ],
                      selected: {settings.toolMode},
                      onSelectionChanged: (sel) {
                        _config.updateSettings(
                          activeProvider: provider,
                          model: settings.modelFor(provider),
                          toolMode: sel.first,
                        );
                      },
                    ),
                  ),
                  if (widget.compact)
                    Expanded(child: messageList)
                  else
                    messageList,
                  if (_sending)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  _progressStatus.isNotEmpty
                                      ? _progressStatus
                                      : 'Working…',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                              TextButton(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 6),
                                ),
                                onPressed: () =>
                                    setState(() => _cancelled = true),
                                child: const Text(
                                  'Stop',
                                  style: TextStyle(fontSize: 11),
                                ),
                              ),
                            ],
                          ),
                          if (_liveTraces.isNotEmpty)
                            Wrap(
                              spacing: 4,
                              runSpacing: 4,
                              children: [
                                for (final tc in _liveTraces)
                                  _ToolTraceChip(trace: tc),
                              ],
                            ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  composer,
                ],
              );

        return Column(
          mainAxisSize: widget.compact ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showHeader)
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 6, 8),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  border: Border(bottom: BorderSide(color: AppColors.border)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.auto_awesome,
                          size: 18,
                          color: AppColors.accent,
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Ask AI',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'AI Provider Settings',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.settings_outlined, size: 18),
                          onPressed: () => showAiSettingsDialog(
                            context,
                            chatService: widget.chatService,
                          ),
                        ),
                        if (widget.onClose != null)
                          IconButton(
                            tooltip: 'Hide AI drawer (Cmd/Ctrl+J)',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: widget.onClose,
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: (provider.isLocal
                                    ? AppColors.positive
                                    : AppColors.warning)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            privacyBadge,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: provider.isLocal
                                  ? AppColors.positive
                                  : AppColors.warning,
                            ),
                          ),
                        ),
                        if (!webDisabled)
                          _usagePill(
                            provider: provider,
                            daily: daily,
                            settings: settings,
                            headers: headers,
                            exhausted: exhausted,
                          ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          onPressed: _copyFallbackPrompt,
                          icon: const Icon(Icons.copy_all_outlined, size: 13),
                          label: const Text(
                            'Copy Prompt',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                        if (_messages.isNotEmpty)
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 6),
                            ),
                            onPressed: _clearChat,
                            child: const Text(
                              'Clear',
                              style: TextStyle(fontSize: 11),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            if (widget.compact)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  child: chatBody,
                ),
              )
            else
              chatBody,
            if (widget.showFooterActions) ...[
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 4,
                runSpacing: 4,
                children: [
                  if (_messages.isNotEmpty)
                    TextButton(
                      onPressed: _clearChat,
                      child: const Text('Clear Chat'),
                    ),
                  TextButton.icon(
                    onPressed: _copyFallbackPrompt,
                    icon: const Icon(Icons.copy_all_outlined, size: 15),
                    label: const Text('Copy AI Prompt'),
                  ),
                  if (widget.onClose != null)
                    TextButton(
                      onPressed: widget.onClose,
                      child: const Text('Close'),
                    ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

class _ToolTraceChip extends StatefulWidget {
  final AiToolCallTrace trace;
  final void Function(String studioToolId)? onOpenStudio;

  const _ToolTraceChip({
    required this.trace,
    this.onOpenStudio,
  });

  @override
  State<_ToolTraceChip> createState() => _ToolTraceChipState();
}

class _ToolTraceChipState extends State<_ToolTraceChip> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.trace;
    final status = t.auditStatus ?? (t.isError ? 'ERROR' : 'OK');
    final Color tint = (t.isError || status == 'CRITICAL' || status == 'ERROR')
        ? AppColors.negative
        : (status == 'WARN' || status == 'EMPTY'
            ? AppColors.warning
            : AppColors.positive);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: tint.withValues(alpha: 0.4)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _expanded
                      ? Icons.keyboard_arrow_down
                      : Icons.keyboard_arrow_right,
                  size: 13,
                  color: tint,
                ),
                const SizedBox(width: 2),
                Flexible(
                  child: Text(
                    '${t.tool} · $status · ${t.durationMs}ms',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: tint,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_expanded)
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.bg.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (t.summarizedArgs.isNotEmpty || t.runId != null)
                  Text(
                    [
                      if (t.summarizedArgs.isNotEmpty) 'args: ${t.summarizedArgs}',
                      if (t.runId != null)
                        'runId: ${t.runId!.length > 10 ? t.runId!.substring(0, 10) : t.runId}',
                    ].join(' · '),
                    style: TextStyle(
                      fontSize: 10,
                      color: AppColors.textSecondary,
                    ),
                  ),
                const SizedBox(height: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 140),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      t.outputPreview,
                      style: TextStyle(
                        fontSize: 10,
                        fontFamily: 'monospace',
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
                if (t.studioToolId != null && widget.onOpenStudio != null)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                    onPressed: () => widget.onOpenStudio!(t.studioToolId!),
                    icon: const Icon(Icons.open_in_new, size: 13),
                    label: const Text(
                      'Open in Studio',
                      style: TextStyle(fontSize: 10.5),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

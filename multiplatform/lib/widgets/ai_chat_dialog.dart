import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../cli/scenario_compiler.dart';
import '../navigation/deep_link.dart';
import '../services/ai_chat_service.dart';
import '../services/ai_provider_config.dart';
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

class AiChatDialog extends StatefulWidget {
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
  State<AiChatDialog> createState() => _AiChatDialogState();
}

class _AiChatDialogState extends State<AiChatDialog> {
  late final AiChatService _chatService = widget.chatService ?? AiChatService();
  late final PipelineExecutionService _execService =
      widget.executionService ?? PipelineExecutionService();
  final TextEditingController _inputCtrl = TextEditingController();
  final List<AiChatMessage> _messages = [];

  bool _groundWithCalculators = true;
  bool _sending = false;

  AiProviderConfig get _config => AiProviderConfig.instance;

  @override
  void initState() {
    super.initState();
    _config.ensureLoaded();
    if (widget.initialPrompt != null && widget.initialPrompt!.trim().isNotEmpty) {
      _inputCtrl.text = widget.initialPrompt!.trim();
    }
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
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
    final settings = _config.settings;
    final model = settings.modelFor(provider);
    final baseUrl = settings.baseUrlFor(provider);
    final apiKey = await _config.getApiKey(provider);

    final priorHistory = List<AiChatMessage>.from(_messages);
    setState(() {
      _messages.add(AiChatMessage(role: 'user', content: text));
      _inputCtrl.clear();
      _sending = true;
    });

    try {
      final res = await _chatService.sendMessage(
        provider: provider,
        model: model,
        baseUrl: baseUrl,
        apiKey: apiKey,
        history: priorHistory,
        userMessage: text,
        groundWithCalculators: _groundWithCalculators,
        grounder: _groundScenario,
      );
      if (!mounted) return;
      final run = res.toolRun;
      setState(() {
        _messages.add(
          AiChatMessage(
            role: 'assistant',
            content: res.reply,
            toolBadge: run == null
                ? null
                : 'Grounded: ${run.toolId} (${run.runId?.substring(0, 8) ?? 'run'})',
            studioToolId: res.compiledScenario?.toolId,
          ),
        );
        _sending = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _messages.add(
          AiChatMessage(
            role: 'assistant',
            content: AiChatService.sanitizeSecret('$e', apiKey),
            isError: true,
          ),
        );
        _sending = false;
      });
    }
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
      listenable: _config,
      builder: (context, _) {
        final provider = _config.activeProvider;
        final webDisabled = _config.isWebDisabled;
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
                    onPressed: () => showAiSettingsDialog(context),
                  ),
                ],
              ),
            ],
          ),
          content: SizedBox(
            width: 600,
            child: webDisabled
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'In-app BYOK AI calls and API keys are disabled on Web builds for security (#288). '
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
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Ground matching questions with local calculators',
                          style: TextStyle(fontSize: 12),
                        ),
                        value: _groundWithCalculators,
                        onChanged: (v) =>
                            setState(() => _groundWithCalculators = v),
                      ),
                      Container(
                        height: 290,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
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
                                itemCount: _messages.length,
                                itemBuilder: (_, i) {
                                  final m = _messages[i];
                                  final isUser = m.role == 'user';
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: Column(
                                      crossAxisAlignment: isUser
                                          ? CrossAxisAlignment.end
                                          : CrossAxisAlignment.start,
                                      children: [
                                        if (m.toolBadge != null)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: 3,
                                            ),
                                            child: Text(
                                              m.toolBadge!,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.positive,
                                              ),
                                            ),
                                          ),
                                        Container(
                                          padding: const EdgeInsets.all(10),
                                          decoration: BoxDecoration(
                                            color: isUser
                                                ? AppColors.accent
                                                    .withValues(alpha: 0.16)
                                                : AppColors.surfaceElevated,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: m.isError
                                                ? Border.all(
                                                    color: AppColors.negative,
                                                  )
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
                                        if (m.studioToolId != null &&
                                            widget.onOpenStudio != null)
                                          TextButton.icon(
                                            onPressed: () {
                                              final target =
                                                  studioToolIdForEnvelopeTool(
                                                m.studioToolId!,
                                              );
                                              Navigator.pop(context);
                                              widget.onOpenStudio!(target);
                                            },
                                            icon: const Icon(
                                              Icons.open_in_new,
                                              size: 14,
                                            ),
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
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _inputCtrl,
                              maxLines: 2,
                              minLines: 1,
                              decoration: const InputDecoration(
                                hintText: 'Ask a question or paste a scenario…',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              onSubmitted: (_) => _send(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.icon(
                            onPressed: _sending ? null : _send,
                            icon: _sending
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.send, size: 16),
                            label: const Text('Send'),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
          actions: [
            if (_messages.isNotEmpty)
              TextButton(
                onPressed: () => setState(_messages.clear),
                child: const Text('Clear Chat'),
              ),
            TextButton.icon(
              onPressed: _copyFallbackPrompt,
              icon: const Icon(Icons.copy_all_outlined, size: 15),
              label: const Text('Copy AI Prompt'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }
}

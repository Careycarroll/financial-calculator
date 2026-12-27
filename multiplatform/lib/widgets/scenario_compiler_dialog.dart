import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../cli/scenario_compiler.dart';
import '../navigation/deep_link.dart';
import '../theme/app_theme.dart';
import 'ai_chat_dialog.dart';

/// Opens the local-first Natural-Language Scenario Compiler dialog (#230).
/// Zero embedded LLM API keys — compiles structured prompts deterministically
/// and provides a Copy AI Prompt fallback for free-form requests.
Future<void> showScenarioCompilerDialog(
  BuildContext context, {
  required void Function(String studioToolId) onOpenStudio,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => ScenarioCompilerDialog(onOpenStudio: onOpenStudio),
  );
}

class ScenarioCompilerDialog extends StatefulWidget {
  final void Function(String studioToolId) onOpenStudio;

  const ScenarioCompilerDialog({super.key, required this.onOpenStudio});

  @override
  State<ScenarioCompilerDialog> createState() => _ScenarioCompilerDialogState();
}

class _ScenarioCompilerDialogState extends State<ScenarioCompilerDialog> {
  static const JsonEncoder _pretty = JsonEncoder.withIndent('  ');
  static const List<String> _examples = [
    '60/40 if rates jump 200bps and tech drops 35%',
    'retire at 58 with \$80k spend and 3.5% inflation',
    'tax-loss harvest NVDA vs SMH',
    '\$250k for 20 years at 7% return and 15% vol',
    '10 year bond 4.5% coupon rates jump 100bps',
  ];

  final TextEditingController _promptCtrl = TextEditingController();
  CompiledScenario? _compiled;

  @override
  void dispose() {
    _promptCtrl.dispose();
    super.dispose();
  }

  void _compile([String? overrideText]) {
    if (overrideText != null) {
      _promptCtrl.text = overrideText;
    }
    setState(() {
      _compiled = compileNaturalLanguageScenario(_promptCtrl.text);
    });
  }

  Future<void> _copy(String label, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text('Copied $label to clipboard.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final res = _compiled;
    final payloadJson = res == null
        ? null
        : _pretty.convert(res.pipelineRecipe ?? res.envelope?.toJson() ?? {});

    return AlertDialog(
      title: const Text('Natural-Language Scenario Compiler'),
      content: SizedBox(
        width: 580,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _promptCtrl,
                autofocus: true,
                maxLines: 2,
                decoration: const InputDecoration(
                  hintText: 'e.g. 60/40 if rates jump 200bps and tech drops 35%',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _compile(),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final ex in _examples)
                    ActionChip(
                      label: Text(ex, style: const TextStyle(fontSize: 11)),
                      onPressed: () => _compile(ex),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _compile,
                icon: const Icon(Icons.auto_fix_high, size: 16),
                label: const Text('Compile Scenario'),
              ),
              if (res != null) ...[
                const Divider(height: 22),
                Row(
                  children: [
                    Icon(
                      res.matched
                          ? (res.safeForAutomation
                              ? Icons.check_circle_outline
                              : Icons.warning_amber_rounded)
                          : Icons.help_outline,
                      size: 18,
                      color: res.matched
                          ? (res.safeForAutomation
                              ? AppColors.positive
                              : AppColors.negative)
                          : AppColors.warning,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        res.label,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (res.matched)
                      Text(
                        res.safeForAutomation ? 'AUDIT PASS' : 'AUDIT BLOCKED',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: res.safeForAutomation
                              ? AppColors.positive
                              : AppColors.negative,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  res.summary,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                if (res.inferredAssumptions.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Inferred Defaults (Review Before Running):',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  for (final a in res.inferredAssumptions)
                    Text(
                      '• $a',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.warning,
                      ),
                    ),
                ],
                if (res.matched && payloadJson != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 200),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      border: Border.all(color: AppColors.border),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        payloadJson,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (res != null)
          TextButton.icon(
            onPressed: () {
              final prompt = _promptCtrl.text.trim();
              Navigator.pop(context);
              showAiChatDialog(
                context,
                initialPrompt: prompt,
                onOpenStudio: widget.onOpenStudio,
              );
            },
            icon: const Icon(Icons.smart_toy_outlined, size: 16),
            label: const Text('Ask AI'),
          ),
        if (res != null)
          TextButton.icon(
            onPressed: () => _copy('AI prompt', res.aiPromptFallback),
            icon: const Icon(Icons.copy_all_outlined, size: 16),
            label: const Text('Copy AI Prompt'),
          ),
        if (res != null && res.matched && payloadJson != null)
          OutlinedButton.icon(
            onPressed: () => _copy(
              res.pipelineRecipe != null ? 'pipeline recipe JSON' : 'envelope JSON',
              payloadJson,
            ),
            icon: const Icon(Icons.data_object, size: 16),
            label: const Text('Copy JSON'),
          ),
        if (res != null && res.matched && res.toolId != null)
          FilledButton.icon(
            onPressed: () {
              final studioId = studioToolIdForEnvelopeTool(res.toolId!);
              Navigator.pop(context);
              widget.onOpenStudio(studioId);
            },
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const Text('Open Studio'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

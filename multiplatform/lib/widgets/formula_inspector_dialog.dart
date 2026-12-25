import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/formula_trace.dart';
import '../theme/app_theme.dart';

/// Compact icon button to open the "Show Your Work" dialog for a metric.
class FormulaInspectorButton extends StatelessWidget {
  final FormulaTrace trace;
  final double size;

  const FormulaInspectorButton({
    super.key,
    required this.trace,
    this.size = 16,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Show formula for ${trace.label}',
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
      icon: Icon(Icons.functions, size: size, color: AppColors.textMuted),
      onPressed: () => showFormulaInspectorDialog(context, trace),
    );
  }
}

/// Opens a reusable modal showing the exact formula, intermediate terms,
/// and data window used to compute a metric (#249).
Future<void> showFormulaInspectorDialog(
  BuildContext context,
  FormulaTrace trace,
) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _FormulaInspectorDialog(trace: trace),
  );
}

class _FormulaInspectorDialog extends StatefulWidget {
  final FormulaTrace trace;

  const _FormulaInspectorDialog({required this.trace});

  @override
  State<_FormulaInspectorDialog> createState() =>
      _FormulaInspectorDialogState();
}

class _FormulaInspectorDialogState extends State<_FormulaInspectorDialog> {
  bool _copied = false;

  Future<void> _copyMarkdown() async {
    await Clipboard.setData(ClipboardData(text: widget.trace.toMarkdown()));
    if (!mounted) return;
    setState(() => _copied = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.trace;
    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.functions,
                    size: 18,
                    color: AppColors.accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Show Your Work · ${t.label}',
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.bg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t.value,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: AppColors.accent,
                              ),
                            ),
                            const SizedBox(height: 6),
                            SelectableText(
                              t.formula,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontFamily: 'monospace',
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (t.dataWindow != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Data window: ${t.dataWindow}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                      if (t.terms.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        const Text(
                          'Intermediate Values',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        for (final entry in t.terms.entries)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  entry.key,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontFamily: 'monospace',
                                    color: AppColors.textMuted,
                                  ),
                                ),
                                Text(
                                  entry.value,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    fontFamily: 'monospace',
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                      if (t.steps.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        const Text(
                          'Step-by-Step Calculation',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        for (var i = 0; i < t.steps.length; i++)
                          _buildStepTile(i + 1, t.steps[i]),
                      ],
                      if (t.note != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          t.note!,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: _copyMarkdown,
                    icon: Icon(_copied ? Icons.check : Icons.copy, size: 14),
                    label: Text(_copied ? 'Copied' : 'Copy MD'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepTile(int number, CalculationStep step) {
    final bg = step.isMajor
        ? AppColors.accent.withValues(alpha: 0.10)
        : AppColors.bg;
    final border = step.isMajor
        ? AppColors.accent.withValues(alpha: 0.45)
        : AppColors.border;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '$number. ${step.label}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: step.isMajor ? FontWeight.w700 : FontWeight.w600,
                  color: step.isMajor
                      ? AppColors.accent
                      : AppColors.textPrimary,
                ),
              ),
              if (step.isMajor) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.accent.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    'KEY',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.accent,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 3),
          SelectableText(
            '${step.expression}  =  ${step.result}',
            style: const TextStyle(
              fontSize: 11.5,
              fontFamily: 'monospace',
              color: AppColors.textPrimary,
            ),
          ),
          if (step.note != null) ...[
            const SizedBox(height: 2),
            Text(
              step.note!,
              style: const TextStyle(
                fontSize: 10.5,
                fontStyle: FontStyle.italic,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

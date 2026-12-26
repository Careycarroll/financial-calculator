import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/studio_guide_registry.dart';
import '../theme/app_theme.dart';

/// Compact `?` button that opens the structured educational guide dialog (#223).
class StudioGuideButton extends StatelessWidget {
  final StudioGuideContent guide;
  final double size;

  const StudioGuideButton({
    super.key,
    required this.guide,
    this.size = 18,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Guide: ${guide.title}',
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      icon: Icon(Icons.help_outline, size: size, color: AppColors.textSecondary),
      onPressed: () => showStudioGuideDialog(context, guide),
    );
  }
}

/// Opens a reusable M3 dark dialog rendering [StudioGuideContent] (#223).
Future<void> showStudioGuideDialog(
  BuildContext context,
  StudioGuideContent guide,
) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _StudioGuideDialog(guide: guide),
  );
}

class _StudioGuideDialog extends StatefulWidget {
  final StudioGuideContent guide;

  const _StudioGuideDialog({required this.guide});

  @override
  State<_StudioGuideDialog> createState() => _StudioGuideDialogState();
}

class _StudioGuideDialogState extends State<_StudioGuideDialog> {
  bool _copied = false;

  Future<void> _copyMarkdown() async {
    await Clipboard.setData(ClipboardData(text: widget.guide.toMarkdown()));
    if (!mounted) return;
    setState(() => _copied = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.guide;
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: AppColors.border),
      ),
      title: Row(
        children: [
          const Icon(
            Icons.menu_book_outlined,
            size: 18,
            color: AppColors.accent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${g.title} — Guide',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 520),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                g.summary,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textPrimary,
                  height: 1.4,
                ),
              ),
              if (g.howToRead.isNotEmpty) ...[
                _sectionHeading('How to Read It'),
                for (final item in g.howToRead) _bullet(item),
              ],
              if (g.keyMetrics.isNotEmpty) ...[
                _sectionHeading('Key Metrics & Terms'),
                for (final m in g.keyMetrics)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                m.term,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.accent,
                                ),
                              ),
                              if (m.formula != null)
                                Text(
                                  m.formula!,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontFamily: 'RobotoMono',
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            m.meaning,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
              if (g.pitfalls.isNotEmpty) ...[
                _sectionHeading('Common Pitfalls'),
                for (final item in g.pitfalls)
                  _bullet(item, color: AppColors.warning),
              ],
              if (g.limitations != null && g.limitations!.isNotEmpty) ...[
                _sectionHeading('Data & Model Limits'),
                Text(
                  g.limitations!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _copyMarkdown,
          icon: Icon(_copied ? Icons.check : Icons.copy, size: 15),
          label: Text(_copied ? 'Copied Markdown' : 'Copy Markdown'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _sectionHeading(String text) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
            letterSpacing: 0.2,
          ),
        ),
      );

  Widget _bullet(String text, {Color? color}) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '• ',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: color ?? AppColors.accent,
              ),
            ),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      );
}

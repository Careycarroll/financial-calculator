import 'package:material_ui/material_ui.dart';

import '../services/workspace_context.dart';
import '../theme/app_theme.dart';

class WorkspaceAssumptionsBar extends StatelessWidget {
  final ValueChanged<String> onOpenToolId;

  const WorkspaceAssumptionsBar({super.key, required this.onOpenToolId});

  @override
  Widget build(BuildContext context) {
    final ws = WorkspaceContext.instance;
    return ListenableBuilder(
      listenable: ws,
      builder: (context, _) {
        final wf = ws.activeWorkflow;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (wf != null)
                Wrap(
                  spacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${wf.title}:',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.accent,
                      ),
                    ),
                    for (int i = 0; i < wf.steps.length; i++)
                      Tooltip(
                        message: wf.steps[i].why,
                        child: ChoiceChip(
                          label: Text(
                            wf.steps[i].label,
                            style: const TextStyle(fontSize: 10.5),
                          ),
                          selected: i == ws.workflowStepIndex,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          onSelected: (_) {
                            ws.setWorkflowStep(i);
                            onOpenToolId(wf.steps[i].toolId);
                          },
                        ),
                      ),
                    IconButton(
                      tooltip: 'Exit Guided Workflow',
                      icon: const Icon(
                        Icons.close,
                        size: 14,
                        color: AppColors.textSecondary,
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: ws.exitWorkflow,
                    ),
                  ],
                )
              else
                Text(
                  'Workspace · Focus: ${ws.focusTicker} (${ws.activeTickers.length} active)',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _pillButton(
                    context,
                    label: 'Bench: ${ws.benchmarkTicker}',
                    onTap: () => _editBenchmark(context, ws),
                  ),
                  _pillButton(
                    context,
                    label:
                        'Rf: ${(ws.riskFreeRateAnnual * 100).toStringAsFixed(1)}%',
                    onTap: () => _editRf(context, ws),
                  ),
                  DropdownButton<DateWindowPreset>(
                    value: ws.dateWindow,
                    isDense: true,
                    underline: const SizedBox.shrink(),
                    dropdownColor: AppColors.surfaceElevated,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textPrimary,
                    ),
                    items: DateWindowPreset.values
                        .map(
                          (p) => DropdownMenuItem(
                            value: p,
                            child: Text('Window: ${p.label}', style: const TextStyle(fontSize: 11)),
                          ),
                        )
                        .toList(),
                    onChanged: (p) {
                      if (p != null) ws.setDateWindow(p);
                    },
                  ),
                  Tooltip(
                    message: ws.asOfDate == null
                        ? 'Set a global point-in-time cutoff date (YYYY-MM or YYYY-MM-DD)'
                        : 'Point-in-time cutoff active: data after ${ws.asOfDate} is hidden (note: live sources remain retroactively revised)',
                    child: _pillButton(
                      context,
                      label: ws.asOfDate == null
                          ? 'As-Of: Live'
                          : 'PIT: ${ws.asOfDate}',
                      highlighted: ws.asOfDate != null,
                      onTap: () => _editAsOfDate(context, ws),
                    ),
                  ),
                  TextButton(
                    onPressed: ws.resetDefaults,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Reset', style: TextStyle(fontSize: 11)),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _pillButton(
    BuildContext context, {
    required String label,
    required VoidCallback onTap,
    bool highlighted = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: highlighted
              ? AppColors.warning.withValues(alpha: 0.16)
              : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: highlighted
                ? AppColors.warning.withValues(alpha: 0.7)
                : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: highlighted ? AppColors.warning : AppColors.textPrimary,
            fontWeight: highlighted ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Future<void> _editAsOfDate(BuildContext context, WorkspaceContext ws) async {
    final ctrl = TextEditingController(text: ws.asOfDate ?? '');
    String? errorText;
    final res = await showDialog<String?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('Point-in-Time As-Of Date'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Excludes observations strictly after this date across ticker studios to prevent look-ahead leakage. Live DB sources remain retroactively adjusted and surviving-ticker only.',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: 'YYYY-MM or YYYY-MM-DD (blank = Live)',
                    errorText: errorText,
                  ),
                  onSubmitted: (v) {
                    final t = v.trim();
                    if (t.isNotEmpty &&
                        !RegExp(r'^\d{4}-\d{2}(-\d{2})?$').hasMatch(t)) {
                      setDialogState(
                        () => errorText = 'Use YYYY-MM or YYYY-MM-DD.',
                      );
                      return;
                    }
                    Navigator.of(ctx).pop(t);
                  },
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final preset in const [
                      '2020-03',
                      '2021-12',
                      '2022-12',
                      '2023-12',
                      '2024-12',
                    ])
                      ActionChip(
                        label: Text(preset, style: const TextStyle(fontSize: 11)),
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          ctrl.text = preset;
                          setDialogState(() => errorText = null);
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(''),
              child: const Text('Reset to Live'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final t = ctrl.text.trim();
                if (t.isNotEmpty &&
                    !RegExp(r'^\d{4}-\d{2}(-\d{2})?$').hasMatch(t)) {
                  setDialogState(
                    () => errorText = 'Use YYYY-MM or YYYY-MM-DD.',
                  );
                  return;
                }
                Navigator.of(ctx).pop(t);
              },
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (res != null) {
      ws.setAsOfDate(res.isEmpty ? null : res);
    }
  }

  Future<void> _editBenchmark(BuildContext context, WorkspaceContext ws) async {
    final ctrl = TextEditingController(text: ws.benchmarkTicker);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Reference Benchmark'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'e.g. VOO, SPY, QQQ'),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (res != null && res.trim().isNotEmpty) {
      ws.setBenchmarkTicker(res);
    }
  }

  Future<void> _editRf(BuildContext context, WorkspaceContext ws) async {
    final ctrl = TextEditingController(
      text: (ws.riskFreeRateAnnual * 100).toStringAsFixed(2),
    );
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Annual Risk-Free Rate (%)'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(suffixText: '%'),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    final parsed = res != null ? double.tryParse(res.trim()) : null;
    if (parsed != null) {
      ws.setRiskFreeRateAnnual(parsed / 100.0);
    }
  }
}

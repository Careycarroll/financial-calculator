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
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: const BoxDecoration(
            color: AppColors.bg,
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              if (wf != null)
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${wf.title}:',
                      style: const TextStyle(
                        fontSize: 12,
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
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: i == ws.workflowStepIndex,
                          visualDensity: VisualDensity.compact,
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
                        size: 16,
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
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              Wrap(
                spacing: 10,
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
                      fontSize: 12,
                      color: AppColors.textPrimary,
                    ),
                    items: DateWindowPreset.values
                        .map(
                          (p) => DropdownMenuItem(
                            value: p,
                            child: Text('Window: ${p.label}'),
                          ),
                        )
                        .toList(),
                    onChanged: (p) {
                      if (p != null) ws.setDateWindow(p);
                    },
                  ),
                  TextButton(
                    onPressed: ws.resetDefaults,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Reset', style: TextStyle(fontSize: 12)),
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
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AppColors.border),
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.textPrimary),
        ),
      ),
    );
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

import 'package:material_ui/material_ui.dart';

import '../navigation/studio_registry.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';
import '../widgets/alerts_digest_card.dart';
import '../widgets/getting_started_card.dart';
import '../widgets/portfolio_saver_dialog.dart';

class HomeStudiosScreen extends StatefulWidget {
  final List<StudioTool> tools;
  final ValueChanged<StudioTool> onOpenTool;
  final ValueChanged<GuidedWorkflow> onStartWorkflow;
  final VoidCallback? onOpenAiKeysSettings;
  final VoidCallback? onOpenObjectiveBrief;

  const HomeStudiosScreen({
    super.key,
    required this.tools,
    required this.onOpenTool,
    required this.onStartWorkflow,
    this.onOpenAiKeysSettings,
    this.onOpenObjectiveBrief,
  });

  @override
  State<HomeStudiosScreen> createState() => _HomeStudiosScreenState();
}

class _HomeStudiosScreenState extends State<HomeStudiosScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = widget.tools.where((t) {
      if (q.isEmpty) return true;
      return t.title.toLowerCase().contains(q) ||
          t.description.toLowerCase().contains(q) ||
          t.milestone.toLowerCase().contains(q);
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Financial Calculator Studios',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${studioDomains.length}-domain workspace — select any studio below or use the primary rail.',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(
                    width: 280,
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (v) => setState(() => _query = v),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search, size: 18),
                        hintText: 'Search studios (e.g. CAPM, M2)...',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              GettingStartedCard(
                onOpenAiKeysSettings: () {
                  if (widget.onOpenAiKeysSettings != null) {
                    widget.onOpenAiKeysSettings!();
                  } else {
                    WorkspaceContext.instance.requestOpenTool('market-db-setup');
                  }
                },
                onOpenMarketDb: () {
                  final match = widget.tools
                      .where((t) => t.id == 'market-db-setup')
                      .firstOrNull;
                  if (match != null) {
                    widget.onOpenTool(match);
                  } else {
                    WorkspaceContext.instance.requestOpenTool('market-db-setup');
                  }
                },
                onOpenPortfolioPicker: () => showPortfolioManagerDialog(context),
                onOpenObjectiveBrief: () {
                  widget.onOpenObjectiveBrief?.call();
                },
                onOpenStarterStudio: () {
                  final starter = widget.tools
                          .where((t) => t.id == 'portfolio-backtest')
                          .firstOrNull ??
                      widget.tools.firstOrNull;
                  if (starter != null) widget.onOpenTool(starter);
                },
              ),
              AlertsDigestCard(
                onOpenToolId: (toolId) {
                  final match =
                      widget.tools.where((t) => t.id == toolId).firstOrNull;
                  if (match != null) {
                    widget.onOpenTool(match);
                  } else {
                    WorkspaceContext.instance.requestOpenTool(toolId);
                  }
                },
              ),
              const SizedBox(height: 4),
              Text(
                'Guided Workflows (Shared Workspace)',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Start a step-by-step workflow where your tickers, benchmark, and date window carry across every tool.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 14,
                runSpacing: 14,
                children: guidedWorkflows.map((wf) {
                  return SizedBox(
                    width: 420,
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              wf.title,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: AppColors.accent,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              wf.summary,
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: wf.steps
                                  .map(
                                    (s) => Chip(
                                      label: Text(
                                        s.label,
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  )
                                  .toList(),
                            ),
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerRight,
                              child: FilledButton.tonalIcon(
                                onPressed: () => widget.onStartWorkflow(wf),
                                icon: const Icon(Icons.play_arrow, size: 16),
                                label: const Text('Start Workflow'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 24),
              Text(
                'All Studios',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth >= 960
                      ? 3
                      : (constraints.maxWidth >= 600 ? 2 : 1);
                  final itemW = (constraints.maxWidth - (cols - 1) * 14) / cols;

                  return Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: filtered.map((tool) {
                      return SizedBox(
                        width: itemW,
                        child: Card(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => widget.onOpenTool(tool),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Chip(
                                        label: Text(
                                          tool.isReady
                                              ? 'Active'
                                              : tool.milestone,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: tool.isReady
                                                ? AppColors.positive
                                                : AppColors.textSecondary,
                                          ),
                                        ),
                                        backgroundColor: tool.isReady
                                            ? AppColors.positive.withValues(
                                                alpha: 0.16,
                                              )
                                            : AppColors.surfaceElevated,
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      Icon(
                                        Icons.arrow_forward_ios,
                                        size: 14,
                                        color: AppColors.textSecondary,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    tool.title,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    tool.description,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

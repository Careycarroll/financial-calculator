import 'package:material_ui/material_ui.dart';

import '../services/alerts_digest_service.dart';
import '../services/hypothesis_store.dart';
import '../services/portfolio_store.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';

/// Compact opt-in proactive alerts digest banner for `HomeStudiosScreen` (#302).
///
/// Aggregates active `PortfolioDriftMonitor` breaches and due/overdue thesis
/// reviews from `HypothesisStore`, with deep links and mute/snooze toggles
/// persisted in [WorkspaceContext].
class AlertsDigestCard extends StatefulWidget {
  final ValueChanged<String> onOpenToolId;
  final WorkspaceContext? workspace;
  final PortfolioStore? portfolios;
  final HypothesisStore? hypotheses;
  final DateTime? nowOverride;

  const AlertsDigestCard({
    super.key,
    required this.onOpenToolId,
    this.workspace,
    this.portfolios,
    this.hypotheses,
    this.nowOverride,
  });

  @override
  State<AlertsDigestCard> createState() => _AlertsDigestCardState();
}

class _AlertsDigestCardState extends State<AlertsDigestCard> {
  bool _dismissedForSession = false;

  WorkspaceContext get _ws => widget.workspace ?? WorkspaceContext.instance;
  PortfolioStore get _pf => widget.portfolios ?? PortfolioStore.instance;
  HypothesisStore get _hyps => widget.hypotheses ?? HypothesisStore.instance;

  @override
  Widget build(BuildContext context) {
    if (_dismissedForSession) return const SizedBox.shrink();

    return ListenableBuilder(
      listenable: Listenable.merge([_ws, _pf, _hyps]),
      builder: (context, _) {
        final now = widget.nowOverride ?? DateTime.now().toUtc();
        if (!_ws.alertsDigestEnabled) {
          return _buildOptInPrompt();
        }
        if (_ws.isAlertsDigestSnoozed(now: now)) {
          return _buildSnoozedBar(_ws.alertsDigestSnoozedUntil!);
        }
        final summary = AlertsDigestService.build(
          workspace: _ws,
          portfolios: _pf,
          hypotheses: _hyps,
          now: now,
        );
        return _buildDigestCard(summary);
      },
    );
  }

  Widget _buildOptInPrompt() {
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.notifications_none_outlined,
                  size: 18,
                  color: AppColors.accent,
                ),
                SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Proactive Alerts Digest is off. Enable to surface drift breaches and overdue thesis reviews here.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => _ws.setAlertsDigestEnabled(true),
                  icon: const Icon(Icons.notifications_active_outlined, size: 15),
                  label: const Text('Enable Digest', style: TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Dismiss for this session',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _dismissedForSession = true),
                  icon: const Icon(
                    Icons.close,
                    size: 16,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSnoozedBar(DateTime until) {
    final local = until.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final dateStr = '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')} $hh:$mm';
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          children: [
            const Icon(Icons.snooze, size: 16, color: AppColors.textSecondary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Alerts digest snoozed until $dateStr',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            TextButton(
              onPressed: _ws.clearAlertsDigestSnooze,
              child: const Text('Resume', style: TextStyle(fontSize: 12)),
            ),
            TextButton(
              onPressed: () => _ws.setAlertsDigestEnabled(false),
              child: const Text('Mute', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDigestCard(AlertsDigestSummary summary) {
    final borderColor = summary.criticalCount > 0
        ? AppColors.negative
        : (summary.isClean ? AppColors.positive : AppColors.warning);
    final headerIcon = summary.criticalCount > 0
        ? Icons.warning_amber_rounded
        : (summary.isClean
            ? Icons.check_circle_outline
            : Icons.notifications_active_outlined);
    final headerLabel = summary.isClean
        ? 'Alerts Digest — All Clear'
        : 'Alerts Digest (${summary.totalCount} active: '
            '${summary.driftAlertCount} drift, '
            '${summary.dueReviewCount} due review'
            '${summary.dueReviewCount == 1 ? '' : 's'})';

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: borderColor.withValues(alpha: 0.55)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(headerIcon, size: 18, color: borderColor),
                    const SizedBox(width: 8),
                    Text(
                      headerLabel,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: () => _ws.snoozeAlertsDigest(
                        const Duration(hours: 24),
                        now: widget.nowOverride,
                      ),
                      icon: const Icon(Icons.snooze, size: 14),
                      label: const Text('Snooze 24h', style: TextStyle(fontSize: 11.5)),
                    ),
                    TextButton(
                      onPressed: () => _ws.setAlertsDigestEnabled(false),
                      child: const Text('Mute', style: TextStyle(fontSize: 11.5)),
                    ),
                    IconButton(
                      tooltip: 'Dismiss for this session',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => _dismissedForSession = true),
                      icon: const Icon(
                        Icons.close,
                        size: 16,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (summary.isClean)
              Text(
                summary.linkedPortfolioName == null
                    ? 'No overdue thesis reviews. Link a saved portfolio to monitor active allocation drift here.'
                    : 'No drift breaches on "${summary.linkedPortfolioName}" and no overdue thesis reviews.',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              )
            else ...[
              for (final item in summary.items.take(5))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => widget.onOpenToolId(item.targetToolId),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            item.kind == DigestItemKind.portfolioDrift
                                ? Icons.balance_outlined
                                : Icons.event_note_outlined,
                            size: 15,
                            color: item.severity == DigestSeverity.critical
                                ? AppColors.negative
                                : AppColors.warning,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                Text(
                                  item.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.arrow_forward_ios,
                            size: 12,
                            color: AppColors.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (summary.items.length > 5)
                Text(
                  '+${summary.items.length - 5} more item(s) — open Drift Alerts or Hypothesis Journal to review all.',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: () => widget.onOpenToolId('portfolio-drift-alerts'),
                  icon: const Icon(Icons.balance_outlined, size: 14),
                  label: const Text('Drift Alerts', style: TextStyle(fontSize: 11.5)),
                ),
                OutlinedButton.icon(
                  onPressed: () => widget.onOpenToolId('hypothesis-journal'),
                  icon: const Icon(Icons.event_note_outlined, size: 14),
                  label: const Text('Hypothesis Journal', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

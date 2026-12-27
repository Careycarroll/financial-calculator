import '../models/portfolio_drift_monitor.dart';
import '../models/saved_portfolio.dart';
import 'hypothesis_store.dart';
import 'portfolio_store.dart';
import 'workspace_context.dart';

enum DigestItemKind { portfolioDrift, hypothesisReview }

enum DigestSeverity { info, warning, critical }

class AlertsDigestItem {
  final DigestItemKind kind;
  final DigestSeverity severity;
  final String title;
  final String subtitle;
  final String targetToolId;
  final String? referenceId;

  const AlertsDigestItem({
    required this.kind,
    required this.severity,
    required this.title,
    required this.subtitle,
    required this.targetToolId,
    this.referenceId,
  });
}

class AlertsDigestSummary {
  final List<AlertsDigestItem> items;
  final int driftAlertCount;
  final int dueReviewCount;
  final int criticalCount;
  final String? linkedPortfolioName;
  final DateTime evaluatedAt;

  const AlertsDigestSummary({
    required this.items,
    required this.driftAlertCount,
    required this.dueReviewCount,
    required this.criticalCount,
    this.linkedPortfolioName,
    required this.evaluatedAt,
  });

  int get totalCount => items.length;
  bool get isClean => items.isEmpty;
}

/// Pure aggregation service for the proactive launch/Home alerts digest (#302).
///
/// Combines active `PortfolioDriftMonitor` breaches (for the workspace's linked
/// saved portfolio, if any) with due/overdue `HypothesisStore` thesis reviews.
abstract final class AlertsDigestService {
  static AlertsDigestSummary build({
    required WorkspaceContext workspace,
    required PortfolioStore portfolios,
    required HypothesisStore hypotheses,
    DateTime? now,
    DriftThresholds thresholds = const DriftThresholds(),
  }) {
    final ts = now ?? DateTime.now();
    final items = <AlertsDigestItem>[];
    String? linkedName;
    var driftCount = 0;

    // 1. Portfolio drift check against linked saved target (if active).
    final baseId = workspace.basePortfolioId;
    SavedPortfolio? linked;
    if (baseId != null && baseId.isNotEmpty) {
      for (final p in portfolios.portfolios) {
        if (p.id == baseId) {
          linked = p;
          break;
        }
      }
    }
    if (linked != null) {
      linkedName = linked.name;
      final report = PortfolioDriftMonitor.evaluate(
        target: linked,
        currentWeightsPct: workspace.weightsPct,
        portfolioValue: 100000.0,
        thresholds: thresholds,
        logToDiagnostics: false,
      );
      for (final alert in report.alerts) {
        driftCount++;
        items.add(
          AlertsDigestItem(
            kind: DigestItemKind.portfolioDrift,
            severity: switch (alert.severity) {
              DriftSeverity.critical => DigestSeverity.critical,
              DriftSeverity.warning => DigestSeverity.warning,
              DriftSeverity.info => DigestSeverity.info,
            },
            title: alert.ticker != null
                ? '${linked.name} · ${alert.ticker} drift'
                : '${linked.name} · ${alert.category}',
            subtitle: alert.message,
            targetToolId: 'portfolio-drift-alerts',
            referenceId: linked.id,
          ),
        );
      }
    }

    // 2. Due / overdue thesis reviews (oldest due date first).
    final due = hypotheses.dueForReview(now: ts)
      ..sort((a, b) => a.approximateDueDate.compareTo(b.approximateDueDate));
    for (final h in due) {
      final overdueDays = ts.difference(h.approximateDueDate).inDays;
      final tickers = h.affectedTickers.take(4).join(', ');
      final timing = overdueDays <= 0
          ? 'Due today'
          : '${overdueDays}d overdue';
      items.add(
        AlertsDigestItem(
          kind: DigestItemKind.hypothesisReview,
          severity: overdueDays >= 14
              ? DigestSeverity.critical
              : DigestSeverity.warning,
          title: h.eventSummary.trim().isNotEmpty
              ? h.eventSummary.trim()
              : 'Thesis review ($tickers)',
          subtitle: '$timing · $tickers · logged ${h.asOfDate}',
          targetToolId: 'hypothesis-journal',
          referenceId: h.id,
        ),
      );
    }

    // Critical first, then drift/review order.
    items.sort((a, b) => b.severity.index.compareTo(a.severity.index));
    final criticalCount =
        items.where((i) => i.severity == DigestSeverity.critical).length;

    return AlertsDigestSummary(
      items: items,
      driftAlertCount: driftCount,
      dueReviewCount: due.length,
      criticalCount: criticalCount,
      linkedPortfolioName: linkedName,
      evaluatedAt: ts,
    );
  }
}

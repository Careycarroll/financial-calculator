import '../services/diagnostics_log.dart';
import 'saved_portfolio.dart';

enum DriftSeverity { info, warning, critical }

enum RebalanceAccountType { roth, traditional, taxable }

/// Tax settings used to estimate capital-gains drag on SELL trades in taxable
/// accounts (#247). Defaults to Roth (0% tax drag).
class RebalanceTaxConfig {
  final RebalanceAccountType accountType;
  final double federalCapGainsPct; // e.g., 15.0 (LTCG) or 24.0 (STCG)
  final double stateTaxPct; // e.g., 5.0
  final double avgUnrealizedGainPct; // portion of sold dollars that is gain

  const RebalanceTaxConfig({
    this.accountType = RebalanceAccountType.roth,
    this.federalCapGainsPct = 15.0,
    this.stateTaxPct = 5.0,
    this.avgUnrealizedGainPct = 40.0,
  });

  double get combinedRatePct =>
      accountType == RebalanceAccountType.taxable
          ? federalCapGainsPct + stateTaxPct
          : 0.0;

  double estimateSellTaxDrag(double sellDollars) {
    if (accountType != RebalanceAccountType.taxable || sellDollars <= 0) {
      return 0.0;
    }
    final taxableGain =
        sellDollars * (avgUnrealizedGainPct.clamp(0.0, 100.0) / 100.0);
    return taxableGain * (combinedRatePct.clamp(0.0, 100.0) / 100.0);
  }
}

/// Configurable alert thresholds for portfolio drift & regime monitoring (#247).
class DriftThresholds {
  final double maxHoldingDriftPct; // e.g., 5.0 means ±5%
  final double maxDrawdownPct; // negative percent, e.g., -15.0
  final double maxEquityBondCorr; // e.g., 0.50
  final double maxFactorTiltDelta; // e.g., 0.25 beta drift

  const DriftThresholds({
    this.maxHoldingDriftPct = 5.0,
    this.maxDrawdownPct = -15.0,
    this.maxEquityBondCorr = 0.50,
    this.maxFactorTiltDelta = 0.25,
  });
}

/// A single breach raised by [PortfolioDriftMonitor.evaluate].
class DriftAlert {
  final DriftSeverity severity;
  final String category; // allocation | drawdown | correlation | factor_tilt
  final String? ticker;
  final double target;
  final double current;
  final double delta;
  final String message;

  const DriftAlert({
    required this.severity,
    required this.category,
    this.ticker,
    required this.target,
    required this.current,
    required this.delta,
    required this.message,
  });

  Map<String, dynamic> toJson() => {
        'severity': severity.name,
        'category': category,
        if (ticker != null) 'ticker': ticker,
        'target': target,
        'current': current,
        'delta': delta,
        'message': message,
      };
}

/// Recommended trade to restore a holding toward its target allocation.
class RebalanceAction {
  final String ticker;
  final double currentPct;
  final double targetPct;
  final double deltaPct; // target - current
  final double dollarTrade; // positive = buy, negative = sell
  final double estimatedTaxDrag; // non-zero only for SELL in taxable accounts

  const RebalanceAction({
    required this.ticker,
    required this.currentPct,
    required this.targetPct,
    required this.deltaPct,
    required this.dollarTrade,
    this.estimatedTaxDrag = 0.0,
  });

  String get action =>
      dollarTrade.abs() < 1.0 ? 'HOLD' : (dollarTrade > 0 ? 'BUY' : 'SELL');
}

/// Full output returned by [PortfolioDriftMonitor.evaluate].
class DriftMonitorReport {
  final String portfolioName;
  final List<DriftAlert> alerts;
  final List<RebalanceAction> trades;
  final bool buyOnlyMode;
  final RebalanceAccountType accountType;
  final double totalEstimatedTaxDrag;

  const DriftMonitorReport({
    required this.portfolioName,
    required this.alerts,
    required this.trades,
    this.buyOnlyMode = false,
    this.accountType = RebalanceAccountType.roth,
    this.totalEstimatedTaxDrag = 0.0,
  });

  bool get isClean => alerts.isEmpty;
  bool get hasCritical => alerts.any((a) => a.severity == DriftSeverity.critical);

  /// Renders a concise Markdown rebalance memo suitable for sharing.
  String toMarkdown() {
    final buf = StringBuffer();
    buf.writeln('# Drift & Rebalance Report: $portfolioName');
    buf.writeln();
    buf.writeln(
      '**Status:** ${isClean ? 'IN BAND' : '${alerts.length} alert(s)'} · '
      '**Account:** ${accountType.name.toUpperCase()} · '
      '**Mode:** ${buyOnlyMode ? 'Buy-Only (Cash Flow)' : 'Full Buy/Sell'}'
      '${totalEstimatedTaxDrag > 0 ? ' · **Est. Tax Drag:** \$${totalEstimatedTaxDrag.toStringAsFixed(0)}' : ''}',
    );
    buf.writeln();
    buf.writeln('## Alerts');
    buf.writeln();
    if (alerts.isEmpty) {
      buf.writeln('No threshold breaches detected.');
    } else {
      for (final a in alerts) {
        buf.writeln(
          '- **[${a.severity.name.toUpperCase()}]** `${a.category}`: ${a.message}',
        );
      }
    }
    buf.writeln();
    buf.writeln('## Rebalance Trade Ticket');
    buf.writeln();
    buf.writeln('| Ticker | Action | Current % | Target % | Drift % | Trade (\$) | Est. Tax (\$) |');
    buf.writeln('| --- | --- | ---: | ---: | ---: | ---: | ---: |');
    for (final t in trades) {
      buf.writeln(
        '| `${t.ticker}` | ${t.action} | ${t.currentPct.toStringAsFixed(1)}% | '
        '${t.targetPct.toStringAsFixed(1)}% | '
        '${t.deltaPct >= 0 ? '+' : ''}${t.deltaPct.toStringAsFixed(1)}% | '
        '${t.dollarTrade >= 0 ? '+' : '-'}\$${t.dollarTrade.abs().toStringAsFixed(0)} | '
        '\$${t.estimatedTaxDrag.toStringAsFixed(0)} |',
      );
    }
    return buf.toString();
  }
}

/// Pure-Dart monitor evaluating allocation drift, drawdown, correlation regime,
/// and factor tilt against a [SavedPortfolio] target (#247).
abstract final class PortfolioDriftMonitor {
  static DriftMonitorReport evaluate({
    required SavedPortfolio target,
    required Map<String, double> currentWeightsPct,
    required double portfolioValue,
    DriftThresholds thresholds = const DriftThresholds(),
    double? currentDrawdownPct,
    double? equityBondCorrelation,
    double? targetBeta,
    double? currentBeta,
    bool buyOnlyMode = false,
    double newCashContribution = 0.0,
    RebalanceTaxConfig taxConfig = const RebalanceTaxConfig(),
    bool logToDiagnostics = true,
  }) {
    final alerts = <DriftAlert>[];
    final trades = <RebalanceAction>[];

    if (logToDiagnostics && (!portfolioValue.isFinite || portfolioValue < 0)) {
      DiagnosticsLog.instance.log(
        'DRIFT',
        'Invalid portfolioValue ($portfolioValue) for "${target.name}".',
        tag: DiagnosticTag.warn,
      );
    }

    final targetMap = <String, double>{
      for (final h in target.holdings) h.ticker.toUpperCase(): h.weightPct,
    };
    final allTickers = <String>{
      ...targetMap.keys,
      ...currentWeightsPct.keys.map((k) => k.toUpperCase()),
    }.toList()
      ..sort();

    // Allocation drift checks
    for (final ticker in allTickers) {
      final tgt = targetMap[ticker] ?? 0.0;
      final cur = currentWeightsPct[ticker] ?? 0.0;
      final delta = cur - tgt;
      if (delta.abs() > thresholds.maxHoldingDriftPct) {
        final sev = delta.abs() > thresholds.maxHoldingDriftPct * 2
            ? DriftSeverity.critical
            : DriftSeverity.warning;
        alerts.add(
          DriftAlert(
            severity: sev,
            category: 'allocation',
            ticker: ticker,
            target: tgt,
            current: cur,
            delta: delta,
            message:
                '$ticker drifted ${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(1)}% '
                '(current ${cur.toStringAsFixed(1)}% vs target ${tgt.toStringAsFixed(1)}%).',
          ),
        );
      }
    }

    // Drawdown breach
    if (currentDrawdownPct != null &&
        currentDrawdownPct < thresholds.maxDrawdownPct) {
      alerts.add(
        DriftAlert(
          severity: currentDrawdownPct < thresholds.maxDrawdownPct * 1.5
              ? DriftSeverity.critical
              : DriftSeverity.warning,
          category: 'drawdown',
          target: thresholds.maxDrawdownPct,
          current: currentDrawdownPct,
          delta: currentDrawdownPct - thresholds.maxDrawdownPct,
          message:
              'Drawdown ${currentDrawdownPct.toStringAsFixed(1)}% breached floor '
              '${thresholds.maxDrawdownPct.toStringAsFixed(1)}%.',
        ),
      );
    }

    // Correlation regime shift
    if (equityBondCorrelation != null &&
        equityBondCorrelation > thresholds.maxEquityBondCorr) {
      alerts.add(
        DriftAlert(
          severity: DriftSeverity.warning,
          category: 'correlation',
          target: thresholds.maxEquityBondCorr,
          current: equityBondCorrelation,
          delta: equityBondCorrelation - thresholds.maxEquityBondCorr,
          message:
              'Equity/bond correlation ${equityBondCorrelation.toStringAsFixed(2)} '
              'exceeds regime limit ${thresholds.maxEquityBondCorr.toStringAsFixed(2)}.',
        ),
      );
    }

    // Factor tilt drift
    if (targetBeta != null && currentBeta != null) {
      final tiltDelta = currentBeta - targetBeta;
      if (tiltDelta.abs() > thresholds.maxFactorTiltDelta) {
        alerts.add(
          DriftAlert(
            severity: DriftSeverity.info,
            category: 'factor_tilt',
            target: targetBeta,
            current: currentBeta,
            delta: tiltDelta,
            message:
                'Portfolio beta drifted ${tiltDelta >= 0 ? '+' : ''}${tiltDelta.toStringAsFixed(2)} '
                '(${currentBeta.toStringAsFixed(2)} vs target ${targetBeta.toStringAsFixed(2)}).',
          ),
        );
      }
    }

    var totalTaxDrag = 0.0;
    // Compute rebalance trade ticket
    if (buyOnlyMode) {
      final shortfalls = <String, double>{};
      var totalShortfall = 0.0;
      for (final ticker in allTickers) {
        final tgt = targetMap[ticker] ?? 0.0;
        final cur = currentWeightsPct[ticker] ?? 0.0;
        final deficit = tgt - cur;
        if (deficit > 0) {
          shortfalls[ticker] = deficit;
          totalShortfall += deficit;
        }
      }
      final cashToDeploy = newCashContribution > 0 ? newCashContribution : 0.0;
      for (final ticker in allTickers) {
        final tgt = targetMap[ticker] ?? 0.0;
        final cur = currentWeightsPct[ticker] ?? 0.0;
        final deficit = shortfalls[ticker] ?? 0.0;
        final buyAmt = (totalShortfall > 0 && deficit > 0)
            ? cashToDeploy * (deficit / totalShortfall)
            : 0.0;
        trades.add(
          RebalanceAction(
            ticker: ticker,
            currentPct: cur,
            targetPct: tgt,
            deltaPct: tgt - cur,
            dollarTrade: buyAmt,
          ),
        );
      }
    } else {
      for (final ticker in allTickers) {
        final tgt = targetMap[ticker] ?? 0.0;
        final cur = currentWeightsPct[ticker] ?? 0.0;
        final deltaPct = tgt - cur;
        final tradeDollars = portfolioValue * (deltaPct / 100.0);
        final taxDrag = tradeDollars < 0
            ? taxConfig.estimateSellTaxDrag(-tradeDollars)
            : 0.0;
        totalTaxDrag += taxDrag;
        trades.add(
          RebalanceAction(
            ticker: ticker,
            currentPct: cur,
            targetPct: tgt,
            deltaPct: deltaPct,
            dollarTrade: tradeDollars,
            estimatedTaxDrag: taxDrag,
          ),
        );
      }
    }

    return DriftMonitorReport(
      portfolioName: target.name,
      alerts: alerts,
      trades: trades,
      buyOnlyMode: buyOnlyMode,
      accountType: taxConfig.accountType,
      totalEstimatedTaxDrag: totalTaxDrag,
    );
  }
}

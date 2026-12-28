import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../services/ai_provider_config.dart';
import '../services/guided_help_service.dart';
import '../services/market_db_loader_stub.dart'
    if (dart.library.io) '../services/market_db_loader_io.dart'
    as market_db;
import '../services/portfolio_store.dart';
import '../services/run_journal_service.dart';
import '../services/secure_key_store.dart';
import '../theme/app_theme.dart';

/// Dismissible onboarding checklist shown on `HomeStudiosScreen` above
/// Guided Workflows, auto-detecting completion from live local stores.
class GettingStartedCard extends StatefulWidget {
  final VoidCallback onOpenAiKeysSettings;
  final VoidCallback onOpenMarketDb;
  final VoidCallback onOpenPortfolioPicker;
  final VoidCallback onOpenObjectiveBrief;
  final VoidCallback onOpenStarterStudio;

  const GettingStartedCard({
    super.key,
    required this.onOpenAiKeysSettings,
    required this.onOpenMarketDb,
    required this.onOpenPortfolioPicker,
    required this.onOpenObjectiveBrief,
    required this.onOpenStarterStudio,
  });

  @override
  State<GettingStartedCard> createState() => _GettingStartedCardState();
}

class _GettingStartedCardState extends State<GettingStartedCard> {
  bool _hasApiKey = false;
  bool _hasMarketDb = false;

  @override
  void initState() {
    super.initState();
    GuidedHelpService.instance.ensureLoaded();
    PortfolioStore.instance.ensureLoaded();
    RunJournalService.instance.ensureLoaded();
    AiProviderConfig.instance.ensureLoaded();
    _refreshAsyncChecks();
  }

  Future<void> _refreshAsyncChecks() async {
    var hasKey = false;
    var hasDb = false;
    try {
      final fred = await SecureKeyStore.instance.read(SecureKeyStore.fredApiKey);
      if (fred.trim().isNotEmpty) hasKey = true;
      if (!hasKey) {
        final cfg = AiProviderConfig.instance;
        if (cfg.activeProvider.isLocal) {
          hasKey = true;
        } else if (!cfg.isWebDisabled) {
          final aiKey = await cfg.getApiKey(cfg.activeProvider);
          if (aiKey.trim().isNotEmpty) hasKey = true;
        }
      }
    } catch (_) {}
    if (!kIsWeb) {
      try {
        final tickers = await market_db.listMarketDbTickers();
        hasDb = tickers.isNotEmpty;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _hasApiKey = hasKey;
      _hasMarketDb = hasDb;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        GuidedHelpService.instance,
        PortfolioStore.instance,
        RunJournalService.instance,
        AiProviderConfig.instance,
      ]),
      builder: (context, _) {
        final help = GuidedHelpService.instance;
        if (help.dismissed) return const SizedBox.shrink();

        final hasPortfolio = help.portfolioReviewed ||
            PortfolioStore.instance.portfolios
                .any((p) => !p.id.startsWith('starter-'));
        final hasObjective = help.objectiveBriefCopied;
        final hasPinnedRun =
            RunJournalService.instance.entries.any((e) => e.pinned);

        final steps = <({
          String title,
          String subtitle,
          bool done,
          String actionLabel,
          VoidCallback onAction,
          bool optional,
        })>[
          (
            title: '1. Configure API Keys (Optional)',
            subtitle:
                'FRED is free for macro series. An AI key is optional if you use the External AI workflow.',
            done: _hasApiKey || AiProviderConfig.instance.activeProvider.isLocal,
            actionLabel: 'AI & Keys',
            onAction: () {
              widget.onOpenAiKeysSettings();
              _refreshAsyncChecks();
            },
            optional: true,
          ),
          (
            title: '2. Sync Local Market DB',
            subtitle: kIsWeb
                ? 'Bundled dataset active — SQLite sync is desktop/mobile-only.'
                : 'Download daily ticker prices and FRED macro series locally.',
            done: kIsWeb ? true : _hasMarketDb,
            actionLabel: kIsWeb ? 'View Snapshot' : 'Market DB',
            onAction: () {
              widget.onOpenMarketDb();
              _refreshAsyncChecks();
            },
            optional: false,
          ),
          (
            title: '3. Choose or Save a Portfolio',
            subtitle: 'Pick a starter basket or save your own holdings.',
            done: hasPortfolio,
            actionLabel: 'Portfolios',
            onAction: () {
              help.markPortfolioReviewed();
              widget.onOpenPortfolioPicker();
            },
            optional: false,
          ),
          (
            title: '4. Set an Investing Objective (External AI)',
            subtitle:
                'Generate a privacy-gated Master Prompt for any external AI (zero API key required).',
            done: hasObjective,
            actionLabel: 'Objective Brief',
            onAction: widget.onOpenObjectiveBrief,
            optional: false,
          ),
          (
            title: '5. Pin Your First Run',
            subtitle:
                'Save a reproducible runId and audit snapshot in Run Journal.',
            done: hasPinnedRun,
            actionLabel: 'Open Studio',
            onAction: widget.onOpenStarterStudio,
            optional: false,
          ),
        ];

        final doneCount = steps.where((s) => s.done).length;

        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.accent.withValues(alpha: 0.4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.rocket_launch_outlined,
                    size: 18,
                    color: AppColors.accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Getting Started ($doneCount/${steps.length} complete)',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh status',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.refresh, size: 16),
                    onPressed: _refreshAsyncChecks,
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => help.setDismissed(true),
                    child: const Text('Dismiss', style: TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: doneCount / steps.length,
                minHeight: 3,
                borderRadius: BorderRadius.circular(2),
              ),
              const SizedBox(height: 10),
              for (final s in steps)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Icon(
                        s.done
                            ? Icons.check_circle
                            : (s.optional
                                ? Icons.radio_button_unchecked
                                : Icons.circle_outlined),
                        size: 17,
                        color: s.done
                            ? AppColors.positive
                            : AppColors.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.title,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: s.done
                                    ? AppColors.textSecondary
                                    : AppColors.textPrimary,
                                decoration: s.done
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            Text(
                              s.subtitle,
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          minimumSize: const Size(0, 28),
                        ),
                        onPressed: s.onAction,
                        child: Text(
                          s.actionLabel,
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

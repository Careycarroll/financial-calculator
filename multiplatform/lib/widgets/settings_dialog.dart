import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../features/investment_db/data/auto_import_service.dart';
import '../services/ai_chat_service.dart';
import '../services/diagnostics_log.dart';
import '../services/display_settings.dart';
import '../services/guided_help_service.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';
import 'ai_settings_dialog.dart';
import 'cli_setup_panel.dart';
import 'fred_key_panel.dart';
import 'workspace_assumptions_bar.dart';
import 'workspace_backup_dialog.dart';

enum SettingsCategory {
  appearance,
  workspace,
  aiKeys,
  dataSync,
  diagnostics,
}

/// Opens the modern two-pane Settings dialog with categorized sidebar tabs:
/// Appearance, Workspace, AI & Keys, Data & Sync, and Diagnostics (debug).
Future<void> showAppSettingsDialog(
  BuildContext context, {
  required ValueChanged<String> onOpenToolId,
  required VoidCallback onOpenDiagnostics,
  SettingsCategory initialCategory = SettingsCategory.appearance,
  AiChatService? aiChatService,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => AppSettingsDialog(
      onOpenToolId: onOpenToolId,
      onOpenDiagnostics: onOpenDiagnostics,
      initialCategory: initialCategory,
      aiChatService: aiChatService,
    ),
  );
}

class AppSettingsDialog extends StatefulWidget {
  final ValueChanged<String> onOpenToolId;
  final VoidCallback onOpenDiagnostics;
  final SettingsCategory initialCategory;
  final AiChatService? aiChatService;

  const AppSettingsDialog({
    super.key,
    required this.onOpenToolId,
    required this.onOpenDiagnostics,
    this.initialCategory = SettingsCategory.appearance,
    this.aiChatService,
  });

  @override
  State<AppSettingsDialog> createState() => _AppSettingsDialogState();
}

class _AppSettingsDialogState extends State<AppSettingsDialog> {
  static const List<Color> _accentSwatches = [
    Color(0xFFC0505A), // Muted Crimson
    Color(0xFFA85560), // Slate Red
    Color(0xFF9F4A5B), // Burgundy
    Color(0xFFB86B77), // Dusty Rose
    Color(0xFFC86D51), // Terracotta
    Color(0xFFD97757), // Warm Coral
    Color(0xFFF59E0B), // Amber
    Color(0xFFD4A373), // Muted Gold
    Color(0xFF38BDF8), // Sky
    Color(0xFF4F9CF9), // Koyfin Blue
    Color(0xFF7C8CFF), // Linear Indigo
    Color(0xFF2DD4BF), // Teal
    Color(0xFF34D399), // Emerald
    Color(0xFF84A98C), // Sage Green
    Color(0xFFA855F7), // Violet
    Color(0xFF94A3B8), // Steel
  ];

  late SettingsCategory _selected = widget.initialCategory;

  List<({SettingsCategory cat, String label, IconData icon})> get _items => [
        (
          cat: SettingsCategory.appearance,
          label: 'Appearance',
          icon: Icons.palette_outlined,
        ),
        (
          cat: SettingsCategory.workspace,
          label: 'Workspace',
          icon: Icons.dashboard_customize_outlined,
        ),
        (
          cat: SettingsCategory.aiKeys,
          label: 'AI & Keys',
          icon: Icons.smart_toy_outlined,
        ),
        (
          cat: SettingsCategory.dataSync,
          label: 'Data & Sync',
          icon: Icons.sync,
        ),
        if (kDebugMode)
          (
            cat: SettingsCategory.diagnostics,
            label: 'Diagnostics',
            icon: Icons.bug_report_outlined,
          ),
      ];

  @override
  Widget build(BuildContext context) {
    final ds = DisplaySettings.instance;
    final size = MediaQuery.sizeOf(context);
    final dialogW = math.max(0.0, math.min(820.0, size.width - 32));
    final dialogH = math.max(0.0, math.min(600.0, size.height - 48));
    final useSidebar = dialogW >= 620;

    return ListenableBuilder(
      listenable: Listenable.merge([
        ds,
        DiagnosticsLog.instance,
        AutoImportService.instance,
        GuidedHelpService.instance,
        WorkspaceContext.instance,
      ]),
      builder: (context, _) {
        final preset = ds.preset;
        final accent = ds.effectiveAccent;
        final hasErr = kDebugMode && DiagnosticsLog.instance.hasErrors;

        return Dialog(
          backgroundColor: preset.surface,
          insetPadding: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: preset.border, width: 1.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: dialogW,
            height: dialogH,
            child: Column(
              children: [
                // Clean top header bar
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  decoration: BoxDecoration(
                    color: preset.surface,
                    border: Border(bottom: BorderSide(color: preset.border)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.settings_outlined, color: accent, size: 20),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Settings',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Done'),
                      ),
                    ],
                  ),
                ),
                // Main two-pane body (or top chips on compact viewports)
                Expanded(
                  child: useSidebar
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              width: 190,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: preset.bg.withValues(alpha: 0.45),
                                border: Border(
                                  right: BorderSide(color: preset.border),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (final item in _items)
                                    _navItem(
                                      item.cat,
                                      item.label,
                                      item.icon,
                                      accent: accent,
                                      showErrorBadge: item.cat ==
                                              SettingsCategory.diagnostics &&
                                          hasErr,
                                    ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: _buildCategoryBody(
                                context,
                                ds: ds,
                                accent: accent,
                                hasErr: hasErr,
                              ),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  for (final item in _items)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: ChoiceChip(
                                        avatar: Icon(item.icon, size: 15),
                                        label: Text(item.label),
                                        selected: _selected == item.cat,
                                        onSelected: (_) => setState(
                                          () => _selected = item.cat,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Divider(height: 1, color: preset.border),
                            Expanded(
                              child: _buildCategoryBody(
                                context,
                                ds: ds,
                                accent: accent,
                                hasErr: hasErr,
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _navItem(
    SettingsCategory cat,
    String label,
    IconData icon, {
    required Color accent,
    bool showErrorBadge = false,
  }) {
    final selected = _selected == cat;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? accent.withValues(alpha: 0.14) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _selected = cat),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                Badge(
                  isLabelVisible: showErrorBadge,
                  backgroundColor: AppColors.negative,
                  child: Icon(
                    icon,
                    size: 18,
                    color: selected
                        ? accent
                        : (showErrorBadge
                            ? AppColors.negative
                            : AppColors.textSecondary),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight:
                          selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? accent : AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    String? subtitle,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: AppColors.bg.withValues(alpha: 0.45),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: AppColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style:
                    const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              child,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryBody(
    BuildContext context, {
    required DisplaySettings ds,
    required Color accent,
    required bool hasErr,
  }) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: switch (_selected) {
        SettingsCategory.appearance => _buildAppearanceTab(ds, accent),
        SettingsCategory.workspace => _buildWorkspaceTab(context, ds, accent),
        SettingsCategory.aiKeys => _buildAiKeysTab(context),
        SettingsCategory.dataSync => _buildDataSyncTab(context),
        SettingsCategory.diagnostics => _buildDiagnosticsTab(context, hasErr),
      },
    );
  }

  Widget _buildAppearanceTab(DisplaySettings ds, Color accent) {
    final pct = (ds.textScale * 100).round();
    final currentPreset = ds.preset;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionCard(
          title: 'Theme Mode',
          subtitle: 'Follow system appearance or force dark/light mode.',
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                value: 'system',
                label: Text('System'),
                icon: Icon(Icons.brightness_auto, size: 15),
              ),
              ButtonSegment(
                value: 'dark',
                label: Text('Dark'),
                icon: Icon(Icons.dark_mode_outlined, size: 15),
              ),
              ButtonSegment(
                value: 'light',
                label: Text('Light'),
                icon: Icon(Icons.light_mode_outlined, size: 15),
              ),
            ],
            selected: {ds.themeModeName},
            onSelectionChanged: (s) => ds.setThemeModeName(s.first),
          ),
        ),
        _sectionCard(
          title: 'Color Pattern',
          subtitle: 'Pick a curated surface, ink, and chart palette.',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in AppThemePreset.all)
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => ds.setPreset(p.id),
                  child: Container(
                    width: 168,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.bg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: currentPreset.id == p.id ? p.accent : p.border,
                        width: currentPreset.id == p.id ? 2 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _colorDot(p.surface, 10),
                            const SizedBox(width: 4),
                            _colorDot(p.accent, 10),
                            const SizedBox(width: 4),
                            _colorDot(p.positive, 10),
                            const Spacer(),
                            if (currentPreset.id == p.id)
                              Icon(Icons.check_circle,
                                  size: 14, color: p.accent),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          p.name,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: p.isLight
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFF8FAFC),
                          ),
                        ),
                        Text(
                          p.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            color: p.isLight
                                ? const Color(0xFF475569)
                                : const Color(0xFF94A3B8),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        _sectionCard(
          title: 'Accent Color',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in _accentSwatches)
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => ds.setCustomAccent(c),
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: accent.toARGB32() == c.toARGB32()
                                ? AppColors.textPrimary
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (ds.customAccent != null) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () => ds.setCustomAccent(null),
                  icon: const Icon(Icons.restart_alt, size: 15),
                  label: const Text('Reset to preset accent'),
                ),
              ],
            ],
          ),
        ),
        _sectionCard(
          title: 'Readability',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Day Default (100%)'),
                    selected:
                        !ds.highContrast && (ds.textScale - 1.0).abs() < 0.01,
                    onSelected: (_) => ds.resetToDayDefault(),
                  ),
                  ChoiceChip(
                    avatar: const Icon(Icons.nightlight_round, size: 15),
                    label: const Text('Night Comfort (125%)'),
                    selected: ds.isNightComfort,
                    onSelected: (_) => ds.applyNightComfort(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Text Size',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '$pct%',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                ],
              ),
              Slider(
                value: ds.textScale,
                min: 0.90,
                max: 1.50,
                divisions: 12,
                label: '$pct%',
                onChanged: ds.setTextScale,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'High-Contrast Text & Borders',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Brightens secondary labels and card outlines for dark rooms.',
                  style: TextStyle(fontSize: 11),
                ),
                value: ds.highContrast,
                onChanged: ds.setHighContrast,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWorkspaceTab(
    BuildContext context,
    DisplaySettings ds,
    Color accent,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionCard(
          title: 'Global Workspace Assumptions',
          subtitle: 'Shared ticker basket, benchmark, risk-free rate, and as-of cutoff.',
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: WorkspaceAssumptionsBar(
              onOpenToolId: (id) {
                Navigator.of(context).pop();
                widget.onOpenToolId(id);
              },
            ),
          ),
        ),
        _sectionCard(
          title: 'Dashboard Grid Resolution',
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Columns',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '${ds.gridColumns}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                ],
              ),
              Slider(
                value: ds.gridColumns.toDouble(),
                min: 6,
                max: 48,
                divisions: 14,
                label: '${ds.gridColumns}',
                onChanged: (v) => ds.setGridColumns(v.round()),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Row Height',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '${ds.gridRowHeight.round()} px',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                ],
              ),
              Slider(
                value: ds.gridRowHeight,
                min: 16,
                max: 64,
                divisions: 12,
                label: '${ds.gridRowHeight.round()} px',
                onChanged: ds.setGridRowHeight,
              ),
            ],
          ),
        ),
        _sectionCard(
          title: 'Alerts & Backup',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  'Show Getting Started Card on Home',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Checklist for API keys, Market DB sync, portfolio, objective brief, and pinned runs.',
                  style: TextStyle(fontSize: 11),
                ),
                value: !GuidedHelpService.instance.dismissed,
                onChanged: (v) => GuidedHelpService.instance.setDismissed(!v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  'Show Alerts Digest on Home',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Surfaces linked portfolio drift breaches and due/overdue thesis reviews.',
                  style: TextStyle(fontSize: 11),
                ),
                value: WorkspaceContext.instance.alertsDigestEnabled,
                onChanged: WorkspaceContext.instance.setAlertsDigestEnabled,
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.backup_outlined, size: 16),
                label: const Text('Export / Restore Backup'),
                onPressed: () {
                  Navigator.of(context).pop();
                  showWorkspaceBackupDialog(context);
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAiKeysTab(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionCard(
          title: 'AI Assistant (BYOK)',
          subtitle: 'Configure Gemini, OpenAI/GPT, Claude, or local Ollama.',
          child: AiSettingsPanel(chatService: widget.aiChatService),
        ),
        _sectionCard(
          title: 'FRED Market Data API Key',
          subtitle:
              'Stored strictly in OS Keychain / Keystore (no .env fallback). Shared with Market DB Setup.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FredKeyPanel(),
              const SizedBox(height: 8),
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.storage_outlined, size: 15),
                label: const Text('Open Market DB Setup'),
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onOpenToolId('market-db-setup');
                },
              ),
            ],
          ),
        ),
        _sectionCard(
          title: 'Headless CLI & MCP',
          subtitle:
              'Run all 29 deterministic engines or attach a local MCP server without needing Flutter or a repo clone.',
          child: const CliSetupPanel(),
        ),
      ],
    );
  }

  Widget _buildDataSyncTab(BuildContext context) {
    final svc = AutoImportService.instance;
    final lastAt = svc.lastUpdatedAt;
    final tsLabel = lastAt == null
        ? 'Never synced'
        : 'Last updated: ${lastAt.replaceFirst('T', ' ').split('.').first} UTC';
    final statusLine = svc.progress != null && svc.isSyncing
        ? 'Syncing ${svc.progress!.yahooDone}/${svc.progress!.yahooTotal} (${svc.progress!.skipped} skipped)'
        : (svc.lastStatus.isNotEmpty ? svc.lastStatus : tsLabel);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionCard(
          title: 'Background Auto-Import',
          subtitle: 'Automatically refresh Yahoo Finance and FRED data on launch.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  'Auto-import ticker & Fed data on startup',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Fast-skips recently synced data and runs in the background.',
                  style: TextStyle(fontSize: 11),
                ),
                value: svc.enabled,
                onChanged: svc.setEnabled,
              ),
              const SizedBox(height: 6),
              Text(
                statusLine,
                style: TextStyle(
                  fontSize: 12,
                  color: svc.lastError != null
                      ? AppColors.negative
                      : AppColors.textSecondary,
                ),
              ),
              if (svc.lastStatus.isNotEmpty)
                Text(
                  tsLabel,
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  FilledButton.tonalIcon(
                    icon: Icon(
                      svc.isSyncing
                          ? Icons.stop_circle_outlined
                          : Icons.sync,
                      size: 16,
                    ),
                    label: Text(svc.isSyncing ? 'Stop Sync' : 'Refresh Now'),
                    onPressed: svc.isSyncing
                        ? svc.cancel
                        : () => svc.runNow(skipRecent: false),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.storage_outlined, size: 16),
                    label: const Text('Open Market DB Setup'),
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onOpenToolId('market-db-setup');
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDiagnosticsTab(BuildContext context, bool hasErr) {
    final count = DiagnosticsLog.instance.entries.length;
    return _sectionCard(
      title: 'Debug Diagnostics',
      subtitle: 'Inspect runtime logs, recoverable warnings, and uncaught errors.',
      child: Row(
        children: [
          Badge(
            isLabelVisible: hasErr,
            backgroundColor: AppColors.negative,
            child: Icon(
              Icons.bug_report_outlined,
              color: hasErr ? AppColors.negative : AppColors.textSecondary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '$count recorded log entr${count == 1 ? 'y' : 'ies'}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          FilledButton.tonal(
            onPressed: () {
              Navigator.of(context).pop();
              widget.onOpenDiagnostics();
            },
            child: const Text('Open Log Viewer'),
          ),
        ],
      ),
    );
  }

  Widget _colorDot(Color color, double size) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.hairline, width: 0.75),
        ),
      );
}

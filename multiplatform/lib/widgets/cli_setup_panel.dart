import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/cli_locator_service.dart';
import '../theme/app_theme.dart';

/// Displays bundled `financial_calc_cli` status, path, PATH install command,
/// and ready-to-paste `mcpServers` JSON inside `Settings -> AI & Keys`.
class CliSetupPanel extends StatefulWidget {
  final CliInstallInfo? initialInfo;

  const CliSetupPanel({super.key, this.initialInfo});

  @override
  State<CliSetupPanel> createState() => _CliSetupPanelState();
}

class _CliSetupPanelState extends State<CliSetupPanel> {
  CliInstallInfo? _info;
  String _feedback = '';

  @override
  void initState() {
    super.initState();
    if (widget.initialInfo != null) {
      _info = widget.initialInfo;
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    final info = await locateBundledCli();
    if (!mounted) return;
    setState(() => _info = info);
  }

  Future<void> _copy(String label, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _feedback = 'Copied $label to clipboard.');
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    if (info == null) {
      return Text(
        'Checking CLI availability…',
        style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
      );
    }

    final (badgeLabel, badgeColor) = switch (info.status) {
      CliInstallStatus.bundled => ('Bundled CLI Ready', AppColors.positive),
      CliInstallStatus.devBuild => ('Dev Build', AppColors.warning),
      CliInstallStatus.notFound => ('Not Bundled', AppColors.textSecondary),
      CliInstallStatus.webUnsupported =>
        ('Desktop Only', AppColors.textSecondary),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: badgeColor.withValues(alpha: 0.45)),
              ),
              child: Text(
                badgeLabel,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: badgeColor,
                ),
              ),
            ),
            if (widget.initialInfo == null)
              IconButton(
                tooltip: 'Refresh CLI status',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                icon: const Icon(Icons.refresh, size: 15),
                onPressed: _load,
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (info.status == CliInstallStatus.webUnsupported)
          Text(
            'The bundled headless CLI and stdio MCP server are included in desktop builds (macOS, Windows, Linux).',
            style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
          )
        else if (info.executablePath == null)
          Text(
            'No bundled or dev CLI binary detected. Build it with `dart build cli -t bin/financial_calc_cli.dart` or install a desktop release package.',
            style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
          )
        else ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.bg.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppColors.border),
            ),
            child: SelectableText(
              info.executablePath!,
              style: TextStyle(
                fontSize: 11,
                fontFamily: 'monospace',
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => _copy('CLI path', info.executablePath!),
                icon: const Icon(Icons.copy, size: 14),
                label: const Text('Copy Path', style: TextStyle(fontSize: 11.5)),
              ),
              if (info.installCommand.isNotEmpty)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () =>
                      _copy('PATH install command', info.installCommand),
                  icon: const Icon(Icons.terminal, size: 14),
                  label: const Text(
                    'Copy Terminal Install Command',
                    style: TextStyle(fontSize: 11.5),
                  ),
                ),
              if (info.mcpConfigJson.isNotEmpty)
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () =>
                      _copy('MCP config JSON', info.mcpConfigJson),
                  icon: const Icon(Icons.hub_outlined, size: 14),
                  label: const Text(
                    'Copy MCP Config',
                    style: TextStyle(fontSize: 11.5),
                  ),
                ),
            ],
          ),
        ],
        if (_feedback.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            _feedback,
            style: TextStyle(fontSize: 11, color: AppColors.positive),
          ),
        ],
      ],
    );
  }
}

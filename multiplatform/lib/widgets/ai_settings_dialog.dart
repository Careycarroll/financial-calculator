import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/ai_chat_service.dart';
import '../services/ai_provider_config.dart';
import '../services/ai_usage_tracker.dart';
import '../models/ai_tool_models.dart';
import '../theme/app_theme.dart';

/// Opens the BYOK AI Provider Settings dialog (#319).
/// Stores API keys strictly in `#288` OS Keychain / Keystore (disabled on Web).
Future<void> showAiSettingsDialog(
  BuildContext context, {
  AiChatService? chatService,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => AiSettingsDialog(chatService: chatService),
  );
}

class AiSettingsDialog extends StatelessWidget {
  final AiChatService? chatService;

  const AiSettingsDialog({super.key, this.chatService});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('AI Assistant Settings (BYOK)'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: AiSettingsPanel(chatService: chatService),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

/// Reusable BYOK AI settings panel shared between [AiSettingsDialog] and the
/// `AI & Keys` tab of `SettingsDialog`.
class AiSettingsPanel extends StatefulWidget {
  final AiChatService? chatService;

  const AiSettingsPanel({super.key, this.chatService});

  @override
  State<AiSettingsPanel> createState() => _AiSettingsPanelState();
}

class _AiSettingsPanelState extends State<AiSettingsPanel> {
  late final AiChatService _chatService = widget.chatService ?? AiChatService();
  final TextEditingController _modelCtrl = TextEditingController();
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _keyCtrl = TextEditingController();
  final TextEditingController _reqWarnCtrl = TextEditingController();
  final TextEditingController _tokWarnCtrl = TextEditingController();
  final TextEditingController _maxOutCtrl = TextEditingController();
  final TextEditingController _maxHistCtrl = TextEditingController();
  final TextEditingController _maxRoundsCtrl = TextEditingController();

  AiProvider _provider = AiProvider.gemini;
  AiToolMode _toolMode = AiToolMode.nativeTools;
  bool _obscureKey = true;
  bool _testing = false;
  bool _fetchingModels = false;
  final Map<AiProvider, List<String>> _fetchedModelsByProvider = {};
  String _status = '';
  bool _statusIsError = false;

  AiProviderConfig get _config => AiProviderConfig.instance;
  AiUsageTracker get _usage => AiUsageTracker.instance;

  @override
  void initState() {
    super.initState();
    _initFromConfig();
  }

  Future<void> _initFromConfig() async {
    await _config.ensureLoaded();
    await _usage.ensureLoaded();
    if (!mounted) return;
    _provider = _config.activeProvider;
    final s = _config.settings;
    _reqWarnCtrl.text = s.dailyRequestWarnLimit?.toString() ?? '';
    _tokWarnCtrl.text = s.dailyTokenWarnLimit?.toString() ?? '';
    _maxOutCtrl.text = s.maxOutputTokens.toString();
    _maxHistCtrl.text = s.maxHistoryMessages.toString();
    _maxRoundsCtrl.text = s.maxToolRounds.toString();
    _toolMode = s.toolMode;
    await _loadFieldsForProvider(_provider);
  }

  Future<void> _loadFieldsForProvider(AiProvider p) async {
    final s = _config.settings;
    final key = _config.isWebDisabled ? '' : await _config.getApiKey(p);
    if (!mounted) return;
    setState(() {
      _provider = p;
      _modelCtrl.text = s.modelFor(p);
      _urlCtrl.text = s.baseUrlFor(p);
      _keyCtrl.text = key;
      _status = '';
      _statusIsError = false;
    });
  }

  @override
  void dispose() {
    _modelCtrl.dispose();
    _urlCtrl.dispose();
    _keyCtrl.dispose();
    _reqWarnCtrl.dispose();
    _tokWarnCtrl.dispose();
    _maxOutCtrl.dispose();
    _maxHistCtrl.dispose();
    _maxRoundsCtrl.dispose();
    super.dispose();
  }

  int? _parseOptionalPosInt(String raw) {
    final v = int.tryParse(raw.trim());
    return (v != null && v > 0) ? v : null;
  }

  Future<void> _save() async {
    final webDisabled = _config.isWebDisabled;
    try {
      await _config.updateSettings(
        activeProvider: _provider,
        model: _modelCtrl.text,
        baseUrl: _provider.supportsCustomBaseUrl ? _urlCtrl.text : null,
        dailyRequestWarnLimit: _parseOptionalPosInt(_reqWarnCtrl.text),
        updateDailyRequestWarnLimit: true,
        dailyTokenWarnLimit: _parseOptionalPosInt(_tokWarnCtrl.text),
        updateDailyTokenWarnLimit: true,
        maxOutputTokens: _parseOptionalPosInt(_maxOutCtrl.text),
        maxHistoryMessages: _parseOptionalPosInt(_maxHistCtrl.text),
        toolMode: _toolMode,
        maxToolRounds: _parseOptionalPosInt(_maxRoundsCtrl.text),
      );
      if (_provider.requiresApiKey && !webDisabled) {
        await _config.setApiKey(_provider, _keyCtrl.text);
      }
      if (!mounted) return;
      final saved = _config.settings;
      _reqWarnCtrl.text = saved.dailyRequestWarnLimit?.toString() ?? '';
      _tokWarnCtrl.text = saved.dailyTokenWarnLimit?.toString() ?? '';
      _maxOutCtrl.text = saved.maxOutputTokens.toString();
      _maxHistCtrl.text = saved.maxHistoryMessages.toString();
      _maxRoundsCtrl.text = saved.maxToolRounds.toString();
      _toolMode = saved.toolMode;
      setState(() {
        _status = _provider.isLocal
            ? 'Saved local Ollama settings (no API key required).'
            : (webDisabled
                ? 'Saved model preference (API keys are disabled on Web).'
                : 'Saved provider settings & key to OS Keychain / Keystore.');
        _statusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = AiChatService.sanitizeSecret(
          'Save failed: $e',
          _keyCtrl.text,
        );
        _statusIsError = true;
      });
    }
  }

  Future<void> _clearKey() async {
    await _config.clearApiKey(_provider);
    if (!mounted) return;
    _keyCtrl.clear();
    setState(() {
      _status = 'Cleared ${_provider.shortLabel} API key from OS Keychain.';
      _statusIsError = false;
    });
  }

  Future<void> _fetchModels() async {
    setState(() {
      _fetchingModels = true;
      _status = 'Fetching available models…';
      _statusIsError = false;
    });
    try {
      final models = await _chatService.listModels(
        provider: _provider,
        baseUrl: _provider.supportsCustomBaseUrl
            ? _urlCtrl.text
            : _provider.defaultBaseUrl,
        apiKey: _keyCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _fetchedModelsByProvider[_provider] = models;
        _fetchingModels = false;
        _status = models.isEmpty
            ? 'Provider returned no matching models.'
            : 'Loaded ${models.length} model(s) for ${_provider.shortLabel}.';
        _statusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _fetchingModels = false;
        _status = AiChatService.formatError(e, _keyCtrl.text);
        _statusIsError = true;
      });
    }
  }

  Future<void> _openUsageDashboard(String url) async {
    try {
      final ok = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (ok) return;
    } catch (_) {
      // Fall back to clipboard copy.
    }
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        duration: Duration(seconds: 2),
        content: Text('Copied provider usage dashboard URL to clipboard.'),
      ),
    );
  }

  Future<void> _testConnection() async {
    setState(() {
      _testing = true;
      _status = 'Testing connection…';
      _statusIsError = false;
    });
    try {
      final res = await _chatService.sendMessage(
        provider: _provider,
        model: _modelCtrl.text,
        baseUrl: _provider.supportsCustomBaseUrl
            ? _urlCtrl.text
            : _provider.defaultBaseUrl,
        apiKey: _keyCtrl.text,
        history: const [],
        userMessage: 'Reply with the single word: OK',
        groundWithCalculators: false,
        maxTokens: 16,
      );
      _usage.recordSuccess(
        provider: _provider,
        usage: res.usage,
        estimatedTokens: res.estimatedPromptTokens,
        rateLimit: res.rateLimit,
      );
      if (!mounted) return;
      setState(() {
        _testing = false;
        _status = 'Connected! Reply: "${res.reply.trim()}"';
        _statusIsError = false;
      });
    } on AiRateLimitException catch (e) {
      _usage.recordRateLimit(e);
      if (!mounted) return;
      setState(() {
        _testing = false;
        _status = AiChatService.sanitizeSecret(e.message, _keyCtrl.text);
        _statusIsError = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _status = AiChatService.formatError(e, _keyCtrl.text);
        _statusIsError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final webDisabled = _config.isWebDisabled;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          webDisabled
              ? 'API keys and direct cloud AI calls are disabled on Web builds for security. Use desktop/mobile or Copy AI Prompt.'
              : 'Bring your own API key (stored strictly in OS Keychain / Keystore, excluded from backups) or use local Ollama with no key.',
          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<AiProvider>(
          initialValue: _provider,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'AI Provider',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: [
            for (final p in AiProvider.values)
              DropdownMenuItem(value: p, child: Text(p.label)),
          ],
          onChanged: (p) {
            if (p != null) _loadFieldsForProvider(p);
          },
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _modelCtrl,
          decoration: InputDecoration(
            labelText: 'Model Name',
            hintText: _provider.defaultModel,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (_) => setState(() {}),
        ),
        if ((_fetchedModelsByProvider[_provider] ?? const []).isNotEmpty) ...[
          const SizedBox(height: 8),
          () {
            final list = _fetchedModelsByProvider[_provider]!;
            final current = _modelCtrl.text.trim();
            final inList = list.contains(current);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  key: ValueKey('models_${_provider.name}_${list.length}'),
                  initialValue: inList ? current : null,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Available Models (${list.length})',
                    hintText: 'Choose a model',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final m in list)
                      DropdownMenuItem(
                        value: m,
                        child: Text(m, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _modelCtrl.text = v);
                    }
                  },
                ),
                if (current.isNotEmpty && !inList)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Current model not listed by provider — select one above or keep custom ID.',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.warning,
                      ),
                    ),
                  ),
              ],
            );
          }(),
        ],
        if (_provider.supportsCustomBaseUrl) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _urlCtrl,
            decoration: InputDecoration(
              labelText: 'Base URL',
              hintText: _provider.defaultBaseUrl,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ],
        if (_provider.requiresApiKey) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _keyCtrl,
            enabled: !webDisabled,
            obscureText: _obscureKey,
            decoration: InputDecoration(
              labelText: '${_provider.shortLabel} API Key',
              hintText: webDisabled
                  ? 'Disabled on Web'
                  : 'Stored in OS Keychain / Keystore',
              border: const OutlineInputBorder(),
              isDense: true,
              suffixIcon: IconButton(
                icon: Icon(
                  _obscureKey
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
                onPressed: webDisabled
                    ? null
                    : () => setState(() => _obscureKey = !_obscureKey),
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            FilledButton(onPressed: _save, child: const Text('Save')),
            if (_provider.requiresApiKey && !webDisabled)
              TextButton(
                onPressed: _clearKey,
                child: const Text('Clear Key'),
              ),
            OutlinedButton.icon(
              onPressed: (_fetchingModels ||
                      (webDisabled && _provider.requiresApiKey))
                  ? null
                  : _fetchModels,
              icon: _fetchingModels
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh, size: 16),
              label: const Text('Fetch Models'),
            ),
            OutlinedButton.icon(
              onPressed: (_testing || (webDisabled && _provider.requiresApiKey))
                  ? null
                  : _testConnection,
              icon: _testing
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.network_check, size: 16),
              label: const Text('Test Connection'),
            ),
          ],
        ),
        if (_status.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            _status,
            style: TextStyle(
              fontSize: 12,
              color:
                  _statusIsError ? AppColors.negative : AppColors.positive,
            ),
          ),
        ],
        const SizedBox(height: 16),
        Divider(height: 1, color: AppColors.border),
        const SizedBox(height: 12),
        ListenableBuilder(
          listenable: _usage,
          builder: (context, _) {
            final daily = _usage.usageFor(_provider);
            final dashboardUrl = _provider.usageDashboardUrl;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Usage & Guardrails (${_provider.shortLabel})',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _provider.isLocal
                      ? 'Local Ollama runs offline with no API quota. Token counts are tracked locally for reference.'
                      : 'Free-tier cloud keys have strict per-minute and daily limits. Counters below stay on this device (zero prompts stored).',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Today: ${daily.requests} req · '
                      '${AiChatService.formatTokenCount(daily.totalTokens)} tok'
                      '${daily.rateLimits > 0 ? ' · ${daily.rateLimits} 429' : ''}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: daily.quotaExhausted
                            ? AppColors.negative
                            : AppColors.textPrimary,
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: () => _usage.resetToday(_provider),
                      child: const Text(
                        'Reset Today',
                        style: TextStyle(fontSize: 11),
                      ),
                    ),
                    if (dashboardUrl != null)
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        onPressed: () => _openUsageDashboard(dashboardUrl),
                        icon: const Icon(Icons.open_in_new, size: 13),
                        label: const Text(
                          'Usage Dashboard',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SizedBox(
                      width: 150,
                      child: TextField(
                        controller: _reqWarnCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Daily Req Warn',
                          hintText: 'Off',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 150,
                      child: TextField(
                        controller: _tokWarnCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Daily Tok Warn',
                          hintText: 'Off',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 150,
                      child: TextField(
                        controller: _maxOutCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Max Output Tok',
                          hintText: '900',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 150,
                      child: TextField(
                        controller: _maxHistCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Max History Msgs',
                          hintText: '12',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 150,
                      child: TextField(
                        controller: _maxRoundsCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Max Tool Rounds',
                          hintText: '4',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text(
                  'Tool Calling Mode',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                SegmentedButton<AiToolMode>(
                  showSelectedIcon: false,
                  segments: [
                    for (final m in AiToolMode.values)
                      ButtonSegment(value: m, label: Text(m.label)),
                  ],
                  selected: {_toolMode},
                  onSelectionChanged: (s) =>
                      setState(() => _toolMode = s.first),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_toolMode.description}. Switch to Fast when conserving free-tier daily requests.',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

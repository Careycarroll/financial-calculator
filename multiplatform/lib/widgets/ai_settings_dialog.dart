import 'package:material_ui/material_ui.dart';

import '../services/ai_chat_service.dart';
import '../services/ai_provider_config.dart';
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

class AiSettingsDialog extends StatefulWidget {
  final AiChatService? chatService;

  const AiSettingsDialog({super.key, this.chatService});

  @override
  State<AiSettingsDialog> createState() => _AiSettingsDialogState();
}

class _AiSettingsDialogState extends State<AiSettingsDialog> {
  late final AiChatService _chatService = widget.chatService ?? AiChatService();
  final TextEditingController _modelCtrl = TextEditingController();
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _keyCtrl = TextEditingController();

  AiProvider _provider = AiProvider.gemini;
  bool _obscureKey = true;
  bool _testing = false;
  bool _fetchingModels = false;
  final Map<AiProvider, List<String>> _fetchedModelsByProvider = {};
  String _status = '';
  bool _statusIsError = false;

  AiProviderConfig get _config => AiProviderConfig.instance;

  @override
  void initState() {
    super.initState();
    _initFromConfig();
  }

  Future<void> _initFromConfig() async {
    await _config.ensureLoaded();
    if (!mounted) return;
    _provider = _config.activeProvider;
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
    super.dispose();
  }

  Future<void> _save() async {
    final webDisabled = _config.isWebDisabled;
    try {
      await _config.updateSettings(
        activeProvider: _provider,
        model: _modelCtrl.text,
        baseUrl: _provider.supportsCustomBaseUrl ? _urlCtrl.text : null,
      );
      if (_provider.requiresApiKey && !webDisabled) {
        await _config.setApiKey(_provider, _keyCtrl.text);
      }
      if (!mounted) return;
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
        _status = AiChatService.sanitizeSecret('$e', _keyCtrl.text);
        _statusIsError = true;
      });
    }
  }

  Future<void> _testConnection() async {
    setState(() {
      _testing = true;
      _status = 'Testing connection…';
      _statusIsError = false;
    });
    try {
      final reply = await _chatService.testConnection(
        provider: _provider,
        model: _modelCtrl.text,
        baseUrl: _provider.supportsCustomBaseUrl
            ? _urlCtrl.text
            : _provider.defaultBaseUrl,
        apiKey: _keyCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _testing = false;
        _status = 'Connected! Reply: "$reply"';
        _statusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _status = AiChatService.sanitizeSecret('$e', _keyCtrl.text);
        _statusIsError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final webDisabled = _config.isWebDisabled;

    return AlertDialog(
      title: const Text('AI Assistant Settings (BYOK)'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                webDisabled
                    ? 'API keys and direct cloud AI calls are disabled on Web builds for security (#288). Use desktop/mobile or Copy AI Prompt.'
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
                    color: _statusIsError
                        ? AppColors.negative
                        : AppColors.positive,
                  ),
                ),
              ],
            ],
          ),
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

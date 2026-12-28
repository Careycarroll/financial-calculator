import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../features/investment_db/data/api_keys.dart';
import '../services/ai_chat_service.dart';
import '../services/secure_key_store.dart';
import '../theme/app_theme.dart';

/// Shared FRED API key editor (#320) backing both `Settings -> AI & Keys`
/// and `Market DB Setup -> Step 3`.
///
/// Strictly enforces `#288`: OS Keychain / Keystore only (no `.env` fallback)
/// and completely disabled on Web builds (`kIsWeb` or unsupported backend).
class FredKeyPanel extends StatefulWidget {
  final VoidCallback? onChanged;

  const FredKeyPanel({super.key, this.onChanged});

  @override
  State<FredKeyPanel> createState() => _FredKeyPanelState();
}

class _FredKeyPanelState extends State<FredKeyPanel> {
  final TextEditingController _controller = TextEditingController();
  bool _obscure = true;
  bool _loading = true;
  bool _busy = false;
  SecretStatus _status = const SecretStatus(
    source: SecretSource.none,
    hasValue: false,
  );
  String _feedback = '';
  bool _feedbackIsError = false;

  bool get _webDisabled => kIsWeb || !SecureKeyStore.instance.isSupported;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final result = await SecureKeyStore.instance.readWithStatus(
      SecureKeyStore.fredApiKey,
      legacyPrefsKey: SecureKeyStore.fredApiKey,
    );
    if (!mounted) return;
    _controller.text = result.value;
    setState(() {
      _status = result.status;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || _webDisabled) return;
    setState(() {
      _busy = true;
      _feedback = '';
      _feedbackIsError = false;
    });
    final raw = _controller.text;
    try {
      await ApiKeys.setFredKey(raw);
      final nextStatus = await ApiKeys.getFredKeyStatus();
      if (!mounted) return;
      setState(() {
        _status = nextStatus;
        _busy = false;
        _feedback = raw.trim().isEmpty
            ? 'FRED key cleared from OS Keychain / Keystore.'
            : 'Saved FRED key to OS Keychain / Keystore.';
        _feedbackIsError = false;
      });
      widget.onChanged?.call();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _feedback = AiChatService.sanitizeSecret(
          'Keychain write failed: $e',
          raw,
        );
        _feedbackIsError = true;
      });
    }
  }

  Future<void> _clear() async {
    if (_busy || _webDisabled) return;
    setState(() {
      _busy = true;
      _feedback = '';
      _feedbackIsError = false;
    });
    try {
      _controller.clear();
      await ApiKeys.setFredKey('');
      final nextStatus = await ApiKeys.getFredKeyStatus();
      if (!mounted) return;
      setState(() {
        _status = nextStatus;
        _busy = false;
        _feedback = 'FRED key cleared from OS Keychain / Keystore.';
        _feedbackIsError = false;
      });
      widget.onChanged?.call();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _feedback = 'Clear failed: $e';
        _feedbackIsError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final disabled = _webDisabled;
    final statusText = _status.warning ??
        switch (_status.source) {
          SecretSource.keychain => 'Secured in OS Keychain / Keystore.',
          SecretSource.legacyPrefsFallback =>
            'Temporarily reading legacy preference (keychain unavailable).',
          SecretSource.webDisabled =>
            'API keys are disabled on Web builds for security.',
          SecretSource.none => 'No FRED key stored yet.',
        };
    final statusWarn = _status.warning != null ||
        _status.source == SecretSource.legacyPrefsFallback ||
        _status.source == SecretSource.webDisabled;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_loading)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: LinearProgressIndicator(minHeight: 2),
          ),
        TextField(
          controller: _controller,
          enabled: !disabled && !_busy,
          obscureText: _obscure,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: 'FRED API Key',
            hintText: disabled
                ? 'Disabled on Web builds'
                : 'api.stlouisfed.org key',
            border: const OutlineInputBorder(),
            isDense: true,
            suffixIcon: IconButton(
              tooltip: _obscure ? 'Show key' : 'Hide key',
              icon: Icon(
                _obscure
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              onPressed: disabled
                  ? null
                  : () => setState(() => _obscure = !_obscure),
            ),
          ),
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: 6),
        Text(
          statusText,
          style: TextStyle(
            fontSize: 11.5,
            color: statusWarn ? AppColors.warning : AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            FilledButton.tonalIcon(
              onPressed: disabled || _busy ? null : _save,
              icon: const Icon(Icons.key_outlined, size: 16),
              label: const Text('Save Key'),
            ),
            TextButton(
              onPressed: disabled || _busy ? null : _clear,
              child: const Text('Clear Key'),
            ),
          ],
        ),
        if (_feedback.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            _feedback,
            style: TextStyle(
              fontSize: 11.5,
              color:
                  _feedbackIsError ? AppColors.negative : AppColors.positive,
            ),
          ),
        ],
      ],
    );
  }
}

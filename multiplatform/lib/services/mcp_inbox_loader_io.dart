import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'diagnostics_log.dart';

/// Atomically reads and clears `mcp_inbox.json` inside the app's Documents
/// directory so the sandboxed macOS app ingests MCP `--allow-writes` items
/// cleanly without overwriting live `SharedPreferences` (#317).
Future<Map<String, dynamic>?> takeMcpInboxPayload() async {
  try {
    final docs = await getApplicationDocumentsDirectory();
    final inbox = File(p.join(docs.path, 'mcp_inbox.json'));
    if (!inbox.existsSync()) return null;

    final processing = File(p.join(docs.path, 'mcp_inbox.processing.json'));
    if (processing.existsSync()) {
      await processing.delete();
    }
    await inbox.rename(processing.path);
    final raw = await processing.readAsString();
    await processing.delete();
    if (raw.trim().isEmpty) return null;

    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    return Map<String, dynamic>.from(decoded);
  } catch (e) {
    DiagnosticsLog.reportRecoverable(
      'McpInbox',
      'Failed reading sidecar mcp_inbox.json',
      e,
      isError: false,
    );
    return null;
  }
}

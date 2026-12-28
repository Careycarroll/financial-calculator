import 'dart:convert';

import 'package:path/path.dart' as p;

import 'cli_locator_service_stub.dart'
    if (dart.library.io) 'cli_locator_service_io.dart'
    as impl;

/// Discovery state for the bundled pure-Dart `financial_calc_cli` binary.
enum CliInstallStatus {
  bundled,
  devBuild,
  notFound,
  webUnsupported,
}

/// Non-secret metadata + ready-to-copy install/MCP snippets for the CLI.
class CliInstallInfo {
  final CliInstallStatus status;
  final String? executablePath;
  final String? marketDbPath;
  final String installCommand;
  final String mcpConfigJson;

  const CliInstallInfo({
    required this.status,
    this.executablePath,
    this.marketDbPath,
    this.installCommand = '',
    this.mcpConfigJson = '',
  });
}

/// Locates the bundled (or dev-built) `financial_calc_cli` executable cleanly
/// across macOS, Windows, Linux, and Web builds.
Future<CliInstallInfo> locateBundledCli() => impl.locateBundledCliImpl();

/// Computes ordered candidate paths for the bundled CLI binary relative to
/// [resolvedExecutable] for [os] (`'macos'`, `'windows'`, or `'linux'`).
List<String> bundledCliCandidatePaths({
  required String resolvedExecutable,
  required String os,
}) {
  final normOs = os.toLowerCase();
  if (normOs == 'windows') {
    final ctx = p.windows;
    final exeDir = ctx.dirname(resolvedExecutable);
    return [
      ctx.normalize(ctx.join(exeDir, 'cli', 'bin', 'financial_calc_cli.exe')),
    ];
  }
  final ctx = p.posix;
  final exeDir = ctx.dirname(resolvedExecutable);
  if (normOs == 'macos') {
    return [
      ctx.normalize(
        ctx.join(exeDir, '..', 'Resources', 'cli', 'bin', 'financial_calc_cli'),
      ),
      ctx.normalize(ctx.join(exeDir, 'cli', 'bin', 'financial_calc_cli')),
    ];
  }
  return [
    ctx.normalize(ctx.join(exeDir, 'cli', 'bin', 'financial_calc_cli')),
  ];
}

/// Generates a sandbox-safe, non-`sudo` terminal command to add the CLI to PATH.
String buildCliInstallCommand({
  required String executablePath,
  required String os,
}) {
  final normOs = os.toLowerCase();
  if (normOs == 'windows') {
    final binDir = p.windows.dirname(executablePath);
    return '\$p = [Environment]::GetEnvironmentVariable("Path", "User"); '
        'if (\$p -notlike "*$binDir*") { '
        '[Environment]::SetEnvironmentVariable("Path", "\$p;$binDir", "User") }';
  }
  return 'mkdir -p ~/.local/bin && ln -sf "$executablePath" ~/.local/bin/financial-calc';
}

/// Generates properly JSON-escaped `mcpServers` config snippet pointing to
/// [executablePath] and optional [marketDbPath].
String buildMcpConfigJson({
  required String executablePath,
  String? marketDbPath,
}) {
  final args = <String>[
    'mcp',
    if (marketDbPath != null && marketDbPath.trim().isNotEmpty) ...[
      '--db',
      marketDbPath.trim(),
    ],
  ];
  final payload = {
    'mcpServers': {
      'financial-calculator': {
        'command': executablePath,
        'args': args,
      },
    },
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}

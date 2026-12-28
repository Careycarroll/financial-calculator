import 'dart:io';

import 'package:path/path.dart' as p;

import '../features/investment_db/data/market_db.dart';
import 'cli_locator_service.dart';

Future<CliInstallInfo> locateBundledCliImpl() async {
  final os = Platform.operatingSystem;
  String? marketDbPath;
  if (!Platform.environment.containsKey('FLUTTER_TEST')) {
    try {
      marketDbPath = await MarketDb.findDatabasePath();
    } catch (_) {}
  }

  final exe = Platform.resolvedExecutable;
  final bundledCandidates = bundledCliCandidatePaths(
    resolvedExecutable: exe,
    os: os,
  );
  for (final cand in bundledCandidates) {
    if (File(cand).existsSync()) {
      return CliInstallInfo(
        status: CliInstallStatus.bundled,
        executablePath: cand,
        marketDbPath: marketDbPath,
        installCommand: buildCliInstallCommand(executablePath: cand, os: os),
        mcpConfigJson: buildMcpConfigJson(
          executablePath: cand,
          marketDbPath: marketDbPath,
        ),
      );
    }
  }

  // Fallback for local dev runs (`flutter run`) after `dart build cli`.
  final binName =
      Platform.isWindows ? 'financial_calc_cli.exe' : 'financial_calc_cli';
  final roots = <String>[
    p.join(Directory.current.path, 'build', 'cli'),
    p.join(Directory.current.path, 'multiplatform', 'build', 'cli'),
  ];
  for (final root in roots) {
    final dir = Directory(root);
    if (!dir.existsSync()) continue;
    try {
      for (final ent in dir.listSync()) {
        if (ent is! Directory) continue;
        final devBin = p.join(ent.path, 'bundle', 'bin', binName);
        if (File(devBin).existsSync()) {
          return CliInstallInfo(
            status: CliInstallStatus.devBuild,
            executablePath: devBin,
            marketDbPath: marketDbPath,
            installCommand:
                buildCliInstallCommand(executablePath: devBin, os: os),
            mcpConfigJson: buildMcpConfigJson(
              executablePath: devBin,
              marketDbPath: marketDbPath,
            ),
          );
        }
      }
    } catch (_) {}
  }

  return CliInstallInfo(
    status: CliInstallStatus.notFound,
    marketDbPath: marketDbPath,
  );
}

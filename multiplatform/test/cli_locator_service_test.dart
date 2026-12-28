import 'dart:convert';

import 'package:financial_calculator/cli/tool_runner.dart';
import 'package:financial_calculator/services/cli_locator_service.dart';
import 'package:financial_calculator/widgets/cli_setup_panel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('bundledCliCandidatePaths resolves macOS, Windows, and Linux layouts', () {
    final mac = bundledCliCandidatePaths(
      resolvedExecutable:
          '/Applications/financial_calculator.app/Contents/MacOS/financial_calculator',
      os: 'macos',
    );
    expect(
      mac.first,
      '/Applications/financial_calculator.app/Contents/Resources/cli/bin/financial_calc_cli',
    );

    final win = bundledCliCandidatePaths(
      resolvedExecutable:
          r'C:\Program Files\FinancialCalc\financial_calculator.exe',
      os: 'windows',
    );
    expect(
      win.first,
      r'C:\Program Files\FinancialCalc\cli\bin\financial_calc_cli.exe',
    );

    final lin = bundledCliCandidatePaths(
      resolvedExecutable: '/opt/financial_calculator/financial_calculator',
      os: 'linux',
    );
    expect(
      lin.first,
      '/opt/financial_calculator/cli/bin/financial_calc_cli',
    );
  });

  test('buildCliInstallCommand and buildMcpConfigJson format and escape cleanly',
      () {
    const macExe =
        '/Applications/financial_calculator.app/Contents/Resources/cli/bin/financial_calc_cli';
    final macCmd = buildCliInstallCommand(executablePath: macExe, os: 'macos');
    expect(macCmd, contains('~/.local/bin/financial-calc'));
    expect(macCmd, isNot(contains('sudo')));

    const winExe =
        r'C:\Users\Alice\AppData\Local\FinCalc\cli\bin\financial_calc_cli.exe';
    const winDb = r'C:\Users\Alice\Documents\market_data.db';
    final winCmd =
        buildCliInstallCommand(executablePath: winExe, os: 'windows');
    expect(winCmd, contains('SetEnvironmentVariable("Path"'));
    expect(winCmd, contains(r'C:\Users\Alice\AppData\Local\FinCalc\cli\bin'));

    final mcpRaw = buildMcpConfigJson(
      executablePath: winExe,
      marketDbPath: winDb,
    );
    final decoded = jsonDecode(mcpRaw) as Map<String, dynamic>;
    final server = (decoded['mcpServers'] as Map)['financial-calculator'] as Map;
    expect(server['command'], winExe);
    expect(server['args'], equals(['mcp', '--db', winDb]));
  });

  test('HeadlessToolRunner.datasetCandidatePaths checks executable-relative paths',
      () {
    final candidates = HeadlessToolRunner.datasetCandidatePaths(
      currentDir: '/tmp',
      resolvedExecutable:
          '/Applications/financial_calculator.app/Contents/Resources/cli/bin/financial_calc_cli',
    );
    expect(
      candidates,
      contains(
        '/Applications/financial_calculator.app/Contents/Resources/cli/assets/data/factor_data.json',
      ),
    );
  });

  testWidgets('CliSetupPanel renders bundled state cleanly at 1.35x',
      (tester) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.35),
          ),
          child: child!,
        ),
        home: const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: CliSetupPanel(
              initialInfo: CliInstallInfo(
                status: CliInstallStatus.bundled,
                executablePath:
                    '/Applications/financial_calculator.app/Contents/Resources/cli/bin/financial_calc_cli',
                installCommand: 'ln -sf /tmp/cli ~/.local/bin/financial-calc',
                mcpConfigJson: '{"mcpServers":{}}',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bundled CLI Ready'), findsOneWidget);
    expect(find.text('Copy Path'), findsOneWidget);
    expect(find.text('Copy Terminal Install Command'), findsOneWidget);
    expect(find.text('Copy MCP Config'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

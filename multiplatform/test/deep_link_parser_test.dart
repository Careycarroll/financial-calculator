import 'package:financial_calculator/cli/tool_runner.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:financial_calculator/navigation/deep_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses fincalc:// and Web hash deep links with compact tokens (#292)', () {
    final env = ToolIoEnvelope.now(
      tool: 'monte_carlo',
      seed: 42,
      asOfDate: '2025-12',
      inputs: {'initialBalance': 100000, 'years': 20},
    );
    final token = env.encodeCompactToken();

    // 1. Default macOS custom scheme
    final macUrl = buildOpenUrl(tool: 'monte_carlo', runToken: token);
    expect(macUrl, startsWith('fincalc://open?tool=monte-carlo&run='));
    final macParsed = parseDeepLinkUri(Uri.parse(macUrl));
    expect(macParsed.error, isNull);
    expect(macParsed.toolId, 'monte-carlo');
    expect(macParsed.envelope, isNotNull);
    expect(macParsed.envelope!.seed, 42);
    expect(macParsed.envelope!.asOfDate, '2025-12');
    expect(macParsed.envelope!.runId, env.runId);

    // 2. Custom Web base URL override
    final webUrl = buildOpenUrl(
      tool: 'portfolio_backtest',
      runToken: token,
      baseUrl: 'https://example.github.io/fincalc/',
    );
    expect(
      webUrl,
      startsWith('https://example.github.io/fincalc/#/portfolio-backtest?run='),
    );
    final webParsed = parseDeepLinkUri(Uri.parse(webUrl));
    expect(webParsed.error, isNull);
    expect(webParsed.toolId, 'portfolio-backtest');
    expect(webParsed.envelope!.tool, 'monte_carlo');

    // 3. Token-only link infers studio toolId from envelope
    final inferred = parseDeepLinkUri(
      Uri.parse('https://example.github.io/fincalc/?run=${Uri.encodeQueryComponent(token)}'),
    );
    expect(inferred.toolId, 'monte-carlo');
    expect(inferred.envelope, isNotNull);

    // 4. Hash-only route without run token
    final hashOnly = parseDeepLinkUri(
      Uri.parse('https://example.github.io/fincalc/#/efficient-frontier'),
    );
    expect(hashOnly.toolId, 'efficient-frontier');
    expect(hashOnly.envelope, isNull);
    expect(hashOnly.error, isNull);

    // 5. Corrupt token yields error without throwing
    final bad = parseDeepLinkUri(
      Uri.parse('fincalc://open?tool=monte-carlo&run=invalid_token'),
    );
    expect(bad.toolId, 'monte-carlo');
    expect(bad.envelope, isNull);
    expect(bad.error, isNotNull);
  });

  test('HeadlessToolRunner emits openUrl using default and custom base (#292)', () async {
    final defaultRunner = HeadlessToolRunner(
      config: const HeadlessDataConfig(
        factorDataPath: 'assets/data/factor_data.json',
      ),
    );
    final customRunner = HeadlessToolRunner(
      config: const HeadlessDataConfig(
        factorDataPath: 'assets/data/factor_data.json',
        openUrlBase: 'https://example.github.io/app',
      ),
    );
    addTearDown(() async {
      await defaultRunner.close();
      await customRunner.close();
    });

    final r1 = await defaultRunner.run(
      'tvm_loan',
      inputs: {
        'principal': 300000,
        'annualRatePct': 6.0,
        'years': 30,
      },
    );
    final json1 = r1.toJson();
    expect(json1['openUrl'], startsWith('fincalc://open?tool=tvm-loans&run='));
    final parsed1 = parseDeepLinkUri(Uri.parse(json1['openUrl'] as String));
    expect(parsed1.toolId, 'tvm-loans');
    expect(parsed1.envelope!.runId, r1.envelope.runId);

    final r2 = await customRunner.run(
      'tvm_loan',
      inputs: {
        'principal': 300000,
        'annualRatePct': 6.0,
        'years': 30,
      },
    );
    expect(
      r2.openUrl,
      startsWith('https://example.github.io/app/#/tvm-loans?run='),
    );
  });
}

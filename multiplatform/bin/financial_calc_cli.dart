import 'dart:convert';
import 'dart:io';

import 'package:financial_calculator/cli/mcp_server.dart';
import 'package:financial_calculator/cli/pipeline_runner.dart';
import 'package:financial_calculator/cli/tool_runner.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:financial_calculator/models/tool_schema_registry.dart';

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.first == '--help' || args.first == '-h') {
    _printUsage();
    return;
  }

  final cmd = args.first;
  final flags = _parseFlags(args.sublist(1));
  final runner = HeadlessToolRunner(
    config: HeadlessDataConfig.fromEnv(
      dbPath: flags.values['db'],
      factorDataPath: flags.values['factor-data'],
      dataDir: flags.values['data-dir'],
      prefsJsonPath: flags.values['prefs-file'],
      inboxPath: flags.values['inbox-file'],
      openUrlBase: flags.values['open-url-base'],
    ),
  );

  try {
    switch (cmd) {
      case 'list':
        final payload = {
          'tools': [
            for (final spec in kHeadlessToolSpecs)
              {
                'toolId': spec.toolId,
                'mcpName': spec.mcpName,
                'description': spec.description,
                'exampleInputs': kToolExampleInputs[spec.toolId] ?? const {},
              },
          ],
          'utilities': [
            for (final spec in kMcpUtilityToolSpecs)
              {
                'toolId': spec.toolId,
                'mcpName': spec.mcpName,
                'description': spec.description,
              },
          ],
          'writeTools': [
            for (final spec in kMcpWriteToolSpecs)
              {
                'toolId': spec.toolId,
                'mcpName': spec.mcpName,
                'description': spec.description,
              },
          ],
        };
        stdout.writeln(_encode(payload, pretty: flags.bools.contains('pretty')));
        return;

      case 'run':
        if (flags.positionals.isEmpty) {
          stderr.writeln('Error: missing <tool> argument for "run".');
          exitCode = 2;
          return;
        }
        final toolId = flags.positionals.first;
        final token = flags.values['token'];
        final inputPath = flags.values['input'];
        ToolIoEnvelope? env;
        Map<String, dynamic>? inp;
        if (token != null) {
          env = ToolIoEnvelope.decodeCompactToken(token);
        } else if (inputPath != null) {
          final raw = await _readTextOrStdin(inputPath);
          final decoded = jsonDecode(raw);
          if (decoded is! Map) {
            throw const FormatException('Input JSON must be an object.');
          }
          final map = Map<String, dynamic>.from(decoded);
          if (map.containsKey('schemaVersion') && map.containsKey('inputs')) {
            env = ToolIoEnvelope.fromJson(map);
          } else {
            inp = map;
          }
        } else {
          inp = Map<String, dynamic>.from(kToolExampleInputs[toolId] ?? const {});
        }
        final result = await runner.run(
          toolId,
          inputs: inp,
          envelope: env,
          asOfDateOverride: flags.values['as-of'],
          includeMemo: flags.bools.contains('memo'),
        );
        if (flags.bools.contains('memo') && !flags.bools.contains('json')) {
          stdout.writeln(result.memoMarkdown);
        } else {
          stdout.writeln(
            _encode(result.toJson(), pretty: flags.bools.contains('pretty')),
          );
        }
        return;

      case 'audit':
        final token = flags.values['token'];
        final inputPath = flags.values['input'];
        Map<String, dynamic>? envJson;
        if (token == null && inputPath != null) {
          final decoded = jsonDecode(await _readTextOrStdin(inputPath));
          if (decoded is! Map) {
            throw const FormatException('Audit input must be a JSON object.');
          }
          envJson = Map<String, dynamic>.from(decoded);
        }
        final report = HeadlessToolRunner.auditPayload(
          envelopeJson: envJson,
          token: token,
        );
        stdout.writeln(_encode(report, pretty: flags.bools.contains('pretty')));
        return;

      case 'diff':
        final beforePath = flags.values['before'];
        final afterPath = flags.values['after'];
        if (beforePath == null || afterPath == null) {
          stderr.writeln('Error: "diff" requires --before and --after paths.');
          exitCode = 2;
          return;
        }
        final beforeRaw = jsonDecode(await File(beforePath).readAsString());
        final afterRaw = jsonDecode(await File(afterPath).readAsString());
        final diff = HeadlessToolRunner.diffPayloads(
          beforeJson: Map<String, dynamic>.from(beforeRaw as Map),
          afterJson: Map<String, dynamic>.from(afterRaw as Map),
        );
        stdout.writeln(_encode(diff, pretty: flags.bools.contains('pretty')));
        return;

      case 'sanity':
        if (flags.positionals.length < 2) {
          stderr.writeln(
            'Error: "sanity" requires at least 2 envelope JSON file paths.',
          );
          exitCode = 2;
          return;
        }
        final rawEnvelopes = <Object?>[
          for (final path in flags.positionals)
            jsonDecode(await File(path).readAsString()),
        ];
        final report = HeadlessToolRunner.sanityPayloads(
          rawEnvelopes: rawEnvelopes,
        );
        stdout.writeln(_encode(report, pretty: flags.bools.contains('pretty')));
        return;

      case 'decode':
        final token = flags.values['token'];
        if (token == null || token.trim().isEmpty) {
          stderr.writeln('Error: "decode" requires --token <z1:/j1:...>.');
          exitCode = 2;
          return;
        }
        final env = ToolIoEnvelope.decodeCompactToken(token);
        stdout.writeln(
          _encode(env.toJson(), pretty: flags.bools.contains('pretty')),
        );
        return;

      case 'encode':
        final inputPath = flags.values['input'];
        if (inputPath == null) {
          stderr.writeln('Error: "encode" requires --input <file|->.');
          exitCode = 2;
          return;
        }
        final env = ToolIoEnvelope.parse(await _readTextOrStdin(inputPath));
        stdout.writeln(env.encodeCompactToken());
        return;

      case 'pipeline':
        final token = flags.values['token'];
        final inputPath = flags.values['input'];
        Map<String, dynamic> recipe;
        if (token != null) {
          recipe = PipelineRunner.decodeRecipeToken(token);
        } else if (inputPath != null) {
          final decoded = jsonDecode(await _readTextOrStdin(inputPath));
          if (decoded is! Map) {
            throw const FormatException('Pipeline recipe JSON must be an object.');
          }
          recipe = Map<String, dynamic>.from(decoded);
        } else {
          stderr.writeln(
            'Error: "pipeline" requires --input <file|-> or --token <z1:/j1:...>.',
          );
          exitCode = 2;
          return;
        }
        final seedStr = flags.values['seed'];
        final seedOverride = seedStr != null ? int.parse(seedStr) : null;
        final result = await runner.runPipeline(
          recipe,
          asOfDateOverride: flags.values['as-of'],
          seedOverride: seedOverride,
          haltOnCriticalOverride:
              flags.bools.contains('continue-on-critical') ? false : null,
        );
        if (flags.bools.contains('memo') && !flags.bools.contains('json')) {
          stdout.writeln(result.memoMarkdown);
        } else {
          stdout.writeln(
            _encode(result.toJson(), pretty: flags.bools.contains('pretty')),
          );
        }
        return;

      case 'mcp':
        final allowWrites = flags.bools.contains('allow-writes');
        final server = McpStdioServer(
          runner: runner,
          allowWrites: allowWrites,
        );
        stderr.writeln(
          'financial-calculator MCP stdio server ready (${server.allTools.length} tools'
          '${allowWrites ? ', writes enabled' : ', read-only'}).',
        );
        await server.serve(
          input: stdin,
          writeLine: (line) => stdout.writeln(line),
        );
        return;

      default:
        stderr.writeln('Unknown command "$cmd".');
        _printUsage();
        exitCode = 2;
    }
  } catch (e) {
    stderr.writeln(
      jsonEncode({
        'error': e.runtimeType.toString(),
        'message': e.toString(),
      }),
    );
    exitCode = 1;
  } finally {
    await runner.close();
  }
}

Future<String> _readTextOrStdin(String path) async {
  if (path == '-') {
    return stdin.transform(utf8.decoder).join();
  }
  return File(path).readAsString();
}

String _encode(Map<String, dynamic> data, {bool pretty = false}) =>
    pretty ? const JsonEncoder.withIndent('  ').convert(data) : jsonEncode(data);

void _printUsage() {
  stdout.writeln('''
financial-calculator headless CLI & MCP stdio server (#231)

Usage:
  dart run bin/financial_calc_cli.dart <command> [options]

Commands:
  list                                   List supported tools and example inputs
  run <tool> [--input file|-] [--token]  Execute a deterministic engine adapter
             [--as-of YYYY-MM] [--memo] [--json] [--pretty]
  audit [--input file|-] [--token]       Run AssumptionAuditor on envelope/token
  diff --before <file> --after <file>    Compare two envelopes via RunDiff
  sanity <file1> <file2> [fileN...]      Cross-check overlapping metrics across runs
  decode --token <z1:/j1:...>            Decode compact replay token to JSON
  encode --input <file|->                Encode envelope JSON to compact token
  pipeline [--input file|-] [--token]    Execute declarative multi-step JSON recipe DAG
           [--as-of YYYY-MM] [--seed N] [--continue-on-critical] [--memo] [--json]
  mcp [--allow-writes]                   Start JSON-RPC 2.0 MCP server on stdio
                                         (--allow-writes enables draft_hypothesis & pin_run)

Global Data Options (or set FC_MARKET_DB / FC_FACTOR_DATA / FC_DATA_DIR / FC_PREFS_JSON / FC_MCP_INBOX):
  --db <path>           Optional SQLite market_data.db (read-only)
  --factor-data <path>  Optional path to assets/data/factor_data.json
  --data-dir <path>     Optional CSV/Stooq ticker folder
  --prefs-file <path>   Optional exported SharedPreferences JSON for workspace tools
  --inbox-file <path>   Optional sidecar mcp_inbox.json path for --allow-writes staging
  --open-url-base <url> Optional base URL for openUrl (defaults to fincalc://open)
  --pretty              Pretty-print JSON output
''');
}

({
  List<String> positionals,
  Map<String, String> values,
  Set<String> bools,
}) _parseFlags(List<String> args) {
  final positionals = <String>[];
  final values = <String, String>{};
  final bools = <String>{};
  const valueFlags = {
    'input',
    'token',
    'as-of',
    'db',
    'factor-data',
    'data-dir',
    'prefs-file',
    'inbox-file',
    'open-url-base',
    'seed',
    'before',
    'after',
  };
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg.startsWith('--')) {
      final raw = arg.substring(2);
      final eq = raw.indexOf('=');
      if (eq != -1) {
        values[raw.substring(0, eq)] = raw.substring(eq + 1);
      } else if (valueFlags.contains(raw) && i + 1 < args.length) {
        values[raw] = args[++i];
      } else {
        bools.add(raw);
      }
    } else {
      positionals.add(arg);
    }
  }
  return (positionals: positionals, values: values, bools: bools);
}

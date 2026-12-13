import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:financial_calculator/services/export_service.dart';

void main() {
  group('ExportService', () {
    test('buildCsv escapes commas and quotes properly', () {
      final csv = ExportService.buildCsv(
        ['Ticker', 'Notes'],
        [
          ['IJS', 'Small-Cap, "Pure" Value'],
          ['VOO', 'Core S&P 500'],
        ],
      );
      final lines = csv.trim().split('\n');
      expect(lines.length, 3);
      expect(lines[0], 'Ticker,Notes');
      expect(lines[1], 'IJS,"Small-Cap, ""Pure"" Value"');
      expect(lines[2], 'VOO,Core S&P 500');
    });

    test('buildJson produces valid formatted JSON', () {
      final jsonStr = ExportService.buildJson({
        'ticker': 'IJS',
        'rSquared': 0.91,
      });
      final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
      expect(decoded['ticker'], 'IJS');
      expect(decoded['rSquared'], 0.91);
    });
  });
}

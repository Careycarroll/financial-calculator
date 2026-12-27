import '../engine/factor_engine.dart';
import '../engine/hypothesis_evaluation_engine.dart';
import '../models/market_hypothesis.dart';

Future<void> invalidateMarketDbCache({bool closeDb = false}) async {}

Future<List<String>> listMarketDbTickers() async => const [];

Future<FactorFund?> loadMarketDbTicker(
  String symbol, {
  String? asOfDate,
  bool includePartialTrailingMonth = false,
  DateTime? referenceNowUtc,
}) async =>
    null;

Future<List<DailyPricePoint>> loadMarketDbDailySeries(
  String symbol, {
  String? asOfDate,
}) async =>
    const [];

Future<HypothesisMacroContext?> loadMarketDbMacroSnapshot(
  String asOfDate,
) async =>
    null;

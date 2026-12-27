import 'package:financial_calculator/engine/tax_loss_harvesting_engine.dart';
import 'package:financial_calculator/services/tax_lots_store.dart';
import 'package:financial_calculator/services/workspace_backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Tax-Loss Harvesting & wash-sale engine (#298)', () {
    test('flags ±30-day inclusive wash sales across substantially-identical groups and IRAs', () {
      const lots = [
        TaxLotEntry(
          id: 'l1',
          ticker: 'SPY',
          acquiredDate: '2025-11-01', // short-term on 2026-06-15
          shares: 50,
          costBasisPerShare: 580,
          currentPrice: 520,
        ),
        TaxLotEntry(
          id: 'l2',
          ticker: 'SMH',
          acquiredDate: '2024-01-01', // long-term on 2026-06-15
          shares: 40,
          costBasisPerShare: 260,
          currentPrice: 220,
        ),
      ];

      final res = analyzeTaxLossHarvesting(
        lots: lots,
        harvestDate: '2026-06-15',
        recentOrPlannedPurchases: const [
          // Exactly 30 days before -> triggers wash sale via SPY/VOO group!
          WashSaleActivity(
            ticker: 'VOO',
            date: '2026-05-16',
            shares: 5,
            accountType: 'roth',
          ),
          // 31 days after -> outside window (clean)!
          WashSaleActivity(
            ticker: 'SMH',
            date: '2026-07-16',
            shares: 5,
            accountType: 'taxable',
          ),
        ],
      );

      final spy = res.candidates.firstWhere((c) => c.lot.ticker == 'SPY');
      final smh = res.candidates.firstWhere((c) => c.lot.ticker == 'SMH');

      expect(spy.isLongTerm, isFalse);
      expect(spy.hasWashSaleRisk, isTrue);
      expect(spy.washSaleReasons.single, contains('ROTH'));
      expect(spy.replacements.any((r) => r.ticker == 'VOO'), isFalse);
      expect(spy.replacements, isNotEmpty);

      expect(smh.isLongTerm, isTrue);
      expect(smh.hasWashSaleRisk, isFalse);
      expect(smh.netTaxAlphaUsd, lessThan(smh.grossTaxSavingsUsd));
      expect(buildTlhTradeTicketCsv(res), contains('SPY,taxable'));
    });

    test('parses CSV lots and round-trips TaxLotsStore through WorkspaceBackupService', () async {
      final parsedLots = parseTaxLotsCsv('SPY,2025-09-01,25,580,530,taxable\n');
      expect(parsedLots.length, 1);
      expect(parsedLots.single.ticker, 'SPY');

      SharedPreferences.setMockInitialValues({'api_key_fred': 'keep_me'});
      await TaxLotsStore.instance.setData(
        lots: parsedLots,
        purchases: const [
          WashSaleActivity(ticker: 'VOO', date: '2026-12-20', shares: 2, accountType: 'roth'),
        ],
      );

      final sp = await SharedPreferences.getInstance();
      final rawBackup = await WorkspaceBackupService.exportBackupJson(prefs: sp);
      expect(rawBackup.contains('keep_me'), isFalse);
      final parsedBackup = WorkspaceBackupService.parseAndPreview(rawBackup);
      expect(parsedBackup.preview.taxLotCount, 1);

      await TaxLotsStore.instance.resetToDefaults();
      expect(TaxLotsStore.instance.lots.length, 3);

      await WorkspaceBackupService.restoreBackup(
        parsedBackup,
        mode: BackupRestoreMode.replace,
        prefs: sp,
        reloadLiveStores: true,
      );
      expect(TaxLotsStore.instance.lots.length, 1);
      expect(TaxLotsStore.instance.purchases.single.ticker, 'VOO');
      expect(sp.getString('api_key_fred'), 'keep_me');
    });
  });
}

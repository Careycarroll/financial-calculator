import 'package:financial_calculator/engine/balance_sheet_engine.dart';
import 'package:financial_calculator/engine/dynamic_withdrawal_engine.dart';
import 'package:financial_calculator/engine/social_security_engine.dart';
import 'package:financial_calculator/services/balance_sheet_store.dart';
import 'package:financial_calculator/services/workspace_backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Personal Balance Sheet engine (#239)', () {
    test('mortgage amortization, RSU net value, ISO AMT, and shared SS PV match exact formulas', () {
      const mort = MortgageEntry(
        name: 'Home Loan',
        principalBalance: 400000,
        annualRatePct: 6.0,
        remainingMonths: 360,
      );
      // Standard 30-year fixed at 6% on $400k = $2,398.20/mo.
      expect(mort.monthlyPayment, closeTo(2398.20, 0.1));

      const iso = IsoGrantEntry(
        label: 'Series B ISOs',
        shares: 2000,
        strikePrice: 20,
        sharePrice: 100,
        amtExemptionRemaining: 80000,
        amtRatePct: 28,
      );
      // Bargain element = 2000 * 80 = 160,000; excess over 80k = 80,000; AMT = 22,400.
      expect(iso.bargainElement, closeTo(160000, 1e-6));
      expect(iso.estimatedAmtTax, closeTo(22400, 1e-6));

      const input = BalanceSheetInput(
        liquidAccounts: [
          LiquidAccountEntry(name: 'Brokerage', balance: 200000),
        ],
        realEstate: [
          RealEstateEntry(name: 'House', marketValue: 450000),
        ],
        mortgages: [mort],
        rsuGrants: [
          RsuGrantEntry(
            label: 'RSU',
            unvestedShares: 100,
            sharePrice: 100,
            ordinaryTaxPct: 30,
          ),
        ],
        isoGrants: [iso],
        pensions: [
          PensionEntry(
            label: 'DB Pension',
            annualBenefitReal: 15000,
            startAge: 65,
            currentAge: 55,
            realDiscountRatePct: 2.0,
          ),
        ],
        humanCapital: HumanCapitalInput(
          currentAge: 55,
          retirementAge: 65,
          annualAfterTaxIncome: 120000,
          realEarningsGrowthPct: 0.0,
          realDiscountRatePct: 0.0,
          savingsRatePct: 25.0,
        ),
        socialSecurity: BalanceSheetSsInput(
          mode: SocialSecurityFilingMode.single,
          primaryAge: 55,
          primaryMonthlyPia: 3000,
          primaryClaimAge: 67,
          primaryMortality: MortalityTable.unisex,
          realDiscountRatePct: 2.0,
        ),
      );

      final res = evaluateBalanceSheet(input);
      expect(res.rsuNetAfterTaxValue, closeTo(7000, 1e-6));
      expect(res.humanCapitalEarningsPv, closeTo(1200000, 1e-6));
      expect(res.humanCapitalSavingsPv, closeTo(300000, 1e-6));
      expect(res.pensionPv, greaterThan(0));
      expect(res.tangibleNetWorth, closeTo(250000, 1e-6));
      expect(res.realEstateLtv, closeTo(400000 / 450000, 1e-6));
      expect(res.flags.any((f) => f.contains('LTV')), isTrue);
      expect(res.flags.any((f) => f.contains('AMT')), isTrue);

      final directSsPv = socialSecurityPresentValue(
        primary: const SocialSecurityPersonInput(
          currentAge: 55,
          monthlyPiaAtFra: 3000,
          mortalityTable: MortalityTable.unisex,
        ),
        primaryClaimAge: 67,
        realDiscountRate: 0.02,
        maxAge: 100,
      );
      expect(res.socialSecuritySelectedPv, closeTo(directSsPv, 1e-6));
    });

    test('BalanceSheetStore persists and round-trips through WorkspaceBackupService', () async {
      SharedPreferences.setMockInitialValues({'api_key_fred': 'secret_123'});
      final custom = BalanceSheetInput(
        liquidAccounts: const [
          LiquidAccountEntry(name: 'Test Cash', accountType: 'cash', balance: 42000),
        ],
      );
      await BalanceSheetStore.instance.update(custom);

      final sp = await SharedPreferences.getInstance();
      final json = await WorkspaceBackupService.exportBackupJson(prefs: sp);
      expect(json.contains('secret_123'), isFalse);
      expect(json.contains('Test Cash'), isTrue);

      final parsed = WorkspaceBackupService.parseAndPreview(json);
      expect(parsed.preview.hasBalanceSheet, isTrue);

      await BalanceSheetStore.instance.resetToDefaults();
      expect(BalanceSheetStore.instance.data.liquidAccounts.first.name, isNot('Test Cash'));

      await WorkspaceBackupService.restoreBackup(
        parsed,
        mode: BackupRestoreMode.replace,
        prefs: sp,
        reloadLiveStores: true,
      );
      expect(BalanceSheetStore.instance.data.liquidAccounts.first.name, 'Test Cash');
      expect(sp.getString('api_key_fred'), 'secret_123');
    });
  });
}

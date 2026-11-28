import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:pennypilot/src/data/local/database_service.dart';
import 'package:pennypilot/src/data/models/category_model.dart';
import 'package:pennypilot/src/data/models/merchant_normalization_rule_model.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/services/accounts_debt_service.dart';
import 'package:pennypilot/src/services/assistant_service.dart';
import 'package:pennypilot/src/services/backup_service.dart';
import 'package:pennypilot/src/services/bank_statement_service.dart';
import 'package:pennypilot/src/services/barcode_product_service.dart';
import 'package:pennypilot/src/services/budget_service.dart';
import 'package:pennypilot/src/services/categorization_service.dart';
import 'package:pennypilot/src/services/merchant_normalization_service.dart';
import 'package:pennypilot/src/services/product_grouping_service.dart';
import 'package:pennypilot/src/services/subscription_intelligence_service.dart';
import 'package:pennypilot/src/services/transaction_reconciliation_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tempDir;
  late DatabaseService dbService;
  late Isar isar;
  late SharedPreferences prefs;
  late AccountsDebtService accountsService;
  late AssistantService assistantService;
  late BankStatementService bankService;
  late BarcodeProductService barcodeService;
  late TransactionReconciliationService reconciliationService;

  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    tempDir = await Directory.systemTemp.createTemp('pennypilot_debt_test');
    dbService = DatabaseService(tempDir.path);
    isar = await dbService.db;

    final merchantService = MerchantNormalizationService(isar);
    final catService = CategorizationService(isar);
    await catService.initializeDefaultCategories();
    final subService = SubscriptionIntelligenceService(isar, catService);
    barcodeService = BarcodeProductService(prefs);
    reconciliationService = TransactionReconciliationService(prefs);
    accountsService = AccountsDebtService(prefs);
    bankService = BankStatementService(
      isar,
      merchantService,
      catService,
      subService,
      reconciliationService,
    );
    assistantService = AssistantService(
      isar,
      barcodeService,
      subService,
      catService,
      merchantService,
      null,
      BudgetService(isar),
      reconciliationService,
      accountsService,
      ProductGroupingService(prefs),
    );
  });

  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('AccountsDebtService multi-person debt, APR & payoff planner', () {
    test(
        'tracks family cash & debt, weighted APR, and compares Avalanche vs Snowball vs Minimum',
        () async {
      await accountsService.upsertAccount(
        ownerName: 'Me',
        ownerRelation: 'Self',
        accountName: 'Chase Checking',
        type: FinancialAccountType.checking,
        balance: 3500.0,
      );
      await accountsService.upsertAccount(
        ownerName: 'Me',
        ownerRelation: 'Self',
        accountName: 'Chase Sapphire',
        type: FinancialAccountType.creditCard,
        balance: 2500.0,
        aprPercent: 24.0,
        minMonthlyPayment: 75.0,
        creditLimit: 5000.0,
      );
      await accountsService.upsertAccount(
        ownerName: 'Sarah',
        ownerRelation: 'Spouse',
        accountName: 'Target Card',
        type: FinancialAccountType.creditCard,
        balance: 600.0,
        aprPercent: 18.0,
        minMonthlyPayment: 30.0,
        creditLimit: 2000.0,
      );
      await accountsService.upsertAccount(
        ownerName: 'Mom',
        ownerRelation: 'Parent',
        accountName: 'Auto Loan',
        type: FinancialAccountType.autoLoan,
        balance: 5000.0,
        aprPercent: 6.0,
        minMonthlyPayment: 180.0,
      );

      final household = accountsService.summarize();
      expect(household.totalCash, closeTo(3500.0, 0.01));
      expect(household.totalDebt, closeTo(8100.0, 0.01));
      expect(household.netPosition, closeTo(-4600.0, 0.01));
      // Weighted APR = (2500*24 + 600*18 + 5000*6) / 8100 = 100800 / 8100 = 12.444%
      expect(household.weightedApr, closeTo(12.444, 0.01));
      // Monthly interest = (2500*0.24 + 600*0.18 + 5000*0.06)/12 = 1008/12 = 84.0
      expect(household.monthlyInterestCost, closeTo(84.0, 0.01));
      expect(household.creditUtilizationPercent, closeTo((3100 / 7000) * 100, 0.1));
      expect(household.people.length, 3);

      // Per-person filter
      final sarah = accountsService.summarize(ownerFilter: 'Sarah');
      expect(sarah.totalDebt, closeTo(600.0, 0.01));
      expect(sarah.weightedApr, closeTo(18.0, 0.01));

      final rec = accountsService.buildRecommendation(
        strategy: PayoffStrategy.avalanche,
        extraMonthlyPayment: 200.0,
        useExcessCash: true,
        emergencyBuffer: 1000.0,
      );

      // Avalanche prioritizes 24% APR Chase Sapphire first
      expect(rec.avalanchePlan.firstTarget!.account.accountName, 'Chase Sapphire');
      // Snowball prioritizes $600 Target Card first
      expect(rec.snowballPlan.firstTarget!.account.accountName, 'Target Card');
      // Avalanche saves at least as much or more interest than Snowball and beats minimum-only
      expect(rec.avalanchePlan.totalInterestPaid,
          lessThanOrEqualTo(rec.snowballPlan.totalInterestPaid + 0.01));
      expect(rec.avalanchePlan.totalInterestPaid,
          lessThan(rec.minimumBaseline.totalInterestPaid));
      expect(rec.suggestedLumpSumFromCash, closeTo(2500.0, 0.01));
      expect(rec.avalanchePlan.firstTarget!.paidOffMonth, 0);
      expect(rec.avalanchePlan.schedule.first.reason, startsWith('Highest APR'));
      expect(
        rec.avalanchePlan.schedule[1].reason,
        isNot(contains('Highest APR')),
      );
      expect(
        rec.snowballPlan.schedule[1].reason,
        isNot(contains('Smallest balance')),
      );
    });
  });

  group('BankStatementService metadata extraction & BackupService v3 restore',
      () {
    test('extracts ending balance, APR, min payment and credit limit from statement',
        () async {
      const statementText = '''
Chase Sapphire Credit Card Statement
Ending Balance: \$2,450.75
Purchase APR: 24.99%
Credit Limit: \$6,000.00
Minimum Payment Due: \$65.00
11/10/2026 WHOLE FOODS MARKET -54.20
11/18/2026 NETFLIX.COM -15.99
''';
      final res = await bankService.parseStatementText(
        statementText,
        sourceName: 'chase_sapphire_nov.pdf',
      );
      expect(res.statementMetadata, isNotNull);
      expect(res.statementMetadata!.endingBalance, closeTo(2450.75, 0.01));
      expect(res.statementMetadata!.aprPercent, closeTo(24.99, 0.01));
      expect(res.statementMetadata!.minimumPayment, closeTo(65.0, 0.01));
      expect(res.statementMetadata!.creditLimit, closeTo(6000.0, 0.01));
      expect(res.statementMetadata!.suggestedAccountType,
          FinancialAccountType.creditCard);
    });

    test('exports and restores full v3 JSON backup including financial accounts',
        () async {
      final txId = await isar.writeTxn(() async {
        final id = await isar.transactionModels.put(TransactionModel()
          ..merchantName = 'Walmart'
          ..amount = 16.57
          ..date = DateTime(2026, 11, 20)
          ..kind = TransactionKind.expense
          ..origin = TransactionOrigin.imported
          ..hasLineItems = true
          ..createdAt = DateTime.now());
        await isar.receiptLineItemModels.put(ReceiptLineItemModel()
          ..transactionId = id
          ..description = 'Great Value Milk'
          ..amount = 3.68
          ..type = LineItemType.item
          ..order = 0
          ..createdAt = DateTime.now());
        return id;
      });
      await reconciliationService.markBankStatementLinked(
        transactionId: txId,
        statementSource: 'checking.csv',
        rawDescriptor: 'WM SUPERCENTER',
        postedDate: DateTime(2026, 11, 21),
        alsoHasReceipt: true,
        existingMerchant: 'Walmart',
        existingDate: DateTime(2026, 11, 20),
      );
      await accountsService.upsertAccount(
        ownerName: 'Mom',
        ownerRelation: 'Parent',
        accountName: 'Discover Card',
        type: FinancialAccountType.creditCard,
        balance: 1400.0,
        aprPercent: 21.5,
      );

      final backup = BackupService(
        null,
        isar,
        barcodeService,
        reconciliationService,
        prefs,
        accountsService,
      );

      final outFile = File('${tempDir.path}/backup_test.json');
      final exported =
          await backup.exportFullBackupJson(share: false, outputDir: tempDir);
      await exported.copy(outFile.path);

      await backup.nuclearWipe();
      expect(await isar.transactionModels.count(), 0);
      expect(accountsService.getAccounts(), isEmpty);

      final restored =
          await backup.restoreFullBackupJson(outFile, clearExisting: false);
      expect(restored.transactionsRestored, 1);
      expect(restored.lineItemsRestored, 1);
      expect(restored.accountsRestored, 1);
      expect(accountsService.getAccounts().first.ownerName, 'Mom');
      expect(accountsService.getAccounts().first.aprPercent, closeTo(21.5, 0.01));

      final restoredTxs = await isar.transactionModels.where().findAll();
      expect(restoredTxs.length, 1);
      expect(reconciliationService.getLink(restoredTxs.first.id)?.isFullyReconciled,
          isTrue);
    });
  });

  group('AssistantService multi-person debt & payoff commands', () {
    test('adds family accounts & debts, updates balance, and gives payoff advice',
        () async {
      final r1 = await assistantService
          .handleRequest('Add my Chase checking balance \$3,500');
      expect(r1.text, contains('Chase Checking'));
      expect(r1.text, contains('3500.00'));

      final r2 = await assistantService
          .handleRequest("Add Sarah's Visa card \$2,400 at 24.9% APR");
      expect(r2.text, contains("Sarah's Visa Card"));
      expect(r2.text, contains('24.90% APR'));

      final r3 = await assistantService.handleRequest(
          "Add Mom's auto loan \$8,500 at 6.5% APR minimum \$220");
      expect(r3.text, contains("Mom's Auto Loan"));
      expect(r3.text, contains('6.50% APR'));

      final r4 = await assistantService
          .handleRequest('Update Chase checking balance to \$4,200');
      expect(r4.text, contains('4200.00'));

      final sarahQuery =
          await assistantService.handleRequest('How much debt does Sarah have?');
      expect(sarahQuery.text, contains('Sarah'));
      expect(sarahQuery.text, contains('2400.00'));

      final payoffQuery =
          await assistantService.handleRequest('What should I pay off first?');
      expect(payoffQuery.text, contains('Pay'));
      expect(payoffQuery.text, contains('24.90%'));

      final familyQuery = await assistantService
          .handleRequest('How much debt does family have?');
      expect(familyQuery.text, contains('Household'));
      expect(familyQuery.text, contains('10900.00'));
      expect(familyQuery.text, contains('Sarah'));
      expect(familyQuery.text, contains('Mom'));
    });

    test(
        'aggregates cross-store milk purchases by month and answers most frequently bought items',
        () async {
      final nov = DateTime(2026, 11, 20);
      final oct = DateTime(2026, 10, 10);

      await isar.writeTxn(() async {
        final txWal = await isar.transactionModels.put(TransactionModel()
          ..merchantName = 'Walmart'
          ..amount = 14.72
          ..date = nov
          ..kind = TransactionKind.expense
          ..origin = TransactionOrigin.imported
          ..hasLineItems = true
          ..createdAt = nov);
        final txFood = await isar.transactionModels.put(TransactionModel()
          ..merchantName = 'Foodtown'
          ..amount = 8.58
          ..date = nov
          ..kind = TransactionKind.expense
          ..origin = TransactionOrigin.imported
          ..hasLineItems = true
          ..createdAt = nov);
        final txOct = await isar.transactionModels.put(TransactionModel()
          ..merchantName = 'Walmart'
          ..amount = 5.47
          ..date = oct
          ..kind = TransactionKind.expense
          ..origin = TransactionOrigin.imported
          ..hasLineItems = true
          ..createdAt = oct);

        for (var i = 0; i < 4; i++) {
          await isar.receiptLineItemModels.put(ReceiptLineItemModel()
            ..transactionId = txWal
            ..description = 'Great Value Whole Milk'
            ..amount = 3.68
            ..type = LineItemType.item
            ..order = i
            ..createdAt = nov);
        }
        for (var i = 0; i < 2; i++) {
          await isar.receiptLineItemModels.put(ReceiptLineItemModel()
            ..transactionId = txFood
            ..description = 'Foodtown 2% Milk'
            ..amount = 4.29
            ..type = LineItemType.item
            ..order = i
            ..createdAt = nov);
        }
        await isar.receiptLineItemModels.put(ReceiptLineItemModel()
          ..transactionId = txOct
          ..description = 'Great Value Whole Milk'
          ..amount = 3.50
          ..type = LineItemType.item
          ..order = 0
          ..createdAt = oct);
        await isar.receiptLineItemModels.put(ReceiptLineItemModel()
          ..transactionId = txOct
          ..description = 'Organic Bananas'
          ..amount = 1.97
          ..type = LineItemType.item
          ..order = 1
          ..createdAt = oct);
        await isar.receiptLineItemModels.put(ReceiptLineItemModel()
          ..transactionId = txFood
          ..description = 'Thank you!'
          ..amount = 0.00
          ..type = LineItemType.item
          ..order = 99
          ..createdAt = nov);
      });

      final milkMonth = await assistantService.handleRequest(
        'How much did I spend on milk this month?',
        now: DateTime(2026, 11, 27),
      );
      expect(milkMonth.text, contains('**6**'));
      expect(milkMonth.text, contains('**Milk**'));
      expect(milkMonth.text, contains('23.30'));
      expect(milkMonth.text, contains('Foodtown'));
      expect(milkMonth.text, contains('Walmart'));
      expect(
        milkMonth.actions.any((a) => a.routeOrAction == 'action:products'),
        isTrue,
      );

      final frequent = await assistantService.handleRequest(
        'What do I buy most frequently?',
        now: DateTime(2026, 11, 27),
      );
      expect(frequent.text, contains('**Milk**'));
      expect(frequent.text, contains('**7x**'));
      expect(frequent.text, contains('Bananas'));
      expect(frequent.text, isNot(contains('Thank you!')));
      expect(
        frequent.actions.any((a) => a.routeOrAction == 'action:products'),
        isTrue,
      );
    });

    test(
        'adds income, one-time gains, and living expenses to accelerate debt payoff prediction and persists in backup',
        () async {
      await accountsService.upsertAccount(
        ownerName: 'Me',
        ownerRelation: 'Self',
        accountName: 'Sapphire Visa',
        type: FinancialAccountType.creditCard,
        balance: 6000.0,
        aprPercent: 24.0,
        minMonthlyPayment: 180.0,
      );

      final baselineOnly = accountsService.buildRecommendation();

      await accountsService.upsertIncomeOrGain(
        ownerName: 'Me',
        sourceName: 'Primary Salary',
        kind: IncomeSourceKind.salary,
        amount: 4500.0,
        frequency: IncomeFrequency.monthly,
      );
      await accountsService.upsertIncomeOrGain(
        ownerName: 'Me',
        sourceName: 'Stock Gain',
        kind: IncomeSourceKind.capitalGain,
        amount: 1200.0,
        frequency: IncomeFrequency.oneTime,
      );
      await accountsService.setMonthlyLivingExpenses(3500.0);

      final rec = accountsService.buildRecommendation();
      expect(rec.summary.recurringMonthlyIncome, closeTo(4500.0, 0.01));
      expect(rec.summary.oneTimeGainsTotal, closeTo(1200.0, 0.01));
      expect(rec.summary.monthlyNetSurplus, closeTo(1000.0, 0.01));
      expect(rec.incomeExtraMonthlyUsed, closeTo(820.0, 0.01));
      expect(rec.oneTimeGainsApplied, closeTo(1200.0, 0.01));
      expect(
        rec.activePlan.monthsToDebtFree,
        lessThan(baselineOnly.activePlan.monthsToDebtFree),
      );
      expect(
        rec.activePlan.totalInterestPaid,
        lessThan(baselineOnly.activePlan.totalInterestPaid),
      );

      // Assistant income/gain commands + payoff prediction
      final rInc = await assistantService
          .handleRequest('Add side hustle income \$400 monthly');
      expect(rInc.text, contains('Side Hustle'));
      expect(rInc.text, contains('4900'));

      final rGain =
          await assistantService.handleRequest('Add bonus gain \$500');
      expect(rGain.text, contains('500.00'));
      expect(rGain.text, contains('Predicted payoff'));

      final rAsk = await assistantService
          .handleRequest('How can I pay off my debt?');
      expect(rAsk.text, contains('Recurring income'));
      expect(rAsk.text, contains('Payoff prediction'));

      // Backup export & restore preserves income/gains & expenses
      final backup = BackupService(
        null,
        isar,
        barcodeService,
        reconciliationService,
        prefs,
        accountsService,
      );
      final outFile = File('${tempDir.path}/income_backup.json');
      final exported =
          await backup.exportFullBackupJson(share: false, outputDir: tempDir);
      await exported.copy(outFile.path);

      await backup.nuclearWipe();
      expect(accountsService.getIncomeAndGains(), isEmpty);

      final restored =
          await backup.restoreFullBackupJson(outFile, clearExisting: false);
      expect(restored.accountsRestored, 1);
      expect(restored.incomeEntriesRestored, 4);
      expect(accountsService.getIncomeAndGains().length, 4);
      expect(accountsService.monthlyLivingExpenses, closeTo(3500.0, 0.01));
    });

    test(
        'savings goals, local account transfers/payments, and passphrase-encrypted backups work end-to-end offline',
        () async {
      // 1. Add checking account & credit card debt
      final checking = await accountsService.upsertAccount(
        ownerName: 'Me',
        accountName: 'Main Checking',
        type: FinancialAccountType.checking,
        balance: 3000.0,
      );
      final card = await accountsService.upsertAccount(
        ownerName: 'Me',
        accountName: 'Sapphire Visa',
        type: FinancialAccountType.creditCard,
        balance: 1200.0,
        aprPercent: 21.0,
      );

      // 2. Create savings goal and contribute via Assistant
      final g1 = await assistantService
          .handleRequest('Add savings goal Emergency Fund \$5000');
      expect(g1.text, contains('Emergency Fund'));
      final g2 = await assistantService
          .handleRequest('Save \$750 toward Emergency Fund');
      expect(g2.text, contains('750.00'));
      expect(accountsService.getSavingsGoals().first.currentAmount,
          closeTo(750.0, 0.01));

      // 3. Transfer / pay credit card offline via Assistant and verify local balances update
      final tReply = await assistantService.handleRequest(
          'Transfer \$400 from Main Checking to Sapphire Visa');
      expect(tReply.text, contains('Main Checking'));
      expect(tReply.text, contains('Sapphire Visa'));
      expect(accountsService.findById(checking.id)!.balance,
          closeTo(2600.0, 0.01));
      expect(
          accountsService.findById(card.id)!.balance, closeTo(800.0, 0.01));

      // Transfer transaction is excluded from expense volume queries
      final txCount = await isar.transactionModels
          .filter()
          .kindEqualTo(TransactionKind.transfer)
          .count();
      expect(txCount, 1);

      // 4. Encrypted backup round-trip fails with wrong passphrase and succeeds with right passphrase
      final backup = BackupService(
        null,
        isar,
        barcodeService,
        reconciliationService,
        prefs,
        accountsService,
      );
      final encOut = File('${tempDir.path}/encrypted_v4.json');
      final exported = await backup.exportEncryptedBackupJson(
        passphrase: 'correct-horse-battery',
        share: false,
        outputDir: tempDir,
      );
      await exported.copy(encOut.path);
      expect(
          BackupService.isEncryptedBackupContent(await encOut.readAsString()),
          isTrue);

      await backup.nuclearWipe();
      expect(accountsService.getSavingsGoals(), isEmpty);

      await expectLater(
        backup.restoreFullBackupJson(
          encOut,
          passphrase: 'wrong-password',
        ),
        throwsException,
      );

      final restored = await backup.restoreFullBackupJson(
        encOut,
        passphrase: 'correct-horse-battery',
      );
      expect(restored.accountsRestored, 2);
      expect(restored.transactionsRestored, 1);
      expect(accountsService.getSavingsGoals().length, 1);
      expect(accountsService.getSavingsGoals().first.currentAmount,
          closeTo(750.0, 0.01));
    });

    test(
        'BackupService v5 bundles receipt photos, custom categories, rules, and verifies bytes cleanly',
        () async {
      final originalReceiptsDir =
          Directory('${tempDir.path}/orig_receipts');
      final restoredReceiptsDir =
          Directory('${tempDir.path}/restored_receipts');

      final customCat = CategoryModel()
        ..name = 'Pet Supplies'
        ..icon = 'pets'
        ..color = '#0E6B5C'
        ..isSystem = false
        ..order = 99
        ..isActive = true
        ..transactionCount = 0
        ..createdAt = DateTime(2026, 11, 20);
      late int customCatId;
      late int txId;
      await isar.writeTxn(() async {
        customCatId = await isar.categoryModels.put(customCat);
        final rule = MerchantNormalizationRuleModel()
          ..rawName = 'CHEWY COM *800'
          ..normalizedName = 'Chewy'
          ..confidence = 100
          ..isUserDefined = true
          ..isSystemRule = false
          ..usageCount = 2
          ..matchType = MatchType.contains
          ..createdAt = DateTime(2026, 11, 20);
        await isar.merchantNormalizationRuleModels.put(rule);

        final tx = TransactionModel()
          ..merchantName = 'Chewy'
          ..amount = 42.19
          ..date = DateTime(2026, 11, 22)
          ..createdAt = DateTime(2026, 11, 22)
          ..currency = 'USD'
          ..categoryId = customCatId
          ..category = 'Pet Supplies'
          ..hasLineItems = true;
        txId = await isar.transactionModels.put(tx);
      });

      final samplePhotoBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
      final persistedPath = await reconciliationService.persistReceiptImageBytes(
        samplePhotoBytes,
        txId,
        ext: '.jpg',
        receiptsDirOverride: originalReceiptsDir,
      );
      expect(persistedPath, isNotNull);
      await reconciliationService.markReceiptLinked(
        transactionId: txId,
        receiptMerchant: 'Chewy',
        receiptDate: DateTime(2026, 11, 22),
        receiptImagePath: persistedPath,
      );
      await accountsService.setDebtAllocationPercent(35.0);

      final groupingService = ProductGroupingService(prefs);
      await groupingService.setGroupOverride('oat carton 64oz', 'Custom Pantry');

      final backup = BackupService(
        null,
        isar,
        barcodeService,
        reconciliationService,
        prefs,
        accountsService,
      );

      final bundle = await backup.buildBackupFileBytes(
        passphrase: 'receipt-secret-99',
      );
      expect(bundle.fileName, startsWith('pennypilot_encrypted_'));
      expect(bundle.preview.isEncrypted, isTrue);
      expect(bundle.preview.transactionCount, 1);
      expect(bundle.preview.receiptPhotoCount, 1);

      final decodedStr = String.fromCharCodes(bundle.bytes);
      final inspected = await backup.inspectBackupContent(
        decodedStr,
        passphrase: 'receipt-secret-99',
      );
      expect(inspected.version, 5);
      expect(inspected.receiptPhotoCount, 1);
      expect(inspected.transactionCount, 1);

      // Simulate full uninstall/wipe including removing original receipts folder
      await backup.nuclearWipe();
      if (await originalReceiptsDir.exists()) {
        await originalReceiptsDir.delete(recursive: true);
      }
      await accountsService.setDebtAllocationPercent(null);
      await groupingService.clearAllOverrides();

      final restored = await backup.restoreFromBytes(
        bundle.bytes,
        passphrase: 'receipt-secret-99',
        receiptsDirOverride: restoredReceiptsDir,
      );
      expect(restored.transactionsRestored, 1);
      expect(restored.receiptPhotosRestored, 1);
      expect(restored.categoriesRestored, 1);
      expect(restored.rulesRestored, 1);
      expect(accountsService.customDebtAllocationPercent, closeTo(35.0, 0.01));

      groupingService.reload();
      expect(groupingService.groupFor('oat carton 64oz'), 'Custom Pantry');

      final restoredTxs = await isar.transactionModels.where().findAll();
      expect(restoredTxs.length, 1);
      final link = reconciliationService.getLink(restoredTxs.first.id);
      expect(link?.receiptImagePath, isNotNull);
      final recoveredPhoto = File(link!.receiptImagePath!);
      expect(await recoveredPhoto.exists(), isTrue);
      expect(await recoveredPhoto.readAsBytes(), equals(samplePhotoBytes));
    });
  });
}

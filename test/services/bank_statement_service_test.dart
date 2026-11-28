import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:pennypilot/src/data/local/database_service.dart';
import 'package:pennypilot/src/data/models/subscription_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/services/bank_statement_service.dart';
import 'package:pennypilot/src/services/categorization_service.dart';
import 'package:pennypilot/src/services/merchant_normalization_service.dart';
import 'package:pennypilot/src/services/subscription_intelligence_service.dart';

void main() {
  late Directory tempDir;
  late DatabaseService dbService;
  late Isar isar;
  late BankStatementService service;
  late SubscriptionIntelligenceService subService;

  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('pennypilot_stmt_test');
    dbService = DatabaseService(tempDir.path);
    isar = await dbService.db;
    final merchantService = MerchantNormalizationService(isar);
    final categorizationService = CategorizationService(isar);
    subService = SubscriptionIntelligenceService(isar, categorizationService);
    service = BankStatementService(
      isar,
      merchantService,
      categorizationService,
      subService,
    );
  });

  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('BankStatementService', () {
    test(
        'parses checking CSV, separates monthly expenditure & income, detects subscriptions, and commits safely',
        () async {
      const csv = '''
Account Summary: Checking ****1234
Statement Period: Oct 2026 - Nov 2026

Posting Date,Description,Amount
10/01/2026,ACME PAYROLL DIRECT DEPOSIT,3000.00
10/05/2026,NETFLIX.COM *800123,-15.99
10/10/2026,LOCAL GYM MEMBERSHIP,-45.00
10/15/2026,TRADER JOE'S #123,-52.40
11/01/2026,ACME PAYROLL DIRECT DEPOSIT,3000.00
11/05/2026,NETFLIX.COM *800123,-15.99
11/10/2026,LOCAL GYM MEMBERSHIP,-45.00
11/20/2026,WHOLE FOODS MARKET,-64.10
''';

      final parsed = await service.parseCsvText(
        csv,
        sourceName: 'checking_oct_nov.csv',
      );

      expect(parsed.entries.length, 8);
      expect(parsed.totalExpenditure, closeTo(238.48, 0.01));
      expect(parsed.totalIncome, closeTo(6000.00, 0.01));
      expect(parsed.monthlySummaries.length, 2);

      // Ordered newest month first (Nov 2026 then Oct 2026)
      final nov = parsed.monthlySummaries[0];
      final oct = parsed.monthlySummaries[1];
      expect(nov.month, DateTime(2026, 11, 1));
      expect(nov.expenditure, closeTo(125.09, 0.01));
      expect(nov.income, closeTo(3000.00, 0.01));
      expect(nov.subscriptionExpenditure, closeTo(60.99, 0.01));

      expect(oct.month, DateTime(2026, 10, 1));
      expect(oct.expenditure, closeTo(113.39, 0.01));
      expect(oct.subscriptionExpenditure, closeTo(60.99, 0.01));

      // Netflix + Local Gym detected; Payroll Direct Deposit must NOT be detected as subscription
      expect(parsed.detectedSubscriptions.length, 2);
      expect(parsed.totalMonthlySubscriptions, closeTo(60.99, 0.01));
      expect(
        parsed.detectedSubscriptions.map((s) => s.serviceName.toLowerCase()),
        containsAll(['netflix', 'local gym membership']),
      );

      final commit = await service.commitImport(parsed);
      expect(commit.importedTransactions, 8);
      expect(commit.savedSubscriptions, 2);
      expect(await isar.transactionModels.count(), 8);

      final subsInDb = await isar.subscriptionModels.where().findAll();
      expect(subsInDb.length, 2);
      expect(
        subsInDb.any((s) => s.serviceName.toLowerCase().contains('payroll')),
        isFalse,
      );

      // Re-importing same CSV flags duplicates cleanly
      final reParsed = await service.parseCsvText(
        csv,
        sourceName: 'checking_oct_nov.csv',
      );
      expect(reParsed.duplicateCount, 8);
      expect(reParsed.entries.every((e) => !e.selected), isTrue);
    });

    test('parses semicolon CSV with Debit and Credit columns', () async {
      const csv = '''
Date;Merchant;Debit;Credit;Currency
2026-11-02;Spotify USA;11.99;;USD
2026-11-12;Coffee Shop;5.50;;USD
2026-11-15;Client Refund;;25.00;USD
''';

      final parsed = await service.parseCsvText(csv, sourceName: 'eu_bank.csv');

      expect(parsed.entries.length, 3);
      expect(parsed.totalExpenditure, closeTo(17.49, 0.01));
      expect(parsed.totalIncome, closeTo(25.00, 0.01));
      expect(parsed.detectedSubscriptions.length, 1);
      expect(parsed.detectedSubscriptions.first.serviceName, 'Spotify');
      expect(parsed.detectedSubscriptions.first.monthlyEquivalent,
          closeTo(11.99, 0.01));
    });

    test('parses OCR / text statement rows and ignores balance summary lines',
        () async {
      const statementText = '''
Statement Period: November 1 - November 30, 2026
Beginning Balance        \$2,500.00
11/03 APPLE.COM/BILL        -9.99
11/12 TRADER JOE'S         -18.33
11/18 CHATGPT SUBSCR       -20.00
11/25 PAYROLL DEPOSIT    +1500.00 CR
Ending Balance           \$3,951.68
''';

      final parsed = await service.parseStatementText(
        statementText,
        sourceName: 'nov_statement.pdf',
        sourceFormat: 'PDF Bank Statement (OCR)',
      );

      expect(parsed.entries.length, 4);
      expect(parsed.totalExpenditure, closeTo(48.32, 0.01));
      expect(parsed.totalIncome, closeTo(1500.00, 0.01));
      expect(parsed.detectedSubscriptions.length, 2);
      expect(parsed.totalMonthlySubscriptions, closeTo(29.99, 0.01));
    });
  });
}

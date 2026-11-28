import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:isar/isar.dart';
import 'package:pennypilot/src/data/local/database_service.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/services/assistant_service.dart';
import 'package:pennypilot/src/services/bank_statement_service.dart';
import 'package:pennypilot/src/services/barcode_product_service.dart';
import 'package:pennypilot/src/services/budget_service.dart';
import 'package:pennypilot/src/services/categorization_service.dart';
import 'package:pennypilot/src/services/merchant_normalization_service.dart';
import 'package:pennypilot/src/services/receipt_extraction_service.dart';
import 'package:pennypilot/src/services/subscription_intelligence_service.dart';
import 'package:pennypilot/src/services/transaction_reconciliation_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tempDir;
  late DatabaseService dbService;
  late Isar isar;
  late BarcodeProductService barcodeService;
  late ReceiptExtractionService receiptService;
  late AssistantService assistantService;
  late BankStatementService bankService;
  late TransactionReconciliationService reconciliationService;
  late BudgetService budgetService;

  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final mockHttp = MockClient((request) async {
      if (request.url.host == 'world.openfoodfacts.org' &&
          request.url.path.contains('049000028904')) {
        return http.Response(
          jsonEncode({
            'status': 1,
            'product': {
              'product_name': 'Coca-Cola Classic 12 Pack',
              'brands': 'Coca-Cola',
              'categories': 'Beverages',
            },
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'status': 0}), 200);
    });

    tempDir = await Directory.systemTemp.createTemp('pennypilot_assistant_test');
    dbService = DatabaseService(tempDir.path);
    isar = await dbService.db;

    final merchantService = MerchantNormalizationService(isar);
    final catService = CategorizationService(isar);
    await catService.initializeDefaultCategories();
    final subService = SubscriptionIntelligenceService(isar, catService);
    barcodeService = BarcodeProductService(prefs, mockHttp);
    reconciliationService = TransactionReconciliationService(prefs);
    budgetService = BudgetService(isar);
    receiptService =
        ReceiptExtractionService(merchantService, null, barcodeService);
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
      budgetService,
      reconciliationService,
    );
  });

  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Walmart Receipt Itemization, Barcode Lookup & Assistant Bot', () {
    test(
        'itemizes Walmart receipt, resolves known UPC, flags unknowns, and bot identifies them in DB',
        () async {
      const walmartOcr = '''
WALMART SUPERCENTER
11/26/2026
COCA COLA 12PK   049000028904 F   6.48 X
EQ BTY CLNSR     068113145678 N   5.97
GV WHL MLK       007874212345 F   3.68
SUBTOTAL                         16.13
TAX 1                             0.44
TOTAL                            16.57
''';

      final parsed = await receiptService.extractReceiptFromOCRText(walmartOcr);

      expect(parsed.totalAmount, 16.57);
      expect(parsed.subtotalAmount, 16.13);
      expect(parsed.taxAmount, 0.44);
      expect(parsed.lineItems.length, 3);

      expect(parsed.lineItems[0].description, contains('Coca-Cola Classic 12 Pack'));
      expect(parsed.lineItems[0].barcode, '049000028904');
      expect(parsed.lineItems[0].needsIdentification, isFalse);

      expect(parsed.lineItems[1].barcode, '068113145678');
      expect(parsed.lineItems[1].needsIdentification, isTrue);

      expect(parsed.lineItems[2].barcode, '007874212345');
      expect(parsed.lineItems[2].needsIdentification, isTrue);

      // Persist Walmart receipt + all line items + barcode metadata
      final savedIds = <({int id, LineItemData data})>[];
      await isar.writeTxn(() async {
        final txId = await isar.transactionModels.put(TransactionModel()
          ..merchantName = 'Walmart'
          ..rawMerchantName = parsed.rawMerchantName
          ..amount = parsed.totalAmount
          ..subtotalAmount = parsed.subtotalAmount
          ..taxAmount = parsed.taxAmount
          ..date = parsed.date
          ..kind = TransactionKind.expense
          ..origin = TransactionOrigin.imported
          ..hasLineItems = true
          ..createdAt = DateTime.now());

        for (final item in parsed.lineItems) {
          final id = await isar.receiptLineItemModels.put(ReceiptLineItemModel()
            ..transactionId = txId
            ..description = item.description
            ..amount = item.amount
            ..type = item.type
            ..order = item.order
            ..createdAt = DateTime.now());
          savedIds.add((id: id, data: item));
        }
      });

      for (final s in savedIds) {
        await barcodeService.saveLineItemMetadata(
          s.id,
          LineItemMetadata(
            barcode: s.data.barcode,
            rawDescription: s.data.rawDescription,
            needsIdentification: s.data.needsIdentification,
            resolvedBy: s.data.resolvedBy,
          ),
        );
      }

      // Ask bot to show unidentified items
      final listReply =
          await assistantService.handleRequest('Show unidentified items');
      expect(listReply.text, contains('068113145678'));
      expect(listReply.text, contains('007874212345'));

      // Tell bot #1 and teach second barcode
      final teach1 = await assistantService
          .handleRequest('#1 was Equate Beauty Facial Cleanser');
      expect(teach1.text, contains('Equate Beauty Facial Cleanser'));

      final teach2 = await assistantService
          .handleRequest('barcode 007874212345 is Great Value Whole Milk');
      expect(teach2.text, contains('Great Value Whole Milk'));

      // Verify remaining unidentified items is now 0
      final afterList =
          await assistantService.handleRequest('Show unidentified items');
      expect(afterList.text, contains('All saved receipt items look identified'));

      // Ask bot what was bought at Walmart
      final itemsReply =
          await assistantService.handleRequest('What did I buy at Walmart?');
      expect(itemsReply.text, contains('Coca-Cola Classic 12 Pack'));
      expect(itemsReply.text, contains('Equate Beauty Facial Cleanser'));
      expect(itemsReply.text, contains('Great Value Whole Milk'));

      // Ask bot to add an expense
      final addReply =
          await assistantService.handleRequest('Add expense \$14.25 at Target');
      expect(addReply.text, contains('Target'));
      expect(await isar.transactionModels.count(), 2);

      // Cross-receipt itemized item query
      final cokeSpend = await assistantService
          .handleRequest('How much did I spend on Coca-Cola?');
      expect(cokeSpend.text, contains('6.48'));

      // Set & check budget via Assistant
      final setBudget =
          await assistantService.handleRequest('Set Groceries budget \$400');
      expect(setBudget.text, contains('400.00'));
      final budgetCheck =
          await assistantService.handleRequest('Am I over budget?');
      expect(budgetCheck.text, contains('Groceries'));

      // Recategorize merchant via Assistant
      final recat = await assistantService
          .handleRequest('Change Target category to Shopping');
      expect(recat.text, contains('Shopping'));

      // Delete last expense via Assistant
      final delLast =
          await assistantService.handleRequest('Delete my last expense');
      expect(delLast.text, contains('Target'));
      expect(await isar.transactionModels.count(), 1);
    });

    test(
        r'links $13.53 bank statement transaction and matching receipt bidirectionally without duplicating',
        () async {
      // Case 1: Bank statement imported first ($13.53 posted Nov 27 as POS DEBIT WM SUPERCENTER)
      const csv = '''
Date,Description,Amount
2026-11-27,POS DEBIT WM SUPERCENTER #4521,-13.53
''';
      final parsedBank =
          await bankService.parseCsvText(csv, sourceName: 'checking.csv');
      final commit1 = await bankService.commitImport(parsedBank);
      expect(commit1.importedTransactions, 1);
      expect(await isar.transactionModels.count(), 1);

      // Now scan matching $13.53 Walmart receipt dated Nov 26 (1 day earlier)
      final receiptDate = DateTime(2026, 11, 26);
      final matchesForReceipt = await reconciliationService.findMatchesForReceipt(
        isar: isar,
        date: receiptDate,
        amount: 13.53,
        merchantName: 'Walmart',
        rawMerchantName: 'WALMART SUPERCENTER',
      );
      expect(matchesForReceipt, isNotEmpty);
      expect(matchesForReceipt.first.kind, TransactionMatchKind.bankTransaction);

      final linkRes = await reconciliationService.linkScannedReceiptToExisting(
        isar: isar,
        targetTransactionId: matchesForReceipt.first.transaction.id,
        merchantName: 'Walmart',
        rawMerchantName: 'WALMART SUPERCENTER',
        totalAmount: 13.53,
        subtotalAmount: 12.75,
        taxAmount: 0.78,
        receiptDate: receiptDate,
        lineItems: [
          ReceiptLineItemModel()
            ..description = 'Great Value Whole Milk'
            ..amount = 3.68
            ..type = LineItemType.item
            ..order = 0
            ..createdAt = DateTime.now(),
          ReceiptLineItemModel()
            ..description = 'Equate Beauty Cleanser'
            ..amount = 9.07
            ..type = LineItemType.item
            ..order = 1
            ..createdAt = DateTime.now(),
        ],
      );

      // Still only 1 transaction of $13.53, now fully reconciled & itemized
      expect(await isar.transactionModels.count(), 1);
      final linkedTx = await isar.transactionModels.get(linkRes.transactionId);
      expect(linkedTx?.hasLineItems, isTrue);
      expect(linkedTx?.amount, 13.53);
      final link = reconciliationService.getLink(linkRes.transactionId);
      expect(link?.isFullyReconciled, isTrue);
      expect(link?.hasBankStatementLink, isTrue);
      expect(link?.hasReceiptLink, isTrue);

      final recReport =
          await assistantService.handleRequest('Show linked receipts');
      expect(
          recReport.text, contains('**Reconciled (Receipt + Bank Statement)**: 1'));

      // Case 2: Clear DB and test reverse order — Receipt uploaded FIRST, then bank statement
      await isar.writeTxn(() async {
        await isar.transactionModels.clear();
        await isar.receiptLineItemModels.clear();
      });
      await reconciliationService.clearAll();

      late int receiptOnlyTxId;
      await isar.writeTxn(() async {
        receiptOnlyTxId = await isar.transactionModels.put(TransactionModel()
          ..merchantName = 'Walmart'
          ..rawMerchantName = 'WALMART SUPERCENTER'
          ..amount = 13.53
          ..subtotalAmount = 12.75
          ..taxAmount = 0.78
          ..date = DateTime(2026, 11, 26)
          ..kind = TransactionKind.expense
          ..origin = TransactionOrigin.imported
          ..hasLineItems = true
          ..createdAt = DateTime.now());
        await isar.receiptLineItemModels.put(ReceiptLineItemModel()
          ..transactionId = receiptOnlyTxId
          ..description = 'Great Value Whole Milk'
          ..amount = 12.75
          ..type = LineItemType.item
          ..order = 0
          ..createdAt = DateTime.now());
      });

      final parsedBankAfter =
          await bankService.parseCsvText(csv, sourceName: 'checking.csv');
      expect(parsedBankAfter.entries.length, 1);
      expect(parsedBankAfter.entries.first.matchType,
          BankEntryMatchType.linksToReceipt);
      expect(parsedBankAfter.entries.first.matchedTransactionId, receiptOnlyTxId);
      expect(parsedBankAfter.entries.first.selected, isTrue);
      expect(parsedBankAfter.totalExpenditure, closeTo(13.53, 0.01));

      final commit2 = await bankService.commitImport(parsedBankAfter);
      expect(commit2.importedTransactions, 0);
      expect(commit2.linkedTransactions, 1);
      expect(await isar.transactionModels.count(), 1);
      expect(reconciliationService.getLink(receiptOnlyTxId)?.isFullyReconciled,
          isTrue);
      expect(
          await isar.receiptLineItemModels
              .filter()
              .transactionIdEqualTo(receiptOnlyTxId)
              .count(),
          1);

      // Re-importing the exact same CSV now skips as duplicate statement row
      final reImport =
          await bankService.parseCsvText(csv, sourceName: 'checking.csv');
      expect(reImport.entries.first.matchType,
          BankEntryMatchType.duplicateStatementRow);
      expect(reImport.entries.first.isDuplicate, isTrue);
      expect(reImport.entries.first.selected, isFalse);
    });
  });
}

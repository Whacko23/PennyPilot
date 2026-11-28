import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pennypilot/src/data/models/budget_model.dart';
import 'package:pennypilot/src/data/models/category_model.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/data/models/subscription_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/budget_provider.dart';
import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/providers/theme_provider.dart';
import 'package:pennypilot/src/presentation/screens/accounts/accounts_debt_screen.dart';
import 'package:pennypilot/src/presentation/screens/budgets/budgets_screen.dart';
import 'package:pennypilot/src/presentation/screens/settings/wallet_tap_setup_screen.dart';
import 'package:pennypilot/src/services/budget_service.dart';
import 'package:pennypilot/src/services/wallet_tap_service.dart';
import 'package:pennypilot/src/presentation/screens/transactions/add_transaction_sheet.dart';
import 'package:pennypilot/src/presentation/screens/transactions/bank_statement_import_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/products_list_screen.dart';
import 'package:pennypilot/src/presentation/widgets/scanner/line_item_editor_dialog.dart';
import 'package:pennypilot/src/services/accounts_debt_service.dart';
import 'package:pennypilot/src/services/bank_statement_service.dart';
import 'package:pennypilot/src/services/barcode_product_service.dart';
import 'package:pennypilot/src/services/currency_api_service.dart';
import 'package:pennypilot/src/services/product_grouping_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubBankStatementService implements BankStatementService {
  @override
  Future<BankStatementParseResult> parseCsvText(
    String csvContent, {
    String sourceName = 'statement.csv',
    String defaultCurrency = 'USD',
    bool? positiveAmountsAreExpenses,
  }) async {
    return BankStatementParseResult(
      sourceName: sourceName,
      sourceFormat: 'CSV Statement',
      entries: [
        BankStatementEntry(
          date: DateTime(2026, 11, 15),
          rawDescription: 'NETFLIX',
          merchantName: 'Netflix',
          amount: 15.99,
          kind: TransactionKind.expense,
          categoryName: 'Entertainment',
          isSubscription: true,
          subscriptionFrequency: SubscriptionFrequency.monthly,
        ),
        BankStatementEntry(
          date: DateTime(2026, 11, 20),
          rawDescription: 'WALMART',
          merchantName: 'Walmart',
          amount: 42.10,
          kind: TransactionKind.expense,
          categoryName: 'Groceries',
        ),
      ],
      detectedSubscriptions: const [],
      monthlySummaries: [
        MonthlyExpenditureSummary(
          month: DateTime(2026, 11, 1),
          expenditure: 58.09,
          income: 0.0,
          subscriptionExpenditure: 15.99,
          transactionCount: 2,
          categoryBreakdown: const {'Entertainment': 15.99, 'Groceries': 42.10},
        ),
      ],
      totalExpenditure: 58.09,
      totalIncome: 0.0,
      totalMonthlySubscriptions: 15.99,
      duplicateCount: 0,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'currency_code': 'USD',
      'has_completed_onboarding': true,
    });
    prefs = await SharedPreferences.getInstance();
  });

  testWidgets(
      'BankStatementImportScreen Paste Text / CSV closes cleanly without _dependents.isEmpty error',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          bankStatementServiceProvider
              .overrideWithValue(_StubBankStatementService()),
          transactionsProvider
              .overrideWith((_) => Stream.value(const <TransactionModel>[])),
          subscriptionsProvider
              .overrideWith((_) => Stream.value(const <SubscriptionModel>[])),
        ],
        child: const MaterialApp(
          home: BankStatementImportScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Paste Text / CSV'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).last,
      'Date,Description,Amount\n2026-11-15,Netflix,-15.99\n2026-11-20,Walmart,-42.10',
    );
    await tester.tap(find.text('Analyze'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Import 2 Transaction(s)'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('Transactions (2)'),
      250.0,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Transactions (2)'), findsOneWidget);
  });

  testWidgets(
      'showLineItemEditorDialog disposes controllers safely after Save',
      (tester) async {
    LineItemEditorResult? result;
    final barcodeService = BarcodeProductService(prefs);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await showLineItemEditorDialog(
                  context: ctx,
                  barcodeService: barcodeService,
                  title: 'Edit Item',
                  initialDescription: 'EQ BTY CLNSR',
                  initialAmount: 5.97,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(result?.description, 'EQ BTY CLNSR');
    expect(result?.amount, closeTo(5.97, 0.01));
  });

  testWidgets(
      'AccountsDebtScreen displays family filters, weighted APR, and payoff strategies cleanly',
      (tester) async {
    final accountsService = AccountsDebtService(prefs);
    await accountsService.upsertAccount(
      ownerName: 'Me',
      ownerRelation: 'Self',
      accountName: 'Chase Checking',
      type: FinancialAccountType.checking,
      balance: 4000,
    );
    await accountsService.upsertAccount(
      ownerName: 'Sarah',
      ownerRelation: 'Spouse',
      accountName: 'Sapphire Card',
      type: FinancialAccountType.creditCard,
      balance: 2000,
      aprPercent: 24.5,
      creditLimit: 5000,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          accountsDebtServiceProvider.overrideWith((_) => accountsService),
        ],
        child: const MaterialApp(
          home: AccountsDebtScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('All Household'), findsOneWidget);
    expect(find.text('Sarah'), findsWidgets);
    expect(find.text('24.50%'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining("Pay Sarah's Sapphire Card first"),
      200.0,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining("Pay Sarah's Sapphire Card first"), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Snowball'),
      200.0,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Snowball'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Snowball'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test('CurrencyApiService returns cached or offline fallback rates in local-only mode',
      () async {
    final service = CurrencyApiService(prefs);
    final rates = await service.getExchangeRates(localOnly: true);
    expect(rates['USD'], 1.0);
    expect(rates['EUR'], closeTo(0.92, 0.01));
    expect(rates['GBP'], isA<num>());
  });

  testWidgets(
      'AddTransactionSheet renders usable form even when exchangeRatesProvider errors offline',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          exchangeRatesProvider.overrideWith(
            (_) => Stream<Map<String, dynamic>>.error(
              Exception('Offline test error'),
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: AddTransactionSheet(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Amount'), findsOneWidget);
    expect(find.text('Save Transaction'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('buildProductCatalog groups purchases, calculates spend, and tracks UPC/Needs ID',
      () async {
    final barcodeService = BarcodeProductService(prefs);
    await barcodeService.saveLineItemMetadata(
      101,
      const LineItemMetadata(
        barcode: '049000042566',
        rawDescription: 'COCA COLA ZERO',
        needsIdentification: false,
        resolvedBy: 'user',
      ),
    );
    await barcodeService.saveLineItemMetadata(
      103,
      const LineItemMetadata(
        barcode: '078742012345',
        rawDescription: 'GV CHDR CHZ',
        needsIdentification: true,
      ),
    );

    final tx1 = TransactionModel()
      ..id = 10
      ..merchantName = 'Walmart'
      ..amount = 11.45
      ..date = DateTime(2026, 11, 20)
      ..currency = 'USD'
      ..kind = TransactionKind.expense
      ..origin = TransactionOrigin.imported
      ..extractionConfidence = ConfidenceLevel.high
      ..createdAt = DateTime(2026, 11, 20)
      ..updatedAt = DateTime(2026, 11, 20);
    final tx2 = TransactionModel()
      ..id = 11
      ..merchantName = 'Target'
      ..amount = 5.49
      ..date = DateTime(2026, 11, 25)
      ..currency = 'USD'
      ..kind = TransactionKind.expense
      ..origin = TransactionOrigin.imported
      ..extractionConfidence = ConfidenceLevel.high
      ..createdAt = DateTime(2026, 11, 25)
      ..updatedAt = DateTime(2026, 11, 25);

    final li1 = ReceiptLineItemModel()
      ..id = 101
      ..transactionId = 10
      ..description = 'Coca-Cola Zero Sugar'
      ..amount = 4.98
      ..type = LineItemType.item
      ..order = 0
      ..createdAt = DateTime(2026, 11, 20);
    final li2 = ReceiptLineItemModel()
      ..id = 102
      ..transactionId = 11
      ..description = 'Coca-Cola Zero Sugar'
      ..amount = 5.49
      ..type = LineItemType.item
      ..order = 0
      ..createdAt = DateTime(2026, 11, 25);
    final li3 = ReceiptLineItemModel()
      ..id = 103
      ..transactionId = 10
      ..description = 'GV CHDR CHZ'
      ..amount = 6.47
      ..type = LineItemType.item
      ..order = 1
      ..createdAt = DateTime(2026, 11, 20);

    final summary = buildProductCatalog(
      lineItems: [li1, li2, li3],
      transactions: [tx1, tx2],
      barcodeService: barcodeService,
      sort: ProductCatalogSort.mostSpent,
    );

    expect(summary.uniqueProducts, 2);
    expect(summary.totalItemCount, 3);
    expect(summary.totalItemSpend, closeTo(16.94, 0.01));
    expect(summary.needsIdCount, 1);

    final coke = summary.productGroups.first;
    expect(coke.displayName, 'Coca-Cola Zero Sugar');
    expect(coke.purchaseCount, 2);
    expect(coke.totalSpent, closeTo(10.47, 0.01));
    expect(coke.stores, ['Target', 'Walmart']);
    expect(coke.primaryBarcode, '049000042566');

    final filteredNeedsId = buildProductCatalog(
      lineItems: [li1, li2, li3],
      transactions: [tx1, tx2],
      barcodeService: barcodeService,
      filter: ProductCatalogFilter.needsId,
    );
    expect(filteredNeedsId.uniqueProducts, 1);
    expect(filteredNeedsId.productGroups.first.displayName, 'GV CHDR CHZ');
  });

  testWidgets(
      'ProductsListScreen renders grouped products, UPC tags, and By Receipt mode',
      (tester) async {
    final barcodeService = BarcodeProductService(prefs);
    await barcodeService.saveLineItemMetadata(
      201,
      const LineItemMetadata(
        barcode: '049000042566',
        rawDescription: 'COCA COLA ZERO',
        needsIdentification: false,
        resolvedBy: 'user',
      ),
    );

    final tx = TransactionModel()
      ..id = 20
      ..merchantName = 'Walmart'
      ..amount = 8.45
      ..date = DateTime(2026, 11, 26)
      ..currency = 'USD'
      ..kind = TransactionKind.expense
      ..origin = TransactionOrigin.imported
      ..extractionConfidence = ConfidenceLevel.high
      ..hasLineItems = true
      ..createdAt = DateTime(2026, 11, 26)
      ..updatedAt = DateTime(2026, 11, 26);

    final items = [
      ReceiptLineItemModel()
        ..id = 201
        ..transactionId = 20
        ..description = 'Coca-Cola Zero Sugar'
        ..amount = 4.98
        ..type = LineItemType.item
        ..order = 0
        ..createdAt = DateTime(2026, 11, 26),
      ReceiptLineItemModel()
        ..id = 202
        ..transactionId = 20
        ..description = 'Organic Bananas'
        ..amount = 3.47
        ..type = LineItemType.item
        ..order = 1
        ..createdAt = DateTime(2026, 11, 26),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          barcodeProductServiceProvider.overrideWithValue(barcodeService),
          transactionsProvider.overrideWith((_) => Stream.value([tx])),
          allLineItemsProvider.overrideWith((_) => Stream.value(items)),
        ],
        child: const MaterialApp(
          home: ProductsListScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Product Lists'), findsOneWidget);
    expect(find.text('Coca-Cola Zero Sugar'), findsOneWidget);
    expect(find.text('Organic Bananas'), findsOneWidget);
    expect(find.textContaining('049000042566'), findsOneWidget);

    await tester.tap(find.text('By Receipt'));
    await tester.pumpAndSettle();

    expect(find.text('Walmart'), findsOneWidget);
    expect(find.textContaining('2 item(s)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
      'ProductGroupingService and buildProductCatalog merge cross-store Milk variants, filter noise, and honor timeframes',
      () async {
    expect(
        ProductGroupingService.isLikelyProductDescription('Thank you!'), isFalse);
    expect(ProductGroupingService.isLikelyProductDescription(r'$3.99'), isFalse);
    expect(
      ProductGroupingService.isLikelyProductDescription('Great Value Whole Milk'),
      isTrue,
    );

    final groupingService = ProductGroupingService(prefs);
    expect(groupingService.groupFor('Great Value Whole Milk'), 'Milk');
    expect(groupingService.groupFor('Foodtown 2% Milk'), 'Milk');
    expect(groupingService.groupFor('GV WHL MLK'), 'Milk');
    expect(groupingService.groupFor('Hershey Milk Chocolate Bar'),
        'Chocolate & Candy');

    await groupingService.setGroupOverride('Dairy Barn Drink', 'Milk');
    final reloaded = ProductGroupingService(prefs);
    expect(reloaded.groupFor('Dairy Barn Drink'), 'Milk');

    final barcodeService = BarcodeProductService(prefs);
    final nov1 = DateTime(2026, 11, 2);
    final nov2 = DateTime(2026, 11, 15);
    final oct = DateTime(2026, 10, 12);

    final txs = [
      TransactionModel()
        ..id = 30
        ..merchantName = 'Walmart'
        ..amount = 20.0
        ..date = nov1
        ..currency = 'USD'
        ..kind = TransactionKind.expense
        ..origin = TransactionOrigin.imported
        ..extractionConfidence = ConfidenceLevel.high
        ..createdAt = nov1
        ..updatedAt = nov1,
      TransactionModel()
        ..id = 31
        ..merchantName = 'Foodtown'
        ..amount = 12.0
        ..date = nov2
        ..currency = 'USD'
        ..kind = TransactionKind.expense
        ..origin = TransactionOrigin.imported
        ..extractionConfidence = ConfidenceLevel.high
        ..createdAt = nov2
        ..updatedAt = nov2,
      TransactionModel()
        ..id = 32
        ..merchantName = 'Walmart'
        ..amount = 5.0
        ..date = oct
        ..currency = 'USD'
        ..kind = TransactionKind.expense
        ..origin = TransactionOrigin.imported
        ..extractionConfidence = ConfidenceLevel.high
        ..createdAt = oct
        ..updatedAt = oct,
    ];

    ReceiptLineItemModel mkItem(int id, int txId, String desc, double amt, DateTime dt) =>
        ReceiptLineItemModel()
          ..id = id
          ..transactionId = txId
          ..description = desc
          ..amount = amt
          ..type = LineItemType.item
          ..order = id
          ..createdAt = dt;

    final items = [
      mkItem(301, 30, 'Great Value Whole Milk', 3.68, nov1),
      mkItem(302, 30, 'Great Value Whole Milk', 3.68, nov1),
      mkItem(303, 30, 'Great Value Whole Milk', 3.68, nov1),
      mkItem(304, 30, 'Great Value Whole Milk', 3.68, nov1),
      mkItem(305, 31, 'Foodtown 2% Milk', 4.29, nov2),
      mkItem(306, 31, 'Foodtown 2% Milk', 4.29, nov2),
      mkItem(307, 32, 'Great Value Whole Milk', 3.50, oct),
      mkItem(308, 30, 'Thank you!', 0.00, nov1),
      mkItem(309, 30, r'$3.99', 3.99, nov1),
    ];

    final allTime = buildProductCatalog(
      lineItems: items,
      transactions: txs,
      barcodeService: barcodeService,
      groupingService: reloaded,
      sort: ProductCatalogSort.mostBought,
      timeframe: ProductTimeframe.allTime,
      now: DateTime(2026, 11, 27),
    );
    expect(allTime.uniqueStaples, 1);
    expect(allTime.itemGroups.first.displayName, 'Milk');
    expect(allTime.itemGroups.first.purchaseCount, 7);
    expect(allTime.totalItemCount, 7);

    final thisMonth = buildProductCatalog(
      lineItems: items,
      transactions: txs,
      barcodeService: barcodeService,
      groupingService: reloaded,
      sort: ProductCatalogSort.mostBought,
      timeframe: ProductTimeframe.thisMonth,
      now: DateTime(2026, 11, 27),
    );
    expect(thisMonth.uniqueStaples, 1);
    final milkMonth = thisMonth.itemGroups.first;
    expect(milkMonth.displayName, 'Milk');
    expect(milkMonth.purchaseCount, 6);
    expect(milkMonth.totalSpent, closeTo(23.30, 0.01));
    expect(milkMonth.stores, ['Foodtown', 'Walmart']);
    expect(milkMonth.variants, ['Foodtown 2% Milk', 'Great Value Whole Milk']);
  });

  testWidgets(
      'ProductsListScreen displays canonical Milk rollup with count, switches Exact mode, and opens group editor safely',
      (tester) async {
    final groupingService = ProductGroupingService(prefs);
    final now = DateTime.now();
    final tx1 = TransactionModel()
      ..id = 40
      ..merchantName = 'Walmart'
      ..amount = 14.72
      ..date = now
      ..currency = 'USD'
      ..kind = TransactionKind.expense
      ..origin = TransactionOrigin.imported
      ..extractionConfidence = ConfidenceLevel.high
      ..hasLineItems = true
      ..createdAt = now
      ..updatedAt = now;
    final tx2 = TransactionModel()
      ..id = 41
      ..merchantName = 'Foodtown'
      ..amount = 8.58
      ..date = now
      ..currency = 'USD'
      ..kind = TransactionKind.expense
      ..origin = TransactionOrigin.imported
      ..extractionConfidence = ConfidenceLevel.high
      ..hasLineItems = true
      ..createdAt = now
      ..updatedAt = now;

    ReceiptLineItemModel item(int id, int txId, String desc, double amt) =>
        ReceiptLineItemModel()
          ..id = id
          ..transactionId = txId
          ..description = desc
          ..amount = amt
          ..type = LineItemType.item
          ..order = id
          ..createdAt = now;

    final items = [
      item(401, 40, 'Great Value Whole Milk', 3.68),
      item(402, 40, 'Great Value Whole Milk', 3.68),
      item(403, 40, 'Great Value Whole Milk', 3.68),
      item(404, 40, 'Great Value Whole Milk', 3.68),
      item(405, 41, 'Foodtown 2% Milk', 4.29),
      item(406, 41, 'Foodtown 2% Milk', 4.29),
      item(407, 41, 'Thank you!', 0.00),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          productGroupingServiceProvider.overrideWith((_) => groupingService),
          transactionsProvider.overrideWith((_) => Stream.value([tx1, tx2])),
          allLineItemsProvider.overrideWith((_) => Stream.value(items)),
        ],
        child: const MaterialApp(
          home: ProductsListScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Milk'), findsOneWidget);
    expect(find.text('6x'), findsOneWidget);
    expect(find.text('Thank you!'), findsNothing);
    expect(find.text('Great Value Whole Milk'), findsOneWidget);
    expect(find.text('Foodtown 2% Milk'), findsOneWidget);

    await tester.tap(find.text('This Month'));
    await tester.pumpAndSettle();
    expect(find.text('Milk'), findsOneWidget);
    expect(find.text('6x'), findsOneWidget);

    await tester.tap(find.text('AI Sort'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Grouped'), findsOneWidget);

    await tester.tap(find.text('Exact'));
    await tester.pumpAndSettle();
    expect(find.text('Great Value Whole Milk'), findsOneWidget);
    expect(find.text('Foodtown 2% Milk'), findsOneWidget);

    await tester.tap(find.text('By Item'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Milk'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Change Group'));
    await tester.pumpAndSettle();
    expect(find.text('Change Group'), findsOneWidget);
    await tester.tap(find.text('Change Group'));
    await tester.pumpAndSettle();
    expect(find.text('Group Item Under Staple'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'AccountsDebtScreen lets user add income & gains and updates debt payoff timeline cleanly',
      (tester) async {
    final accountsService = AccountsDebtService(prefs);
    await accountsService.upsertAccount(
      ownerName: 'Me',
      ownerRelation: 'Self',
      accountName: 'Amex Blue',
      type: FinancialAccountType.creditCard,
      balance: 3000,
      aprPercent: 22.0,
      minMonthlyPayment: 90,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          accountsDebtServiceProvider.overrideWith((_) => accountsService),
        ],
        child: const MaterialApp(
          home: AccountsDebtScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Add Income'),
      200.0,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Add Income'));
    await tester.pumpAndSettle();

    expect(find.text('Add Income'), findsOneWidget);
    await tester.tap(find.text('Add Income'));
    await tester.pumpAndSettle();

    expect(find.text('Add Income or Gain'), findsOneWidget);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(1), 'Paycheck');
    await tester.enterText(fields.at(2), '4000');
    await tester.ensureVisible(find.text('Save Income / Gain'));
    await tester.tap(find.text('Save Income / Gain'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Paycheck'),
      200.0,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Paycheck'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Include Income & Gains in Payoff Prediction'),
      -200.0,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.text('Include Income & Gains in Payoff Prediction'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('BudgetsScreen displays category progress bars and opens editor safely',
      (tester) async {
    final groceries = CategoryModel()
      ..id = 1
      ..name = 'Groceries'
      ..icon = 'shopping_cart'
      ..color = '#4CAF50'
      ..createdAt = DateTime(2026, 11, 1);

    final overallBudget = BudgetModel()
      ..categoryId = null
      ..limitAmount = 2000
      ..period = BudgetPeriod.monthly
      ..createdAt = DateTime(2026, 11, 1);
    final catBudget = BudgetModel()
      ..categoryId = 1
      ..limitAmount = 400
      ..period = BudgetPeriod.monthly
      ..rollover = true
      ..createdAt = DateTime(2026, 11, 1);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          categoriesProvider.overrideWith((_) => Stream.value([groceries])),
          safeToSpendProvider.overrideWith(
            (_) async => SafeToSpendResult(
              isBudgetSet: true,
              dailySafeAmount: 50,
              remainingMonthly: 1200,
              totalLimit: 2000,
              spentSoFar: 800,
            ),
          ),
          budgetStatusesProvider.overrideWith(
            (_) async => [
              BudgetStatus(
                budget: overallBudget,
                category: null,
                spent: 800,
                effectiveLimit: 2000,
                remaining: 1200,
                percentUsed: 40,
              ),
              BudgetStatus(
                budget: catBudget,
                category: groceries,
                spent: 350,
                effectiveLimit: 400,
                remaining: 50,
                percentUsed: 87.5,
              ),
            ],
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const BudgetsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Budgets & Limits'), findsOneWidget);
    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text('88%'), findsOneWidget);

    await tester.tap(find.text('Set Budget'));
    await tester.pumpAndSettle();
    expect(find.text('Set Budget Limit'), findsOneWidget);
    expect(find.text('Rollover unused budget'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AddTransactionSheet supports Transfer mode and local account pickers',
      (tester) async {
    final accountsService = AccountsDebtService(prefs);
    await accountsService.upsertAccount(
      ownerName: 'Me',
      accountName: 'Checking',
      type: FinancialAccountType.checking,
      balance: 2000,
    );
    await accountsService.upsertAccount(
      ownerName: 'Me',
      accountName: 'Visa Card',
      type: FinancialAccountType.creditCard,
      balance: 600,
      aprPercent: 20,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          accountsDebtServiceProvider.overrideWith((_) => accountsService),
          exchangeRatesProvider.overrideWith(
            (_) => Stream.value(CurrencyApiService.fallbackRates),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: AddTransactionSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Transfer'), findsOneWidget);
    await tester.tap(find.text('Transfer'));
    await tester.pumpAndSettle();

    expect(find.text('From Local Account'), findsOneWidget);
    expect(find.text('To Local Account / Debt Card'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('WalletTapService parses Apple Pay & Google Wallet URLs and deduplicates rapid triggers',
      () {
    final appleUri = Uri.parse(
      'pennypilot://quick-add?amount=%2414.25&merchant=Chipotle&card=Apple%20Card%201234&source=apple_pay',
    );
    final payload = WalletTapService.parseUri(appleUri);
    expect(payload, isNotNull);
    expect(payload!.amount, closeTo(14.25, 0.001));
    expect(payload.merchant, 'Chipotle');
    expect(payload.cardHint, 'Apple Card 1234');
    expect(payload.sourceDisplayLabel, 'Apple Pay Shortcut');

    final service = WalletTapService(prefs);
    expect(service.handleIncomingUrlString(appleUri.toString()), isTrue);
    expect(service.hasPending, isTrue);
    // Rapid duplicate within 3s is ignored
    expect(service.handleIncomingUrlString(appleUri.toString()), isFalse);
    final consumed = service.consumeNextPending();
    expect(consumed?.merchant, 'Chipotle');
    expect(service.hasPending, isFalse);

    final googleUri = WalletTapService.buildQuickAddUri(
      amount: 27.80,
      merchant: "Trader Joe's",
      card: 'Visa 5678',
      source: 'google_wallet',
    );
    final gPayload = WalletTapService.parseUri(googleUri);
    expect(gPayload?.amount, closeTo(27.80, 0.001));
    expect(gPayload?.sourceDisplayLabel, 'Google Wallet Tap');
  });

  testWidgets('WalletTapSetupScreen & pre-filled AddTransactionSheet render Apple Pay / Google Wallet popup UI',
      (tester) async {
    final walletService = WalletTapService(prefs);
    final accountsService = AccountsDebtService(prefs);
    final card = await accountsService.upsertAccount(
      ownerName: 'Me',
      accountName: 'Apple Card',
      type: FinancialAccountType.creditCard,
      balance: 250,
      aprPercent: 19.9,
      notes: 'Last 4: 1234',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          walletTapServiceProvider.overrideWith((_) => walletService),
        ],
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const WalletTapSetupScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Apple Pay Popups'), findsOneWidget);
    expect(find.text('Test Tap Popup'), findsOneWidget);
    expect(find.text('Apple Pay (iOS Shortcuts Automation)'), findsOneWidget);
    await tester.tap(find.text('Test Tap Popup'));
    await tester.pump();
    expect(walletService.hasPending, isTrue);
    final pending = walletService.consumeNextPending()!;

    // Verify AddTransactionSheet displays pre-filled Apple Pay popup fields & matched local card
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('prefilled_wallet_tap_sheet'),
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          accountsDebtServiceProvider.overrideWith((_) => accountsService),
          exchangeRatesProvider.overrideWith(
            (_) => Stream.value(CurrencyApiService.fallbackRates),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: AddTransactionSheet(
              initialAmount: pending.amount,
              initialMerchant: pending.merchant,
              initialCategory: 'Food & Dining',
              initialAccountId:
                  accountsService.findBestMatch(query: '1234')?.id ?? card.id,
              sourceBadge: pending.sourceDisplayLabel,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Confirm Purchase'), findsOneWidget);
    expect(find.text('14.25'), findsOneWidget);
    expect(find.text('Chipotle'), findsOneWidget);
    expect(find.text('Apple Card (Credit Card)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

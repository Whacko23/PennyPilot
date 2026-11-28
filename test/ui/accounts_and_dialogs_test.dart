import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pennypilot/src/data/models/subscription_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/providers/theme_provider.dart';
import 'package:pennypilot/src/presentation/screens/accounts/accounts_debt_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/add_transaction_sheet.dart';
import 'package:pennypilot/src/presentation/screens/transactions/bank_statement_import_screen.dart';
import 'package:pennypilot/src/presentation/widgets/scanner/line_item_editor_dialog.dart';
import 'package:pennypilot/src/services/accounts_debt_service.dart';
import 'package:pennypilot/src/services/bank_statement_service.dart';
import 'package:pennypilot/src/services/barcode_product_service.dart';
import 'package:pennypilot/src/services/currency_api_service.dart';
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
}

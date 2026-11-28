import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar/isar.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/data/models/category_model.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/data/models/subscription_model.dart';
import 'package:pennypilot/src/services/barcode_product_service.dart';
import 'package:pennypilot/src/services/accounts_debt_service.dart';
import 'package:pennypilot/src/services/assistant_service.dart';
import 'package:pennypilot/src/services/product_grouping_service.dart';
import 'package:pennypilot/src/services/merchant_normalization_service.dart';
import 'package:pennypilot/src/services/subscription_intelligence_service.dart';
import 'package:pennypilot/src/services/receipt_extraction_service.dart';
import 'package:pennypilot/src/services/llm_extraction_service.dart';
import 'package:pennypilot/src/services/categorization_service.dart';
import 'package:pennypilot/src/services/startup_service.dart';
import 'package:pennypilot/src/services/insights_service.dart';
import 'package:pennypilot/src/services/data_export_service.dart';
import 'package:pennypilot/src/services/budget_service.dart';
import 'package:pennypilot/src/services/bank_statement_service.dart';
import 'package:pennypilot/src/services/transaction_reconciliation_service.dart';
import 'package:pennypilot/src/services/wallet_tap_service.dart';

import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
import 'package:pennypilot/src/presentation/providers/database_provider.dart';
import 'package:pennypilot/src/presentation/providers/theme_provider.dart';
export 'package:pennypilot/src/presentation/providers/database_provider.dart';

// Startup service provider
final startupServiceProvider = Provider<StartupService>((ref) {
  final merchantService = ref.watch(merchantNormalizationServiceProvider);
  final categorizationService = ref.watch(categorizationServiceProvider);
  final llmService = ref.watch(llmExtractionServiceProvider);

  return StartupService(merchantService, categorizationService, llmService);
});

// LLM Extraction service provider (ChangeNotifier for live model/download state)
final llmExtractionServiceProvider =
    ChangeNotifierProvider<LLMExtractionService>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return LLMExtractionService(prefs);
});

// Categorization service provider
final categorizationServiceProvider = Provider<CategorizationService>((ref) {
  final isar = ref.watch(isarProvider);
  return CategorizationService(isar);
});

// Merchant normalization service provider
final merchantNormalizationServiceProvider =
    Provider<MerchantNormalizationService>((ref) {
  final isar = ref.watch(isarProvider);
  return MerchantNormalizationService(isar);
});

// Subscription intelligence service provider
final subscriptionIntelligenceServiceProvider =
    Provider<SubscriptionIntelligenceService>((ref) {
  final isar = ref.watch(isarProvider);
  final categorizationService = ref.watch(categorizationServiceProvider);

  return SubscriptionIntelligenceService(isar, categorizationService);
});

// Barcode & product catalog provider (local cache + OpenFoodFacts/UPCitemdb)
final barcodeProductServiceProvider = Provider<BarcodeProductService>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return BarcodeProductService(prefs);
});

// Multi-person financial accounts, debt, APR & payoff planner service
final accountsDebtServiceProvider =
    ChangeNotifierProvider<AccountsDebtService>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return AccountsDebtService(prefs);
});

// Cross-store canonical product grouping service (rules + local overrides + local LLM)
final productGroupingServiceProvider =
    ChangeNotifierProvider<ProductGroupingService>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return ProductGroupingService(prefs);
});

// Apple Pay Shortcuts & Google Wallet tap-to-pay quick popup coordinator
final walletTapServiceProvider =
    ChangeNotifierProvider<WalletTapService>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return WalletTapService(prefs);
});

// Conversational assistant bot provider with local DB/barcode/budget/reconciliation/LLM tool execution
final assistantServiceProvider = Provider<AssistantService>((ref) {
  final isar = ref.watch(isarProvider);
  final barcodeService = ref.watch(barcodeProductServiceProvider);
  final subscriptionService = ref.watch(subscriptionIntelligenceServiceProvider);
  final categorizationService = ref.watch(categorizationServiceProvider);
  final merchantService = ref.watch(merchantNormalizationServiceProvider);
  final llmService = ref.watch(llmExtractionServiceProvider);
  final budgetService = ref.watch(budgetServiceProvider);
  final reconciliationService = ref.watch(transactionReconciliationServiceProvider);
  final accountsDebtService = ref.watch(accountsDebtServiceProvider);
  final groupingService = ref.watch(productGroupingServiceProvider);
  return AssistantService(
    isar,
    barcodeService,
    subscriptionService,
    categorizationService,
    merchantService,
    llmService,
    budgetService,
    reconciliationService,
    accountsDebtService,
    groupingService,
  );
});

// Receipt extraction service provider
final receiptExtractionServiceProvider =
    Provider<ReceiptExtractionService>((ref) {
  final merchantService = ref.watch(merchantNormalizationServiceProvider);
  final llmService = ref.watch(llmExtractionServiceProvider);
  final barcodeService = ref.watch(barcodeProductServiceProvider);

  return ReceiptExtractionService(merchantService, llmService, barcodeService);
});

// Insights service provider
final insightsServiceProvider = Provider<InsightsService>((ref) {
  final isar = ref.watch(isarProvider);
  return InsightsService(isar);
});

// Data export service provider
final dataExportServiceProvider = Provider<DataExportService>((ref) {
  final isar = ref.watch(isarProvider);
  return DataExportService(isar);
});

// Budget service provider
final budgetServiceProvider = Provider<BudgetService>((ref) {
  final isar = ref.watch(isarProvider);
  final currencyService = ref.watch(currencyApiServiceProvider);
  return BudgetService(isar, currencyService);
});

// Transaction reconciliation service (links receipts <-> bank statements + photos)
final transactionReconciliationServiceProvider =
    Provider<TransactionReconciliationService>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return TransactionReconciliationService(prefs);
});

// Bank statement parser & subscription/expenditure importer provider
final bankStatementServiceProvider = Provider<BankStatementService>((ref) {
  final isar = ref.watch(isarProvider);
  final merchantService = ref.watch(merchantNormalizationServiceProvider);
  final categorizationService = ref.watch(categorizationServiceProvider);
  final subscriptionService = ref.watch(subscriptionIntelligenceServiceProvider);
  final reconciliationService = ref.watch(transactionReconciliationServiceProvider);
  return BankStatementService(
    isar,
    merchantService,
    categorizationService,
    subscriptionService,
    reconciliationService,
  );
});

// Transactions stream provider
final transactionsProvider = StreamProvider<List<TransactionModel>>((ref) {
  final isar = ref.watch(isarProvider);

  return isar.transactionModels
      .where()
      .sortByDateDesc()
      .watch(fireImmediately: true);
});

// Subscriptions stream provider
final subscriptionsProvider = StreamProvider<List<SubscriptionModel>>((ref) {
  final isar = ref.watch(isarProvider);

  return isar.subscriptionModels
      .where()
      .sortByNextRenewalDate()
      .watch(fireImmediately: true);
});

// Active subscriptions only
final activeSubscriptionsProvider =
    StreamProvider<List<SubscriptionModel>>((ref) {
  final isar = ref.watch(isarProvider);

  return isar.subscriptionModels
      .filter()
      .lifecycleStateEqualTo(SubscriptionLifecycleState.active)
      .watch(fireImmediately: true);
});

// Subscription statistics provider
final subscriptionStatsProvider =
    FutureProvider<Map<String, dynamic>>((ref) async {
  final service = ref.watch(subscriptionIntelligenceServiceProvider);
  return await service.getStatistics();
});

// Transaction count provider
final transactionCountProvider = FutureProvider<int>((ref) async {
  final isar = ref.watch(isarProvider);
  return await isar.transactionModels.count();
});

// Categories stream provider
final categoriesProvider = StreamProvider<List<CategoryModel>>((ref) {
  final isar = ref.watch(isarProvider);

  return isar.categoryModels.where().sortByOrder().watch(fireImmediately: true);
});

// Line items for a specific saved receipt transaction
final lineItemsForTransactionProvider =
    FutureProvider.family<List<ReceiptLineItemModel>, int>(
        (ref, transactionId) async {
  final isar = ref.watch(isarProvider);
  return isar.receiptLineItemModels
      .filter()
      .transactionIdEqualTo(transactionId)
      .sortByOrder()
      .findAll();
});

// Stream of all saved receipt line items (enables item-level transaction search)
final allLineItemsProvider =
    StreamProvider<List<ReceiptLineItemModel>>((ref) {
  final isar = ref.watch(isarProvider);
  return isar.receiptLineItemModels.where().watch(fireImmediately: true);
});

// Recent transactions (last 30 days)
final recentTransactionsProvider =
    StreamProvider<List<TransactionModel>>((ref) {
  final isar = ref.watch(isarProvider);
  final thirtyDaysAgo = DateTime.now().subtract(const Duration(days: 30));

  return isar.transactionModels
      .filter()
      .dateGreaterThan(thirtyDaysAgo)
      .sortByDateDesc()
      .watch(fireImmediately: true);
});

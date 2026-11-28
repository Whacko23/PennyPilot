import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar/isar.dart';
import 'package:pennypilot/src/data/models/budget_model.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/services/budget_service.dart';

export 'package:pennypilot/src/presentation/providers/data_providers.dart'
    show budgetServiceProvider;

final budgetsStreamProvider = StreamProvider<List<BudgetModel>>((ref) {
  final isar = ref.watch(isarProvider);
  return isar.budgetModels.where().watch(fireImmediately: true);
});

final splitsStreamProvider = StreamProvider<List<SpendingSplitModel>>((ref) {
  final isar = ref.watch(isarProvider);
  return isar.spendingSplitModels.where().watch(fireImmediately: true);
});

final safeToSpendProvider = FutureProvider<SafeToSpendResult>((ref) async {
  ref.watch(budgetsStreamProvider);
  ref.watch(transactionsProvider);
  ref.watch(activeSubscriptionsProvider);
  final currencyCode = ref.watch(appStateProvider).currencyCode;
  final currencyService = ref.watch(currencyApiServiceProvider);
  final service = ref.watch(budgetServiceProvider);
  return await service.calculateSafeToSpend(
    targetCurrency: currencyCode,
    currencyService: currencyService,
  );
});

final budgetStatusesProvider = FutureProvider<List<BudgetStatus>>((ref) async {
  ref.watch(budgetsStreamProvider);
  ref.watch(transactionsProvider);
  ref.watch(categoriesProvider);
  final currencyCode = ref.watch(appStateProvider).currencyCode;
  final currencyService = ref.watch(currencyApiServiceProvider);
  final service = ref.watch(budgetServiceProvider);
  return await service.getBudgetStatuses(
    targetCurrency: currencyCode,
    currencyService: currencyService,
  );
});

final allSplitsProvider =
    FutureProvider<List<SplitWithTransaction>>((ref) async {
  ref.watch(splitsStreamProvider);
  ref.watch(transactionsProvider);
  final service = ref.watch(budgetServiceProvider);
  return await service.getAllSplits();
});

import 'package:isar/isar.dart';
import 'package:pennypilot/src/data/models/budget_model.dart';
import 'package:pennypilot/src/data/models/category_model.dart';
import 'package:pennypilot/src/data/models/subscription_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/services/currency_api_service.dart';

class BudgetService {
  final Isar _isar;
  final CurrencyApiService? _currencyService;

  BudgetService(this._isar, [this._currencyService]);

  /// Get budget for a specific category (or total if categoryId is null)
  Future<BudgetModel?> getBudget(int? categoryId) async {
    return await _isar.budgetModels
        .filter()
        .categoryIdEqualTo(categoryId)
        .findFirst();
  }

  /// List all configured budgets (overall first, then category budgets).
  Future<List<BudgetModel>> getAllBudgets() async {
    final all = await _isar.budgetModels.where().findAll();
    all.sort((a, b) {
      if (a.categoryId == null && b.categoryId != null) return -1;
      if (a.categoryId != null && b.categoryId == null) return 1;
      return (a.categoryId ?? 0).compareTo(b.categoryId ?? 0);
    });
    return all;
  }

  /// Delete a budget rule (pass null for overall monthly budget).
  Future<bool> deleteBudget(int? categoryId) async {
    return await _isar.writeTxn(() async {
      return await _isar.budgetModels
          .filter()
          .categoryIdEqualTo(categoryId)
          .deleteFirst();
    });
  }

  /// Set or update budget
  Future<void> setBudget({
    int? categoryId,
    required double limitAmount,
    BudgetPeriod period = BudgetPeriod.monthly,
    bool rollover = false,
  }) async {
    await _isar.writeTxn(() async {
      final existing = await _isar.budgetModels
          .filter()
          .categoryIdEqualTo(categoryId)
          .findFirst();

      final budget = existing ?? BudgetModel()
        ..categoryId = categoryId
        ..createdAt = DateTime.now();

      budget.limitAmount = limitAmount;
      budget.period = period;
      budget.rollover = rollover;
      budget.updatedAt = DateTime.now();

      await _isar.budgetModels.put(budget);
    });
  }

  /// Process rollovers for a new period
  Future<void> processRollovers({
    String targetCurrency = 'USD',
    CurrencyApiService? currencyService,
  }) async {
    final now = DateTime.now();
    final converter = currencyService ?? _currencyService;
    await _isar.writeTxn(() async {
      final allBudgets = await _isar.budgetModels.where().findAll();
      final budgets = allBudgets.where((b) => b.rollover).toList();
      if (budgets.isEmpty) return;

      final categories = await _isar.categoryModels.where().findAll();
      final catMap = {for (final c in categories) c.id: c};

      for (var budget in budgets) {
        final startOfPrevPeriod = _getStartOfPreviousPeriod(budget.period, now);
        final endOfPrevPeriod = _getStartOfCurrentPeriod(budget.period, now)
            .subtract(const Duration(seconds: 1));
        final category =
            budget.categoryId != null ? catMap[budget.categoryId!] : null;

        final prevExpenses = await _isar.transactionModels
            .filter()
            .kindEqualTo(TransactionKind.expense)
            .dateBetween(startOfPrevPeriod, endOfPrevPeriod)
            .findAll();

        final spent = prevExpenses
            .where((t) => _matchesCategory(t, budget.categoryId, category))
            .fold<double>(
              0,
              (sum, t) => sum + _normalizeAmount(t, targetCurrency, converter),
            );
        final remaining = budget.limitAmount + budget.carryOverAmount - spent;

        if (remaining > 0) {
          budget.carryOverAmount = remaining;
          budget.updatedAt = now;
          await _isar.budgetModels.put(budget);
        }
      }
    });
  }

  DateTime _getStartOfCurrentPeriod(BudgetPeriod period, DateTime now) {
    switch (period) {
      case BudgetPeriod.weekly:
        final d = now.subtract(Duration(days: now.weekday - 1));
        return DateTime(d.year, d.month, d.day);
      case BudgetPeriod.biweekly:
        final weekStart = now.subtract(Duration(days: now.weekday - 1 + 7));
        return DateTime(weekStart.year, weekStart.month, weekStart.day);
      case BudgetPeriod.monthly:
        return DateTime(now.year, now.month, 1);
      case BudgetPeriod.quarterly:
        final quarterStartMonth = ((now.month - 1) ~/ 3) * 3 + 1;
        return DateTime(now.year, quarterStartMonth, 1);
      case BudgetPeriod.yearly:
        return DateTime(now.year, 1, 1);
    }
  }

  DateTime _getStartOfPreviousPeriod(BudgetPeriod period, DateTime now) {
    final currentStart = _getStartOfCurrentPeriod(period, now);
    switch (period) {
      case BudgetPeriod.weekly:
        return currentStart.subtract(const Duration(days: 7));
      case BudgetPeriod.biweekly:
        return currentStart.subtract(const Duration(days: 14));
      case BudgetPeriod.monthly:
        return DateTime(currentStart.year, currentStart.month - 1, 1);
      case BudgetPeriod.quarterly:
        return DateTime(currentStart.year, currentStart.month - 3, 1);
      case BudgetPeriod.yearly:
        return DateTime(currentStart.year - 1, 1, 1);
    }
  }

  double _normalizeAmount(
    TransactionModel t,
    String? targetCurrency,
    CurrencyApiService? service,
  ) {
    final target = targetCurrency;
    if (target == null || target.isEmpty || t.currency == target) {
      return t.amount;
    }
    if (service != null) {
      return service.convertToTarget(
        t.amount,
        fromCurrency: t.currency,
        toCurrency: target,
      );
    }
    return CurrencyApiService.convertAmount(
      t.amount,
      fromCurrency: t.currency,
      toCurrency: target,
    );
  }

  bool _matchesCategory(
    TransactionModel t,
    int? categoryId,
    CategoryModel? category,
  ) {
    if (categoryId == null) return true;
    if (t.categoryId == categoryId) return true;
    final catName = category?.name.trim().toLowerCase();
    final txCat = t.category?.trim().toLowerCase();
    if (catName != null && txCat != null && catName.isNotEmpty) {
      return txCat == catName;
    }
    return false;
  }

  /// Computes progress statuses for all active budgets.
  Future<List<BudgetStatus>> getBudgetStatuses({
    String targetCurrency = 'USD',
    CurrencyApiService? currencyService,
  }) async {
    final budgets = await getAllBudgets();
    if (budgets.isEmpty) return const [];

    final categories = await _isar.categoryModels.where().findAll();
    final catMap = {for (final c in categories) c.id: c};
    final now = DateTime.now();
    final startOfYear = DateTime(now.year, 1, 1);
    final transactions = await _isar.transactionModels
        .filter()
        .kindEqualTo(TransactionKind.expense)
        .dateGreaterThan(startOfYear.subtract(const Duration(seconds: 1)))
        .findAll();
    final converter = currencyService ?? _currencyService;

    final result = <BudgetStatus>[];
    for (final budget in budgets.where((b) => b.isActive)) {
      final periodStart = _getStartOfCurrentPeriod(budget.period, now);
      final category =
          budget.categoryId != null ? catMap[budget.categoryId!] : null;

      var spent = 0.0;
      for (final t in transactions) {
        if (t.date.isBefore(periodStart)) continue;
        if (_matchesCategory(t, budget.categoryId, category)) {
          spent += _normalizeAmount(t, targetCurrency, converter);
        }
      }

      final effectiveLimit = budget.limitAmount + budget.carryOverAmount;
      final remaining = effectiveLimit - spent;
      final pct = effectiveLimit > 0 ? (spent / effectiveLimit) * 100.0 : 0.0;
      result.add(
        BudgetStatus(
          budget: budget,
          category: category,
          spent: spent,
          effectiveLimit: effectiveLimit,
          remaining: remaining,
          percentUsed: pct,
        ),
      );
    }
    return result;
  }

  /// Calculate "Safe-to-Spend" amount for the remainder of the month
  Future<SafeToSpendResult> calculateSafeToSpend({
    String? targetCurrency,
    CurrencyApiService? currencyService,
  }) async {
    final now = DateTime.now();
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    final remainingDays = daysInMonth - now.day + 1;

    // Get total budget
    final totalBudget = await getBudget(null);
    if (totalBudget == null) {
      return SafeToSpendResult(
        isBudgetSet: false,
        dailySafeAmount: 0,
        remainingMonthly: 0,
      );
    }

    // Get expense spending so far this month (exclude income deposits and transfers)
    final startOfMonth = DateTime(now.year, now.month, 1);
    final transactions = await _isar.transactionModels
        .filter()
        .kindEqualTo(TransactionKind.expense)
        .dateGreaterThan(startOfMonth.subtract(const Duration(seconds: 1)))
        .findAll();

    final converter = currencyService ?? _currencyService;
    final baseCurrency = targetCurrency ?? totalBudget.currency;
    final spentSoFar = transactions.fold<double>(
      0,
      (sum, t) => sum + _normalizeAmount(t, baseCurrency, converter),
    );

    // Get upcoming subscriptions for the remainder of the month
    final subscriptions = await _isar.subscriptionModels
        .filter()
        .lifecycleStateEqualTo(SubscriptionLifecycleState.active)
        .nextRenewalDateBetween(
            now, DateTime(now.year, now.month, daysInMonth, 23, 59, 59))
        .findAll();

    final upcomingSubTotal = subscriptions.fold<double>(
      0,
      (sum, s) =>
          sum +
          ((s.currency == baseCurrency)
              ? s.amount
              : (converter != null
                  ? converter.convertToTarget(
                      s.amount,
                      fromCurrency: s.currency,
                      toCurrency: baseCurrency,
                    )
                  : CurrencyApiService.convertAmount(
                      s.amount,
                      fromCurrency: s.currency,
                      toCurrency: baseCurrency,
                    ))),
    );

    final totalLimit = totalBudget.limitAmount + totalBudget.carryOverAmount;
    final remainingMonthly = (totalLimit - spentSoFar - upcomingSubTotal)
        .clamp(0.0, double.infinity);
    final dailySafeAmount = remainingMonthly / remainingDays;

    return SafeToSpendResult(
      isBudgetSet: true,
      dailySafeAmount: dailySafeAmount,
      remainingMonthly: remainingMonthly,
      totalLimit: totalLimit,
      spentSoFar: spentSoFar,
      upcomingSubs: upcomingSubTotal,
    );
  }

  /// Create a split for a transaction
  Future<void> createSplit(
      int transactionId, List<SpendingSplitModel> splits) async {
    await _isar.writeTxn(() async {
      final transaction = await _isar.transactionModels.get(transactionId);
      if (transaction != null) {
        transaction.hasSplits = true;
        await _isar.transactionModels.put(transaction);

        // Delete old splits if any
        await _isar.spendingSplitModels
            .filter()
            .transactionIdEqualTo(transactionId)
            .deleteAll();

        // Save new splits
        for (var split in splits) {
          split.transactionId = transactionId;
          split.createdAt = DateTime.now();
          await _isar.spendingSplitModels.put(split);
        }
      }
    });
  }

  /// Get splits for a transaction
  Future<List<SpendingSplitModel>> getSplits(int transactionId) async {
    return await _isar.spendingSplitModels
        .filter()
        .transactionIdEqualTo(transactionId)
        .findAll();
  }

  /// List all recorded bill splits paired with their parent transaction.
  Future<List<SplitWithTransaction>> getAllSplits({
    bool onlyUnreimbursed = false,
  }) async {
    final splits = await _isar.spendingSplitModels
        .where()
        .sortByCreatedAtDesc()
        .findAll();
    final filtered = onlyUnreimbursed
        ? splits.where((s) => !s.isReimbursed).toList()
        : splits;
    final results = <SplitWithTransaction>[];
    for (final s in filtered) {
      final tx = await _isar.transactionModels.get(s.transactionId);
      results.add(SplitWithTransaction(split: s, transaction: tx));
    }
    return results;
  }

  /// Mark a participant split as reimbursed or pending.
  Future<void> markSplitReimbursed(int splitId, bool reimbursed) async {
    await _isar.writeTxn(() async {
      final split = await _isar.spendingSplitModels.get(splitId);
      if (split != null) {
        split.isReimbursed = reimbursed;
        await _isar.spendingSplitModels.put(split);
      }
    });
  }

  /// Delete a single split record.
  Future<void> deleteSplit(int splitId) async {
    await _isar.writeTxn(() async {
      await _isar.spendingSplitModels.delete(splitId);
    });
  }
}

class BudgetStatus {
  final BudgetModel budget;
  final CategoryModel? category;
  final double spent;
  final double effectiveLimit;
  final double remaining;
  final double percentUsed;

  const BudgetStatus({
    required this.budget,
    required this.category,
    required this.spent,
    required this.effectiveLimit,
    required this.remaining,
    required this.percentUsed,
  });

  String get label => category?.name ?? 'Overall Monthly Budget';
  bool get isOverall => budget.categoryId == null;
  bool get isOverBudget => remaining < 0;
  bool get isNearLimit => !isOverBudget && percentUsed >= 80.0;
}

class SplitWithTransaction {
  final SpendingSplitModel split;
  final TransactionModel? transaction;

  const SplitWithTransaction({
    required this.split,
    required this.transaction,
  });
}

class SafeToSpendResult {
  final bool isBudgetSet;
  final double dailySafeAmount;
  final double remainingMonthly;
  final double totalLimit;
  final double spentSoFar;
  final double upcomingSubs;

  SafeToSpendResult({
    required this.isBudgetSet,
    required this.dailySafeAmount,
    required this.remainingMonthly,
    this.totalLimit = 0,
    this.spentSoFar = 0,
    this.upcomingSubs = 0,
  });

  double get monthlyBudget => totalLimit;
}

import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:pennypilot/src/services/budget_service.dart';
import 'package:pennypilot/src/data/models/budget_model.dart';
import 'package:pennypilot/src/data/models/category_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/data/models/subscription_model.dart';

void main() {
  late Isar isar;
  late BudgetService service;
  late Directory tempDir;

  setUp(() async {
    await Isar.initializeIsarCore(download: true);
    tempDir = await Directory.systemTemp.createTemp('pennypilot_budget_test');
    isar = await Isar.open(
      [
        BudgetModelSchema,
        CategoryModelSchema,
        TransactionModelSchema,
        SubscriptionModelSchema,
        SpendingSplitModelSchema
      ],
      directory: tempDir.path,
    );
    service = BudgetService(isar);
  });

  tearDown(() async {
    await isar.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('BudgetService Tests', () {
    test('Set and get total budget', () async {
      await service.setBudget(limitAmount: 1000);
      final budget = await service.getBudget(null);
      expect(budget?.limitAmount, 1000);
    });

    test('calculateSafeToSpend returns correct values', () async {
      final now = DateTime.now();
      final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
      final remainingDays = daysInMonth - now.day + 1;

      await service.setBudget(limitAmount: 1000);

      // Add spending and income deposit (income must not inflate spentSoFar)
      await isar.writeTxn(() async {
        await isar.transactionModels.put(TransactionModel()
          ..merchantName = 'Groceries'
          ..amount = 100
          ..kind = TransactionKind.expense
          ..date = now
          ..createdAt = now);
        await isar.transactionModels.put(TransactionModel()
          ..merchantName = 'Payroll'
          ..amount = 500
          ..kind = TransactionKind.income
          ..date = now
          ..createdAt = now);
      });

      // Add upcoming subscription
      await isar.writeTxn(() async {
        await isar.subscriptionModels.put(SubscriptionModel(
          serviceName: 'Netflix',
          amount: 20,
          nextRenewalDate: now.add(const Duration(days: 1)),
          frequency: SubscriptionFrequency.monthly,
          lifecycleState: SubscriptionLifecycleState.active,
          firstSeenDate: now,
          frequencyConsistency: 100,
          detectionSource: SubscriptionDetectionSource.manual,
          chargeCount: 1,
          createdAt: now,
        ));
      });

      final result = await service.calculateSafeToSpend();

      expect(result.isBudgetSet, isTrue);
      expect(result.spentSoFar, 100);
      expect(result.upcomingSubs, 20);
      expect(result.remainingMonthly, 1000 - 100 - 20);
      expect(result.dailySafeAmount, (1000 - 100 - 20) / remainingDays);
    });

    test('calculateSafeToSpend returns isBudgetSet false when no budget',
        () async {
      final result = await service.calculateSafeToSpend();
      expect(result.isBudgetSet, isFalse);
    });

    test(
        'getBudgetStatuses tracks category spend by id or name, converts currency, and excludes transfers',
        () async {
      final now = DateTime.now();
      late int groceriesId;
      await isar.writeTxn(() async {
        groceriesId = await isar.categoryModels.put(CategoryModel()
          ..name = 'Groceries'
          ..icon = 'shopping_cart'
          ..color = '#4CAF50'
          ..isSystem = false
          ..order = 0
          ..isActive = true
          ..transactionCount = 0
          ..createdAt = now);
        // Matched via category string (as saved by manual entry)
        await isar.transactionModels.put(TransactionModel()
          ..merchantName = 'Walmart'
          ..amount = 150
          ..category = 'Groceries'
          ..kind = TransactionKind.expense
          ..currency = 'USD'
          ..date = now
          ..createdAt = now);
        // Matched via categoryId and EUR currency (92 EUR == 100 USD fallback rate)
        await isar.transactionModels.put(TransactionModel()
          ..merchantName = 'Aldi EU'
          ..amount = 92
          ..categoryId = groceriesId
          ..kind = TransactionKind.expense
          ..currency = 'EUR'
          ..date = now
          ..createdAt = now);
        // Internal transfer must NOT count toward spending budget
        await isar.transactionModels.put(TransactionModel()
          ..merchantName = 'Checking -> Visa Card'
          ..amount = 500
          ..categoryId = groceriesId
          ..kind = TransactionKind.transfer
          ..currency = 'USD'
          ..date = now
          ..createdAt = now);
      });

      await service.setBudget(limitAmount: 1000);
      await service.setBudget(
        categoryId: groceriesId,
        limitAmount: 300,
        rollover: true,
      );

      final statuses = await service.getBudgetStatuses(targetCurrency: 'USD');
      expect(statuses.length, 2);
      final groceriesStatus =
          statuses.firstWhere((s) => s.budget.categoryId == groceriesId);
      expect(groceriesStatus.spent, closeTo(250.0, 0.5));
      expect(groceriesStatus.isNearLimit, isTrue);
      expect(groceriesStatus.isOverBudget, isFalse);

      await service.deleteBudget(groceriesId);
      final afterDelete = await service.getAllBudgets();
      expect(afterDelete.length, 1);
    });

    test('splits track reimbursements cleanly via getAllSplits & markSplitReimbursed',
        () async {
      final now = DateTime.now();
      late int txId;
      await isar.writeTxn(() async {
        txId = await isar.transactionModels.put(TransactionModel()
          ..merchantName = 'Dinner Group'
          ..amount = 120
          ..kind = TransactionKind.expense
          ..date = now
          ..createdAt = now);
      });

      await service.createSplit(txId, [
        SpendingSplitModel()
          ..transactionId = txId
          ..participant = 'Personal'
          ..amount = 60
          ..createdAt = now,
        SpendingSplitModel()
          ..transactionId = txId
          ..participant = 'Alex'
          ..amount = 60
          ..createdAt = now,
      ]);

      final pending = await service.getAllSplits(onlyUnreimbursed: true);
      expect(pending.length, 2);
      final alexSplit = pending.firstWhere((s) => s.split.participant == 'Alex');
      await service.markSplitReimbursed(alexSplit.split.id, true);

      final stillPending = await service.getAllSplits(onlyUnreimbursed: true);
      expect(stillPending.length, 1);
      expect(stillPending.first.split.participant, 'Personal');
    });
  });
}

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum FinancialAccountType {
  checking('Checking', false),
  savings('Savings', false),
  cash('Cash', false),
  creditCard('Credit Card', true),
  autoLoan('Auto Loan', true),
  studentLoan('Student Loan', true),
  personalLoan('Personal Loan', true),
  mortgage('Mortgage', true),
  lineOfCredit('Line of Credit', true);

  final String label;
  final bool isDebt;

  const FinancialAccountType(this.label, this.isDebt);

  static FinancialAccountType fromName(String? raw) {
    if (raw == null || raw.isEmpty) return FinancialAccountType.checking;
    final lower = raw.trim().toLowerCase();
    for (final t in FinancialAccountType.values) {
      if (t.name.toLowerCase() == lower || t.label.toLowerCase() == lower) {
        return t;
      }
    }
    if (lower.contains('credit') ||
        lower.contains('visa') ||
        lower.contains('mastercard') ||
        lower.contains('amex') ||
        lower.contains('discover') ||
        lower.contains('card')) {
      return FinancialAccountType.creditCard;
    }
    if (lower.contains('auto') || lower.contains('car')) {
      return FinancialAccountType.autoLoan;
    }
    if (lower.contains('student')) return FinancialAccountType.studentLoan;
    if (lower.contains('mortgage') || lower.contains('home loan')) {
      return FinancialAccountType.mortgage;
    }
    if (lower.contains('line of credit') || lower.contains('heloc')) {
      return FinancialAccountType.lineOfCredit;
    }
    if (lower.contains('loan') || lower.contains('debt')) {
      return FinancialAccountType.personalLoan;
    }
    if (lower.contains('saving')) return FinancialAccountType.savings;
    if (lower.contains('cash')) return FinancialAccountType.cash;
    return FinancialAccountType.checking;
  }
}

enum PayoffStrategy {
  avalanche('Avalanche', 'Highest APR first — saves the most interest'),
  snowball('Snowball', 'Smallest balance first — fastest quick wins'),
  cashFlowIndex('Cash Flow', 'Frees up monthly minimum payments fastest'),
  minimumOnly('Minimum Only', 'Baseline paying minimum payments only');

  final String label;
  final String description;

  const PayoffStrategy(this.label, this.description);
}

enum IncomeFrequency {
  weekly('Weekly', 52.0 / 12.0),
  biweekly('Bi-weekly', 26.0 / 12.0),
  semiMonthly('Twice / mo', 2.0),
  monthly('Monthly', 1.0),
  quarterly('Quarterly', 1.0 / 3.0),
  annual('Annual', 1.0 / 12.0),
  oneTime('One-time Gain', 0.0);

  final String label;
  final double monthlyMultiplier;

  const IncomeFrequency(this.label, this.monthlyMultiplier);

  bool get isRecurring => this != IncomeFrequency.oneTime;

  static IncomeFrequency fromName(String? raw) {
    if (raw == null || raw.isEmpty) return IncomeFrequency.monthly;
    final lower = raw.trim().toLowerCase();
    for (final f in IncomeFrequency.values) {
      if (f.name.toLowerCase() == lower || f.label.toLowerCase() == lower) {
        return f;
      }
    }
    if (lower.contains('bi-week') || lower.contains('biweek') || lower.contains('every 2 week')) {
      return IncomeFrequency.biweekly;
    }
    if (lower.contains('semi') || lower.contains('twice')) {
      return IncomeFrequency.semiMonthly;
    }
    if (lower.contains('week')) return IncomeFrequency.weekly;
    if (lower.contains('quarter')) return IncomeFrequency.quarterly;
    if (lower.contains('year') || lower.contains('annual')) {
      return IncomeFrequency.annual;
    }
    if (lower.contains('one') || lower.contains('lump') || lower.contains('once')) {
      return IncomeFrequency.oneTime;
    }
    return IncomeFrequency.monthly;
  }
}

enum IncomeSourceKind {
  salary('Salary / Wages', false),
  freelance('Side / Freelance', false),
  dividend('Dividends / Yield', true),
  capitalGain('Investment / Capital Gain', true),
  bonus('Bonus / Windfall', true),
  rental('Rental Income', false),
  other('Other Income / Gain', false);

  final String label;
  final bool isGain;

  const IncomeSourceKind(this.label, this.isGain);

  static IncomeSourceKind fromName(String? raw) {
    if (raw == null || raw.isEmpty) return IncomeSourceKind.salary;
    final lower = raw.trim().toLowerCase();
    for (final k in IncomeSourceKind.values) {
      if (k.name.toLowerCase() == lower || k.label.toLowerCase() == lower) {
        return k;
      }
    }
    if (lower.contains('dividend') || lower.contains('yield') || lower.contains('interest')) {
      return IncomeSourceKind.dividend;
    }
    if (lower.contains('capital') ||
        lower.contains('stock') ||
        lower.contains('crypto') ||
        lower.contains('invest') ||
        lower.contains('profit') ||
        lower.contains('gain')) {
      return IncomeSourceKind.capitalGain;
    }
    if (lower.contains('bonus') ||
        lower.contains('refund') ||
        lower.contains('windfall') ||
        lower.contains('gift')) {
      return IncomeSourceKind.bonus;
    }
    if (lower.contains('freelance') ||
        lower.contains('side') ||
        lower.contains('gig') ||
        lower.contains('contract')) {
      return IncomeSourceKind.freelance;
    }
    if (lower.contains('rent')) return IncomeSourceKind.rental;
    if (lower.contains('salary') ||
        lower.contains('paycheck') ||
        lower.contains('wage') ||
        lower.contains('job')) {
      return IncomeSourceKind.salary;
    }
    return IncomeSourceKind.other;
  }
}

class IncomeOrGainEntry {
  final String id;
  final String ownerName;
  final String sourceName;
  final IncomeSourceKind kind;
  final double amount;
  final IncomeFrequency frequency;
  final String? notes;
  final DateTime updatedAt;

  const IncomeOrGainEntry({
    required this.id,
    required this.ownerName,
    required this.sourceName,
    required this.kind,
    required this.amount,
    required this.frequency,
    this.notes,
    required this.updatedAt,
  });

  bool get isOneTime => frequency == IncomeFrequency.oneTime;
  double get monthlyEquivalent =>
      isOneTime ? 0.0 : amount * frequency.monthlyMultiplier;

  String get displayLabel {
    final trimmedOwner = ownerName.trim();
    if (trimmedOwner.isEmpty || trimmedOwner.toLowerCase() == 'me') {
      return sourceName;
    }
    return "$trimmedOwner's $sourceName";
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'ownerName': ownerName,
        'sourceName': sourceName,
        'kind': kind.name,
        'amount': amount,
        'frequency': frequency.name,
        if (notes != null) 'notes': notes,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory IncomeOrGainEntry.fromJson(Map<String, dynamic> json) {
    return IncomeOrGainEntry(
      id: json['id']?.toString() ??
          'inc_${DateTime.now().microsecondsSinceEpoch}',
      ownerName: (json['ownerName']?.toString().trim().isNotEmpty == true)
          ? json['ownerName'].toString().trim()
          : 'Me',
      sourceName: json['sourceName']?.toString().trim() ?? 'Income',
      kind: IncomeSourceKind.fromName(json['kind']?.toString()),
      amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
      frequency: IncomeFrequency.fromName(json['frequency']?.toString()),
      notes: json['notes']?.toString(),
      updatedAt: json['updatedAt'] != null
          ? (DateTime.tryParse(json['updatedAt'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}

class SavingsGoal {
  final String id;
  final String name;
  final double targetAmount;
  final double currentAmount;
  final double monthlyContribution;
  final DateTime? targetDate;
  final String? notes;
  final DateTime updatedAt;

  const SavingsGoal({
    required this.id,
    required this.name,
    required this.targetAmount,
    required this.currentAmount,
    this.monthlyContribution = 0.0,
    this.targetDate,
    this.notes,
    required this.updatedAt,
  });

  double get remainingAmount => math.max(0.0, targetAmount - currentAmount);

  double get progressPercent => targetAmount > 0
      ? ((currentAmount / targetAmount) * 100.0).clamp(0.0, 100.0)
      : 100.0;

  bool get isCompleted => targetAmount > 0 && currentAmount >= targetAmount;

  int? get estimatedMonthsRemaining {
    if (isCompleted) return 0;
    if (monthlyContribution <= 0) return null;
    return (remainingAmount / monthlyContribution).ceil();
  }

  SavingsGoal copyWith({
    String? name,
    double? targetAmount,
    double? currentAmount,
    double? monthlyContribution,
    DateTime? targetDate,
    bool clearTargetDate = false,
    String? notes,
    DateTime? updatedAt,
  }) {
    return SavingsGoal(
      id: id,
      name: name ?? this.name,
      targetAmount: targetAmount ?? this.targetAmount,
      currentAmount: currentAmount ?? this.currentAmount,
      monthlyContribution: monthlyContribution ?? this.monthlyContribution,
      targetDate: clearTargetDate ? null : (targetDate ?? this.targetDate),
      notes: notes ?? this.notes,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'targetAmount': targetAmount,
        'currentAmount': currentAmount,
        'monthlyContribution': monthlyContribution,
        if (targetDate != null) 'targetDate': targetDate!.toIso8601String(),
        if (notes != null) 'notes': notes,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory SavingsGoal.fromJson(Map<String, dynamic> json) {
    return SavingsGoal(
      id: json['id']?.toString() ??
          'goal_${DateTime.now().microsecondsSinceEpoch}',
      name: json['name']?.toString().trim().isNotEmpty == true
          ? json['name'].toString().trim()
          : 'Savings Goal',
      targetAmount: math.max(0.0, (json['targetAmount'] as num?)?.toDouble() ?? 0.0),
      currentAmount: math.max(0.0, (json['currentAmount'] as num?)?.toDouble() ?? 0.0),
      monthlyContribution: math.max(
          0.0, (json['monthlyContribution'] as num?)?.toDouble() ?? 0.0),
      targetDate: json['targetDate'] != null
          ? DateTime.tryParse(json['targetDate'].toString())
          : null,
      notes: json['notes']?.toString(),
      updatedAt: json['updatedAt'] != null
          ? (DateTime.tryParse(json['updatedAt'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}

class FinancialAccount {
  final String id;
  final String ownerName;
  final String ownerRelation;
  final String accountName;
  final String? institution;
  final FinancialAccountType type;
  final double balance;
  final double aprPercent;
  final double? minMonthlyPayment;
  final double? creditLimit;
  final int? dueDayOfMonth;
  final String? notes;
  final DateTime updatedAt;

  const FinancialAccount({
    required this.id,
    required this.ownerName,
    this.ownerRelation = 'Self',
    required this.accountName,
    this.institution,
    required this.type,
    required this.balance,
    this.aprPercent = 0.0,
    this.minMonthlyPayment,
    this.creditLimit,
    this.dueDayOfMonth,
    this.notes,
    required this.updatedAt,
  });

  bool get isDebt => type.isDebt;

  double get monthlyInterestCost =>
      isDebt && balance > 0 && aprPercent > 0
          ? balance * (aprPercent / 100.0) / 12.0
          : 0.0;

  double get annualInterestCost => monthlyInterestCost * 12.0;

  bool get usesEstimatedMinPayment =>
      isDebt && (minMonthlyPayment == null || minMonthlyPayment! <= 0);

  double get effectiveMinPayment {
    if (!isDebt || balance <= 0) return 0.0;
    if (minMonthlyPayment != null && minMonthlyPayment! > 0) {
      return math.min(balance, minMonthlyPayment!);
    }
    final floorPayment = math.max(25.0, monthlyInterestCost + balance * 0.01);
    return math.min(balance, floorPayment);
  }

  double? get utilizationPercent {
    if (!isDebt || creditLimit == null || creditLimit! <= 0) return null;
    return (balance / creditLimit!) * 100.0;
  }

  String get displayLabel {
    final trimmedOwner = ownerName.trim();
    if (trimmedOwner.isEmpty || trimmedOwner.toLowerCase() == 'me') {
      return accountName;
    }
    return "$trimmedOwner's $accountName";
  }

  FinancialAccount copyWith({
    String? id,
    String? ownerName,
    String? ownerRelation,
    String? accountName,
    String? institution,
    FinancialAccountType? type,
    double? balance,
    double? aprPercent,
    double? minMonthlyPayment,
    bool clearMinPayment = false,
    double? creditLimit,
    bool clearCreditLimit = false,
    int? dueDayOfMonth,
    String? notes,
    DateTime? updatedAt,
  }) {
    return FinancialAccount(
      id: id ?? this.id,
      ownerName: ownerName ?? this.ownerName,
      ownerRelation: ownerRelation ?? this.ownerRelation,
      accountName: accountName ?? this.accountName,
      institution: institution ?? this.institution,
      type: type ?? this.type,
      balance: balance ?? this.balance,
      aprPercent: aprPercent ?? this.aprPercent,
      minMonthlyPayment:
          clearMinPayment ? null : (minMonthlyPayment ?? this.minMonthlyPayment),
      creditLimit: clearCreditLimit ? null : (creditLimit ?? this.creditLimit),
      dueDayOfMonth: dueDayOfMonth ?? this.dueDayOfMonth,
      notes: notes ?? this.notes,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'ownerName': ownerName,
        'ownerRelation': ownerRelation,
        'accountName': accountName,
        if (institution != null) 'institution': institution,
        'type': type.name,
        'balance': balance,
        'aprPercent': aprPercent,
        if (minMonthlyPayment != null) 'minMonthlyPayment': minMonthlyPayment,
        if (creditLimit != null) 'creditLimit': creditLimit,
        if (dueDayOfMonth != null) 'dueDayOfMonth': dueDayOfMonth,
        if (notes != null) 'notes': notes,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory FinancialAccount.fromJson(Map<String, dynamic> json) {
    return FinancialAccount(
      id: json['id']?.toString() ??
          'acct_${DateTime.now().microsecondsSinceEpoch}',
      ownerName: (json['ownerName']?.toString().trim().isNotEmpty == true)
          ? json['ownerName'].toString().trim()
          : 'Me',
      ownerRelation:
          (json['ownerRelation']?.toString().trim().isNotEmpty == true)
              ? json['ownerRelation'].toString().trim()
              : 'Self',
      accountName: json['accountName']?.toString().trim() ?? 'Account',
      institution: json['institution']?.toString(),
      type: FinancialAccountType.fromName(json['type']?.toString()),
      balance: (json['balance'] as num?)?.toDouble() ?? 0.0,
      aprPercent: (json['aprPercent'] as num?)?.toDouble() ?? 0.0,
      minMonthlyPayment: (json['minMonthlyPayment'] as num?)?.toDouble(),
      creditLimit: (json['creditLimit'] as num?)?.toDouble(),
      dueDayOfMonth: (json['dueDayOfMonth'] as num?)?.toInt(),
      notes: json['notes']?.toString(),
      updatedAt: json['updatedAt'] != null
          ? (DateTime.tryParse(json['updatedAt'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}

class PersonAccountSummary {
  final String ownerName;
  final String ownerRelation;
  final List<FinancialAccount> accounts;
  final double cashBalance;
  final double totalDebt;
  final double netPosition;
  final double weightedApr;
  final double monthlyInterestCost;
  final double totalMinPayment;
  final FinancialAccount? highestAprDebt;
  final FinancialAccount? smallestDebt;

  const PersonAccountSummary({
    required this.ownerName,
    required this.ownerRelation,
    required this.accounts,
    required this.cashBalance,
    required this.totalDebt,
    required this.netPosition,
    required this.weightedApr,
    required this.monthlyInterestCost,
    required this.totalMinPayment,
    this.highestAprDebt,
    this.smallestDebt,
  });
}

class HouseholdAccountsSummary {
  final String? ownerFilter;
  final List<FinancialAccount> accounts;
  final List<FinancialAccount> cashAccounts;
  final List<FinancialAccount> debtAccounts;
  final List<PersonAccountSummary> people;
  final double totalCash;
  final double totalDebt;
  final double netPosition;
  final double weightedApr;
  final double monthlyInterestCost;
  final double annualInterestCost;
  final double totalMinPayment;
  final double totalCreditLimit;
  final double? creditUtilizationPercent;
  final List<IncomeOrGainEntry> incomeAndGains;
  final double recurringMonthlyIncome;
  final double oneTimeGainsTotal;
  final double monthlyLivingExpenses;
  final double monthlyNetSurplus;
  final double predictedMonthlyDebtPower;
  final double effectiveDebtAllocationPercent;

  const HouseholdAccountsSummary({
    this.ownerFilter,
    required this.accounts,
    required this.cashAccounts,
    required this.debtAccounts,
    required this.people,
    required this.totalCash,
    required this.totalDebt,
    required this.netPosition,
    required this.weightedApr,
    required this.monthlyInterestCost,
    required this.annualInterestCost,
    required this.totalMinPayment,
    required this.totalCreditLimit,
    this.creditUtilizationPercent,
    this.incomeAndGains = const [],
    this.recurringMonthlyIncome = 0.0,
    this.oneTimeGainsTotal = 0.0,
    this.monthlyLivingExpenses = 0.0,
    this.monthlyNetSurplus = 0.0,
    this.predictedMonthlyDebtPower = 0.0,
    this.effectiveDebtAllocationPercent = 100.0,
  });

  bool get hasIncomeOrGains => incomeAndGains.isNotEmpty;
}

class PayoffAccountOutcome {
  final FinancialAccount account;
  final int priorityOrder;
  final int? paidOffMonth;
  final double totalInterestPaid;
  final double lumpSumApplied;
  final String reason;

  const PayoffAccountOutcome({
    required this.account,
    required this.priorityOrder,
    required this.paidOffMonth,
    required this.totalInterestPaid,
    required this.lumpSumApplied,
    required this.reason,
  });
}

class PayoffPlanResult {
  final PayoffStrategy strategy;
  final int monthsToDebtFree;
  final DateTime? estimatedPayoffDate;
  final double totalDebtStart;
  final double totalInterestPaid;
  final double totalPaid;
  final double lumpSumApplied;
  final double extraMonthlyPayment;
  final bool hitMaxHorizon;
  final List<PayoffAccountOutcome> schedule;
  final double interestSavedVsMinimum;
  final int monthsSavedVsMinimum;

  const PayoffPlanResult({
    required this.strategy,
    required this.monthsToDebtFree,
    required this.estimatedPayoffDate,
    required this.totalDebtStart,
    required this.totalInterestPaid,
    required this.totalPaid,
    required this.lumpSumApplied,
    required this.extraMonthlyPayment,
    required this.hitMaxHorizon,
    required this.schedule,
    this.interestSavedVsMinimum = 0.0,
    this.monthsSavedVsMinimum = 0,
  });

  PayoffAccountOutcome? get firstTarget =>
      schedule.isNotEmpty ? schedule.first : null;
}

class DebtPayoffRecommendation {
  final HouseholdAccountsSummary summary;
  final PayoffPlanResult activePlan;
  final PayoffPlanResult minimumBaseline;
  final PayoffPlanResult avalanchePlan;
  final PayoffPlanResult snowballPlan;
  final PayoffPlanResult cashFlowPlan;
  final double emergencyBuffer;
  final double excessCashAboveBuffer;
  final double suggestedLumpSumFromCash;
  final double incomeExtraMonthlyUsed;
  final double oneTimeGainsApplied;
  final double manualExtraMonthly;
  final String? cashFlowWarning;
  final String headline;
  final String rationale;

  const DebtPayoffRecommendation({
    required this.summary,
    required this.activePlan,
    required this.minimumBaseline,
    required this.avalanchePlan,
    required this.snowballPlan,
    required this.cashFlowPlan,
    required this.emergencyBuffer,
    required this.excessCashAboveBuffer,
    required this.suggestedLumpSumFromCash,
    this.incomeExtraMonthlyUsed = 0.0,
    this.oneTimeGainsApplied = 0.0,
    this.manualExtraMonthly = 0.0,
    this.cashFlowWarning,
    required this.headline,
    required this.rationale,
  });
}

/// Manages multi-person/family financial accounts (cash, checking, savings,
/// credit cards, loans), income & capital/investment gains, weighted APR &
/// interest calculations, and Avalanche / Snowball / Cash-Flow debt payoff
/// simulations offline.
class AccountsDebtService extends ChangeNotifier {
  static const String _prefsKey = 'financial_accounts_v1';
  static const String _incomePrefsKey = 'financial_income_gains_v1';
  static const String _expensesPrefsKey = 'financial_monthly_expenses_v1';
  static const String _allocPrefsKey = 'financial_income_debt_alloc_v1';
  static const String _goalsPrefsKey = 'financial_savings_goals_v1';
  static const int _maxSimulationMonths = 600;

  final SharedPreferences? _prefs;
  List<FinancialAccount> _cache = [];
  List<IncomeOrGainEntry> _incomeCache = [];
  List<SavingsGoal> _goalsCache = [];
  double _monthlyLivingExpenses = 0.0;
  double? _customDebtAllocationPercent;

  AccountsDebtService([this._prefs]) {
    _cache = _loadFromPrefs();
    _incomeCache = _loadIncomeFromPrefs();
    _goalsCache = _loadGoalsFromPrefs();
    _monthlyLivingExpenses =
        math.max(0.0, _prefs?.getDouble(_expensesPrefsKey) ?? 0.0);
    final savedAlloc = _prefs?.getDouble(_allocPrefsKey);
    _customDebtAllocationPercent = savedAlloc?.clamp(0.0, 100.0);
  }

  List<FinancialAccount> _loadFromPrefs() {
    final raw = _prefs?.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw) as List;
      return decoded
          .whereType<Map>()
          .map((e) => FinancialAccount.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  List<IncomeOrGainEntry> _loadIncomeFromPrefs() {
    final raw = _prefs?.getString(_incomePrefsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw) as List;
      return decoded
          .whereType<Map>()
          .map((e) => IncomeOrGainEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  List<SavingsGoal> _loadGoalsFromPrefs() {
    final raw = _prefs?.getString(_goalsPrefsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw) as List;
      return decoded
          .whereType<Map>()
          .map((e) => SavingsGoal.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveToPrefs() async {
    final encoded = jsonEncode(_cache.map((a) => a.toJson()).toList());
    await _prefs?.setString(_prefsKey, encoded);
    notifyListeners();
  }

  Future<void> _saveIncomeToPrefs() async {
    final encoded = jsonEncode(_incomeCache.map((e) => e.toJson()).toList());
    await _prefs?.setString(_incomePrefsKey, encoded);
    notifyListeners();
  }

  Future<void> _saveGoalsToPrefs() async {
    final encoded = jsonEncode(_goalsCache.map((g) => g.toJson()).toList());
    await _prefs?.setString(_goalsPrefsKey, encoded);
    notifyListeners();
  }

  double get monthlyLivingExpenses => _monthlyLivingExpenses;
  double? get customDebtAllocationPercent => _customDebtAllocationPercent;

  double get effectiveDefaultAllocationPercent =>
      _customDebtAllocationPercent ??
      (_monthlyLivingExpenses > 0 ? 100.0 : 25.0);

  Future<void> setMonthlyLivingExpenses(double amount) async {
    _monthlyLivingExpenses = math.max(0.0, amount);
    await _prefs?.setDouble(_expensesPrefsKey, _monthlyLivingExpenses);
    notifyListeners();
  }

  Future<void> setDebtAllocationPercent(double? percent) async {
    _customDebtAllocationPercent = percent?.clamp(0.0, 100.0);
    if (_customDebtAllocationPercent == null) {
      await _prefs?.remove(_allocPrefsKey);
    } else {
      await _prefs?.setDouble(_allocPrefsKey, _customDebtAllocationPercent!);
    }
    notifyListeners();
  }

  List<IncomeOrGainEntry> getIncomeAndGains({String? ownerFilter}) {
    final filterNorm = _normalizeOwnerFilter(ownerFilter);
    final items = _incomeCache.where((e) {
      if (filterNorm == null) return true;
      return e.ownerName.trim().toLowerCase() == filterNorm;
    }).toList();
    items.sort((a, b) {
      if (a.isOneTime != b.isOneTime) return a.isOneTime ? 1 : -1;
      return b.monthlyEquivalent != a.monthlyEquivalent
          ? b.monthlyEquivalent.compareTo(a.monthlyEquivalent)
          : b.amount.compareTo(a.amount);
    });
    return List.unmodifiable(items);
  }

  Future<IncomeOrGainEntry> upsertIncomeOrGain({
    String? id,
    String ownerName = 'Me',
    required String sourceName,
    required IncomeSourceKind kind,
    required double amount,
    required IncomeFrequency frequency,
    String? notes,
  }) async {
    final cleanOwner = ownerName.trim().isEmpty ? 'Me' : ownerName.trim();
    final cleanSource =
        sourceName.trim().isEmpty ? kind.label : sourceName.trim();
    final idx = id != null ? _incomeCache.indexWhere((e) => e.id == id) : -1;
    final entry = IncomeOrGainEntry(
      id: id ??
          'inc_${DateTime.now().microsecondsSinceEpoch}_${_incomeCache.length}',
      ownerName: cleanOwner,
      sourceName: cleanSource,
      kind: kind,
      amount: math.max(0.0, amount),
      frequency: frequency,
      notes: notes?.trim().isEmpty == true ? null : notes?.trim(),
      updatedAt: DateTime.now(),
    );
    if (idx >= 0) {
      _incomeCache[idx] = entry;
    } else {
      _incomeCache.add(entry);
    }
    await _saveIncomeToPrefs();
    return entry;
  }

  Future<bool> deleteIncomeOrGain(String id) async {
    final before = _incomeCache.length;
    _incomeCache.removeWhere((e) => e.id == id);
    if (_incomeCache.length != before) {
      await _saveIncomeToPrefs();
      return true;
    }
    return false;
  }

  List<Map<String, dynamic>> exportIncomeJsonList() =>
      _incomeCache.map((e) => e.toJson()).toList();

  Future<int> importIncomeFromJsonList(
    List<dynamic> rawItems, {
    bool replaceExisting = false,
  }) async {
    if (replaceExisting) {
      _incomeCache.clear();
    }
    var count = 0;
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final entry = IncomeOrGainEntry.fromJson(Map<String, dynamic>.from(raw));
      final existingIdx = _incomeCache.indexWhere((e) =>
          e.id == entry.id ||
          (e.ownerName.toLowerCase() == entry.ownerName.toLowerCase() &&
              e.sourceName.toLowerCase() == entry.sourceName.toLowerCase() &&
              e.frequency == entry.frequency));
      if (existingIdx >= 0) {
        _incomeCache[existingIdx] = entry;
      } else {
        _incomeCache.add(entry);
      }
      count++;
    }
    await _saveIncomeToPrefs();
    return count;
  }

  List<FinancialAccount> getAccounts({String? ownerFilter}) {
    final filterNorm = _normalizeOwnerFilter(ownerFilter);
    final items = _cache.where((a) {
      if (filterNorm == null) return true;
      return a.ownerName.trim().toLowerCase() == filterNorm;
    }).toList();
    items.sort((a, b) {
      if (a.isDebt != b.isDebt) return a.isDebt ? 1 : -1;
      if (a.isDebt && b.isDebt) {
        final aprCmp = b.aprPercent.compareTo(a.aprPercent);
        if (aprCmp != 0) return aprCmp;
      }
      return b.balance.compareTo(a.balance);
    });
    return List.unmodifiable(items);
  }

  List<String> getOwners() {
    final seen = <String, String>{};
    for (final a in _cache) {
      final key = a.ownerName.trim().toLowerCase();
      seen.putIfAbsent(key, () => a.ownerName.trim());
    }
    for (final inc in _incomeCache) {
      final key = inc.ownerName.trim().toLowerCase();
      seen.putIfAbsent(key, () => inc.ownerName.trim());
    }
    final list = seen.values.toList();
    list.sort((a, b) {
      if (a.toLowerCase() == 'me') return -1;
      if (b.toLowerCase() == 'me') return 1;
      return a.toLowerCase().compareTo(b.toLowerCase());
    });
    return list;
  }

  FinancialAccount? findById(String id) {
    for (final a in _cache) {
      if (a.id == id) return a;
    }
    return null;
  }

  FinancialAccount? findBestMatch({
    required String query,
    String? ownerName,
  }) {
    final q = query.trim().toLowerCase();
    final ownerNorm = _normalizeOwnerFilter(ownerName);
    if (q.isEmpty) return null;

    for (final a in _cache) {
      if (ownerNorm != null && a.ownerName.trim().toLowerCase() != ownerNorm) {
        continue;
      }
      if (a.accountName.toLowerCase() == q ||
          a.displayLabel.toLowerCase() == q) {
        return a;
      }
    }
    for (final a in _cache) {
      if (ownerNorm != null && a.ownerName.trim().toLowerCase() != ownerNorm) {
        continue;
      }
      final hay =
          '${a.ownerName} ${a.accountName} ${a.institution ?? ''} ${a.type.label} ${a.notes ?? ''}'
              .toLowerCase();
      if (hay.contains(q) || q.contains(a.accountName.toLowerCase())) {
        return a;
      }
    }
    return null;
  }

  Future<FinancialAccount> upsertAccount({
    String? id,
    required String ownerName,
    String ownerRelation = 'Self',
    required String accountName,
    String? institution,
    required FinancialAccountType type,
    required double balance,
    double aprPercent = 0.0,
    double? minMonthlyPayment,
    double? creditLimit,
    int? dueDayOfMonth,
    String? notes,
  }) async {
    final cleanOwner = ownerName.trim().isEmpty ? 'Me' : ownerName.trim();
    final cleanRel = ownerRelation.trim().isEmpty
        ? (cleanOwner.toLowerCase() == 'me' ? 'Self' : 'Family')
        : ownerRelation.trim();
    final cleanName =
        accountName.trim().isEmpty ? type.label : accountName.trim();

    final idx = id != null ? _cache.indexWhere((a) => a.id == id) : -1;
    final account = FinancialAccount(
      id: id ??
          'acct_${DateTime.now().microsecondsSinceEpoch}_${_cache.length}',
      ownerName: cleanOwner,
      ownerRelation: cleanRel,
      accountName: cleanName,
      institution: institution?.trim().isEmpty == true ? null : institution?.trim(),
      type: type,
      balance: math.max(0.0, balance),
      aprPercent: type.isDebt ? math.max(0.0, aprPercent) : math.max(0.0, aprPercent),
      minMonthlyPayment: (type.isDebt && minMonthlyPayment != null && minMonthlyPayment > 0)
          ? minMonthlyPayment
          : null,
      creditLimit: (type.isDebt && creditLimit != null && creditLimit > 0)
          ? creditLimit
          : null,
      dueDayOfMonth: dueDayOfMonth,
      notes: notes?.trim().isEmpty == true ? null : notes?.trim(),
      updatedAt: DateTime.now(),
    );

    if (idx >= 0) {
      _cache[idx] = account;
    } else {
      _cache.add(account);
    }
    await _saveToPrefs();
    return account;
  }

  Future<FinancialAccount?> updateBalanceAndApr({
    required String id,
    double? balance,
    double? aprPercent,
    double? minMonthlyPayment,
    double? creditLimit,
  }) async {
    final idx = _cache.indexWhere((a) => a.id == id);
    if (idx < 0) return null;
    final current = _cache[idx];
    final updated = current.copyWith(
      balance: balance != null ? math.max(0.0, balance) : null,
      aprPercent: aprPercent != null ? math.max(0.0, aprPercent) : null,
      minMonthlyPayment:
          minMonthlyPayment != null && minMonthlyPayment > 0 ? minMonthlyPayment : null,
      creditLimit: creditLimit != null && creditLimit > 0 ? creditLimit : null,
      updatedAt: DateTime.now(),
    );
    _cache[idx] = updated;
    await _saveToPrefs();
    return updated;
  }

  Future<bool> deleteAccount(String id) async {
    final before = _cache.length;
    _cache.removeWhere((a) => a.id == id);
    if (_cache.length != before) {
      await _saveToPrefs();
      return true;
    }
    return false;
  }

  Future<void> clearAll() async {
    _cache.clear();
    _incomeCache.clear();
    _goalsCache.clear();
    _monthlyLivingExpenses = 0.0;
    _customDebtAllocationPercent = null;
    await _prefs?.remove(_prefsKey);
    await _prefs?.remove(_incomePrefsKey);
    await _prefs?.remove(_expensesPrefsKey);
    await _prefs?.remove(_allocPrefsKey);
    await _prefs?.remove(_goalsPrefsKey);
    notifyListeners();
  }

  // --- Savings Goals / Sinking Funds ---

  List<SavingsGoal> getSavingsGoals() {
    final copy = List<SavingsGoal>.from(_goalsCache);
    copy.sort((a, b) {
      if (a.isCompleted != b.isCompleted) return a.isCompleted ? 1 : -1;
      return b.progressPercent.compareTo(a.progressPercent);
    });
    return List.unmodifiable(copy);
  }

  SavingsGoal? findGoalById(String id) {
    for (final g in _goalsCache) {
      if (g.id == id) return g;
    }
    return null;
  }

  SavingsGoal? findBestGoalMatch(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return null;
    for (final g in _goalsCache) {
      if (g.name.toLowerCase() == q) return g;
    }
    for (final g in _goalsCache) {
      if (g.name.toLowerCase().contains(q) || q.contains(g.name.toLowerCase())) {
        return g;
      }
    }
    return null;
  }

  Future<SavingsGoal> upsertSavingsGoal({
    String? id,
    required String name,
    required double targetAmount,
    double currentAmount = 0.0,
    double monthlyContribution = 0.0,
    DateTime? targetDate,
    String? notes,
  }) async {
    final cleanName = name.trim().isEmpty ? 'Savings Goal' : name.trim();
    final idx = id != null ? _goalsCache.indexWhere((g) => g.id == id) : -1;
    final goal = SavingsGoal(
      id: id ??
          'goal_${DateTime.now().microsecondsSinceEpoch}_${_goalsCache.length}',
      name: cleanName,
      targetAmount: math.max(0.0, targetAmount),
      currentAmount: math.max(0.0, currentAmount),
      monthlyContribution: math.max(0.0, monthlyContribution),
      targetDate: targetDate,
      notes: notes?.trim().isEmpty == true ? null : notes?.trim(),
      updatedAt: DateTime.now(),
    );
    if (idx >= 0) {
      _goalsCache[idx] = goal;
    } else {
      _goalsCache.add(goal);
    }
    await _saveGoalsToPrefs();
    return goal;
  }

  Future<SavingsGoal?> contributeToGoal(String id, double delta) async {
    final idx = _goalsCache.indexWhere((g) => g.id == id);
    if (idx < 0) return null;
    final cur = _goalsCache[idx];
    final updated = cur.copyWith(
      currentAmount: math.max(0.0, cur.currentAmount + delta),
      updatedAt: DateTime.now(),
    );
    _goalsCache[idx] = updated;
    await _saveGoalsToPrefs();
    return updated;
  }

  Future<bool> deleteSavingsGoal(String id) async {
    final before = _goalsCache.length;
    _goalsCache.removeWhere((g) => g.id == id);
    if (_goalsCache.length != before) {
      await _saveGoalsToPrefs();
      return true;
    }
    return false;
  }

  List<Map<String, dynamic>> exportSavingsGoalsJsonList() =>
      _goalsCache.map((g) => g.toJson()).toList();

  Future<int> importSavingsGoalsFromJsonList(
    List<dynamic> rawItems, {
    bool replaceExisting = false,
  }) async {
    if (replaceExisting) {
      _goalsCache.clear();
    }
    var count = 0;
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final goal = SavingsGoal.fromJson(Map<String, dynamic>.from(raw));
      final idx = _goalsCache.indexWhere((g) =>
          g.id == goal.id || g.name.toLowerCase() == goal.name.toLowerCase());
      if (idx >= 0) {
        _goalsCache[idx] = goal;
      } else {
        _goalsCache.add(goal);
      }
      count++;
    }
    await _saveGoalsToPrefs();
    return count;
  }

  /// Updates linked local account balance(s) when a manual transaction or
  /// internal transfer/card payment is recorded or reversed (`direction = -1`).
  Future<void> applyTransactionToAccounts({
    required TransactionKind kind,
    required double amount,
    String? accountId,
    String? toAccountId,
    double direction = 1.0,
  }) async {
    if (amount <= 0) return;
    final signed = amount * direction;
    var changed = false;

    void adjustIndex(int idx, double delta) {
      final acct = _cache[idx];
      _cache[idx] = acct.copyWith(
        balance: math.max(0.0, acct.balance + delta),
        updatedAt: DateTime.now(),
      );
      changed = true;
    }

    if (accountId != null) {
      final srcIdx = _cache.indexWhere((a) => a.id == accountId);
      if (srcIdx >= 0) {
        final src = _cache[srcIdx];
        switch (kind) {
          case TransactionKind.expense:
            // Spending increases debt card balances or deducts from cash/checking.
            adjustIndex(srcIdx, src.isDebt ? signed : -signed);
            break;
          case TransactionKind.income:
            // Income increases cash/checking balances or credits down debt.
            adjustIndex(srcIdx, src.isDebt ? -signed : signed);
            break;
          case TransactionKind.transfer:
            // Transferring OUT of source decreases cash or advances debt balance.
            adjustIndex(srcIdx, src.isDebt ? signed : -signed);
            break;
        }
      }
    }

    if (kind == TransactionKind.transfer && toAccountId != null) {
      final dstIdx = _cache.indexWhere((a) => a.id == toAccountId);
      if (dstIdx >= 0) {
        final dst = _cache[dstIdx];
        // Transferring INTO checking adds cash; transferring INTO debt pays down balance.
        adjustIndex(dstIdx, dst.isDebt ? -signed : signed);
      }
    }

    if (changed) {
      await _saveToPrefs();
    }
  }

  List<Map<String, dynamic>> exportJsonList() =>
      _cache.map((a) => a.toJson()).toList();

  Future<int> importFromJsonList(
    List<dynamic> rawItems, {
    bool replaceExisting = false,
  }) async {
    if (replaceExisting) {
      _cache.clear();
    }
    var count = 0;
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final acct = FinancialAccount.fromJson(Map<String, dynamic>.from(raw));
      final existingIdx = _cache.indexWhere((a) =>
          a.id == acct.id ||
          (a.ownerName.toLowerCase() == acct.ownerName.toLowerCase() &&
              a.accountName.toLowerCase() == acct.accountName.toLowerCase()));
      if (existingIdx >= 0) {
        _cache[existingIdx] = acct;
      } else {
        _cache.add(acct);
      }
      count++;
    }
    await _saveToPrefs();
    return count;
  }

  HouseholdAccountsSummary summarize({
    String? ownerFilter,
    double? overrideMonthlyExpenses,
    double? overrideAllocationPercent,
  }) {
    final filtered = getAccounts(ownerFilter: ownerFilter);
    final cashAccounts = filtered.where((a) => !a.isDebt).toList();
    final debtAccounts = filtered.where((a) => a.isDebt).toList();
    final incomeEntries = getIncomeAndGains(ownerFilter: ownerFilter);
    final recurringIncome = incomeEntries.fold<double>(
      0.0,
      (s, e) => s + e.monthlyEquivalent,
    );
    final oneTimeGains = incomeEntries
        .where((e) => e.isOneTime)
        .fold<double>(0.0, (s, e) => s + e.amount);
    final expenses = math.max(
      0.0,
      overrideMonthlyExpenses ?? _monthlyLivingExpenses,
    );
    final netSurplus = recurringIncome - expenses;
    final allocPct = (overrideAllocationPercent ??
            _customDebtAllocationPercent ??
            (expenses > 0 ? 100.0 : 25.0))
        .clamp(0.0, 100.0);

    final totalCash = cashAccounts.fold<double>(0.0, (s, a) => s + a.balance);
    final totalDebt = debtAccounts.fold<double>(0.0, (s, a) => s + a.balance);
    final weightedNumer = debtAccounts.fold<double>(
        0.0, (s, a) => s + (a.balance * a.aprPercent));
    final weightedApr = totalDebt > 0 ? weightedNumer / totalDebt : 0.0;
    final monthlyInterest =
        debtAccounts.fold<double>(0.0, (s, a) => s + a.monthlyInterestCost);
    final totalMinPayment =
        debtAccounts.fold<double>(0.0, (s, a) => s + a.effectiveMinPayment);

    final double predictedDebtPower;
    if (recurringIncome <= 0) {
      predictedDebtPower = 0.0;
    } else if (expenses > 0) {
      final surplusAboveMins = math.max(0.0, netSurplus - totalMinPayment);
      predictedDebtPower = surplusAboveMins * (allocPct / 100.0);
    } else {
      predictedDebtPower = recurringIncome * (allocPct / 100.0);
    }

    var totalCreditLimit = 0.0;
    var creditLimitUsed = 0.0;
    for (final d in debtAccounts) {
      if (d.creditLimit != null && d.creditLimit! > 0) {
        totalCreditLimit += d.creditLimit!;
        creditLimitUsed += d.balance;
      }
    }
    final creditUtil =
        totalCreditLimit > 0 ? (creditLimitUsed / totalCreditLimit) * 100.0 : null;

    // Group per person
    final byOwner = <String, List<FinancialAccount>>{};
    for (final a in filtered) {
      byOwner.putIfAbsent(a.ownerName.trim().toLowerCase(), () => []).add(a);
    }

    final people = <PersonAccountSummary>[];
    for (final entry in byOwner.entries) {
      final list = entry.value;
      final ownerDisplay = list.first.ownerName;
      final relDisplay = list.first.ownerRelation;
      final pCash = list
          .where((a) => !a.isDebt)
          .fold<double>(0.0, (s, a) => s + a.balance);
      final pDebts = list.where((a) => a.isDebt).toList();
      final pDebtTotal = pDebts.fold<double>(0.0, (s, a) => s + a.balance);
      final pWeightedApr = pDebtTotal > 0
          ? pDebts.fold<double>(0.0, (s, a) => s + a.balance * a.aprPercent) /
              pDebtTotal
          : 0.0;
      final pMonthlyInt =
          pDebts.fold<double>(0.0, (s, a) => s + a.monthlyInterestCost);
      final pMinPay =
          pDebts.fold<double>(0.0, (s, a) => s + a.effectiveMinPayment);

      final activeDebts = pDebts.where((d) => d.balance > 0).toList();
      FinancialAccount? highestApr;
      FinancialAccount? smallest;
      if (activeDebts.isNotEmpty) {
        highestApr = activeDebts.reduce((a, b) =>
            a.aprPercent > b.aprPercent ||
                    (a.aprPercent == b.aprPercent && a.balance < b.balance)
                ? a
                : b);
        smallest = activeDebts.reduce((a, b) =>
            a.balance < b.balance ||
                    (a.balance == b.balance && a.aprPercent > b.aprPercent)
                ? a
                : b);
      }

      people.add(PersonAccountSummary(
        ownerName: ownerDisplay,
        ownerRelation: relDisplay,
        accounts: list,
        cashBalance: pCash,
        totalDebt: pDebtTotal,
        netPosition: pCash - pDebtTotal,
        weightedApr: pWeightedApr,
        monthlyInterestCost: pMonthlyInt,
        totalMinPayment: pMinPay,
        highestAprDebt: highestApr,
        smallestDebt: smallest,
      ));
    }

    people.sort((a, b) {
      if (a.ownerName.toLowerCase() == 'me') return -1;
      if (b.ownerName.toLowerCase() == 'me') return 1;
      return b.totalDebt.compareTo(a.totalDebt);
    });

    return HouseholdAccountsSummary(
      ownerFilter: ownerFilter,
      accounts: filtered,
      cashAccounts: cashAccounts,
      debtAccounts: debtAccounts,
      people: people,
      totalCash: totalCash,
      totalDebt: totalDebt,
      netPosition: totalCash - totalDebt,
      weightedApr: weightedApr,
      monthlyInterestCost: monthlyInterest,
      annualInterestCost: monthlyInterest * 12.0,
      totalMinPayment: totalMinPayment,
      totalCreditLimit: totalCreditLimit,
      creditUtilizationPercent: creditUtil,
      incomeAndGains: incomeEntries,
      recurringMonthlyIncome: recurringIncome,
      oneTimeGainsTotal: oneTimeGains,
      monthlyLivingExpenses: expenses,
      monthlyNetSurplus: netSurplus,
      predictedMonthlyDebtPower: predictedDebtPower,
      effectiveDebtAllocationPercent: allocPct,
    );
  }

  /// Runs a deterministic month-by-month debt amortization simulation.
  PayoffPlanResult simulatePayoffPlan({
    String? ownerFilter,
    PayoffStrategy strategy = PayoffStrategy.avalanche,
    double extraMonthlyPayment = 0.0,
    double lumpSumFromCash = 0.0,
    DateTime? startDate,
    PayoffPlanResult? baselineForComparison,
  }) {
    final debts = getAccounts(ownerFilter: ownerFilter)
        .where((a) => a.isDebt && a.balance > 0.005)
        .toList();
    if (debts.isEmpty) {
      return PayoffPlanResult(
        strategy: strategy,
        monthsToDebtFree: 0,
        estimatedPayoffDate: startDate ?? DateTime.now(),
        totalDebtStart: 0.0,
        totalInterestPaid: 0.0,
        totalPaid: 0.0,
        lumpSumApplied: 0.0,
        extraMonthlyPayment: math.max(0.0, extraMonthlyPayment),
        hitMaxHorizon: false,
        schedule: const [],
      );
    }

    final prioritized = _sortByStrategy(debts, strategy);
    final totalDebtStart = debts.fold<double>(0.0, (s, d) => s + d.balance);
    final states = [
      for (var i = 0; i < prioritized.length; i++)
        _DebtSimState(
          account: prioritized[i],
          priorityOrder: i + 1,
          remaining: prioritized[i].balance,
          minPayment: prioritized[i].effectiveMinPayment,
        ),
    ];

    var actualLumpSum = 0.0;
    if (lumpSumFromCash > 0 && strategy != PayoffStrategy.minimumOnly) {
      var remainingLump = lumpSumFromCash;
      for (final st in states) {
        if (remainingLump <= 0.005) break;
        final pay = math.min(st.remaining, remainingLump);
        st.remaining -= pay;
        st.lumpSumApplied += pay;
        st.totalPaid += pay;
        actualLumpSum += pay;
        remainingLump -= pay;
        if (st.remaining <= 0.005) {
          st.remaining = 0.0;
          st.paidOffMonth = 0;
        }
      }
    }

    final baseMonthlyPool =
        states.fold<double>(0.0, (s, st) => s + st.minPayment);
    final monthlyExtra = strategy == PayoffStrategy.minimumOnly
        ? 0.0
        : math.max(0.0, extraMonthlyPayment);

    var month = 0;
    var hitMax = false;
    while (states.any((s) => s.remaining > 0.005)) {
      if (month >= _maxSimulationMonths) {
        hitMax = true;
        break;
      }
      month++;

      // 1. Accrue monthly interest
      for (final st in states) {
        if (st.remaining <= 0.005) continue;
        final interest = st.remaining * (st.account.aprPercent / 100.0 / 12.0);
        st.remaining += interest;
        st.totalInterestPaid += interest;
      }

      if (strategy == PayoffStrategy.minimumOnly) {
        // Baseline pays only each active debt's own minimum without snowballing freed minimums.
        for (final st in states) {
          if (st.remaining <= 0.005) continue;
          final payment = math.min(st.remaining, st.minPayment);
          st.remaining -= payment;
          st.totalPaid += payment;
          if (st.remaining <= 0.005) {
            st.remaining = 0.0;
            st.paidOffMonth = month;
          }
        }
        continue;
      }

      // 2. Pay required minimums across all active debts from the monthly pool
      var poolLeft = baseMonthlyPool + monthlyExtra;
      for (final st in states) {
        if (st.remaining <= 0.005 || poolLeft <= 0.0) continue;
        final minPay = math.min(poolLeft, math.min(st.remaining, st.minPayment));
        st.remaining -= minPay;
        st.totalPaid += minPay;
        poolLeft -= minPay;
        if (st.remaining <= 0.005) {
          st.remaining = 0.0;
          st.paidOffMonth = month;
        }
      }

      // 3. Direct freed minimums + extra monthly payment toward target debt(s)
      for (final st in states) {
        if (poolLeft <= 0.005) break;
        if (st.remaining <= 0.005) continue;
        final extraPay = math.min(st.remaining, poolLeft);
        st.remaining -= extraPay;
        st.totalPaid += extraPay;
        poolLeft -= extraPay;
        if (st.remaining <= 0.005) {
          st.remaining = 0.0;
          st.paidOffMonth = month;
        }
      }
    }

    final totalInterestPaid =
        states.fold<double>(0.0, (s, st) => s + st.totalInterestPaid);
    final totalPaid = states.fold<double>(0.0, (s, st) => s + st.totalPaid);

    final anchor = startDate ?? DateTime.now();
    final estimatedDate =
        hitMax ? null : DateTime(anchor.year, anchor.month + month, anchor.day);

    final schedule = states
        .map((st) => PayoffAccountOutcome(
              account: st.account,
              priorityOrder: st.priorityOrder,
              paidOffMonth: st.paidOffMonth,
              totalInterestPaid: st.totalInterestPaid,
              lumpSumApplied: st.lumpSumApplied,
              reason: _priorityReason(
                st.account,
                strategy,
                priorityOrder: st.priorityOrder,
              ),
            ))
        .toList();

    final baseline = baselineForComparison;
    final interestSaved = baseline != null
        ? math.max(0.0, baseline.totalInterestPaid - totalInterestPaid)
        : 0.0;
    final monthsSaved = baseline != null && !hitMax
        ? math.max(0, baseline.monthsToDebtFree - month)
        : 0;

    return PayoffPlanResult(
      strategy: strategy,
      monthsToDebtFree: month,
      estimatedPayoffDate: estimatedDate,
      totalDebtStart: totalDebtStart,
      totalInterestPaid: totalInterestPaid,
      totalPaid: totalPaid,
      lumpSumApplied: actualLumpSum,
      extraMonthlyPayment: monthlyExtra,
      hitMaxHorizon: hitMax,
      schedule: schedule,
      interestSavedVsMinimum: interestSaved,
      monthsSavedVsMinimum: monthsSaved,
    );
  }

  DebtPayoffRecommendation buildRecommendation({
    String? ownerFilter,
    PayoffStrategy strategy = PayoffStrategy.avalanche,
    double extraMonthlyPayment = 0.0,
    bool useExcessCash = false,
    double emergencyBuffer = 1000.0,
    bool includeIncomeAndGains = true,
    bool applyOneTimeGains = true,
    double? overrideMonthlyExpenses,
    double? overrideAllocationPercent,
    DateTime? startDate,
  }) {
    final summary = summarize(
      ownerFilter: ownerFilter,
      overrideMonthlyExpenses: overrideMonthlyExpenses,
      overrideAllocationPercent: overrideAllocationPercent,
    );
    final safeBuffer = math.max(0.0, emergencyBuffer);
    final excessCash = math.max(0.0, summary.totalCash - safeBuffer);
    final cashLumpSum =
        useExcessCash ? math.min(excessCash, summary.totalDebt) : 0.0;
    final gainsLumpSum = (includeIncomeAndGains && applyOneTimeGains)
        ? math.min(
            summary.oneTimeGainsTotal,
            math.max(0.0, summary.totalDebt - cashLumpSum),
          )
        : 0.0;
    final lumpSum = cashLumpSum + gainsLumpSum;

    final incomeExtra =
        includeIncomeAndGains ? summary.predictedMonthlyDebtPower : 0.0;
    final manualExtra = math.max(0.0, extraMonthlyPayment);
    final totalExtraMonthly = manualExtra + incomeExtra;

    String? cashFlowWarning;
    if (summary.totalDebt > 0 &&
        summary.recurringMonthlyIncome > 0 &&
        summary.monthlyLivingExpenses > 0 &&
        summary.monthlyNetSurplus < summary.totalMinPayment) {
      final shortfall = summary.totalMinPayment - summary.monthlyNetSurplus;
      cashFlowWarning =
          'Monthly income minus expenses leaves a \$${shortfall.toStringAsFixed(0)}/mo shortfall below required debt minimums (\$${summary.totalMinPayment.toStringAsFixed(0)}/mo). Consider cutting expenses or adding income.';
    }

    final minimumBaseline = simulatePayoffPlan(
      ownerFilter: ownerFilter,
      strategy: PayoffStrategy.minimumOnly,
      extraMonthlyPayment: 0.0,
      lumpSumFromCash: 0.0,
      startDate: startDate,
    );
    final avalanchePlan = simulatePayoffPlan(
      ownerFilter: ownerFilter,
      strategy: PayoffStrategy.avalanche,
      extraMonthlyPayment: totalExtraMonthly,
      lumpSumFromCash: lumpSum,
      startDate: startDate,
      baselineForComparison: minimumBaseline,
    );
    final snowballPlan = simulatePayoffPlan(
      ownerFilter: ownerFilter,
      strategy: PayoffStrategy.snowball,
      extraMonthlyPayment: totalExtraMonthly,
      lumpSumFromCash: lumpSum,
      startDate: startDate,
      baselineForComparison: minimumBaseline,
    );
    final cashFlowPlan = simulatePayoffPlan(
      ownerFilter: ownerFilter,
      strategy: PayoffStrategy.cashFlowIndex,
      extraMonthlyPayment: totalExtraMonthly,
      lumpSumFromCash: lumpSum,
      startDate: startDate,
      baselineForComparison: minimumBaseline,
    );

    final activePlan = switch (strategy) {
      PayoffStrategy.avalanche => avalanchePlan,
      PayoffStrategy.snowball => snowballPlan,
      PayoffStrategy.cashFlowIndex => cashFlowPlan,
      PayoffStrategy.minimumOnly => minimumBaseline,
    };

    if (summary.totalDebt <= 0) {
      return DebtPayoffRecommendation(
        summary: summary,
        activePlan: activePlan,
        minimumBaseline: minimumBaseline,
        avalanchePlan: avalanchePlan,
        snowballPlan: snowballPlan,
        cashFlowPlan: cashFlowPlan,
        emergencyBuffer: safeBuffer,
        excessCashAboveBuffer: excessCash,
        suggestedLumpSumFromCash: 0.0,
        incomeExtraMonthlyUsed: incomeExtra,
        oneTimeGainsApplied: gainsLumpSum,
        manualExtraMonthly: manualExtra,
        headline: summary.totalCash > 0 || summary.hasIncomeOrGains
            ? 'Debt-free! Put your cash & income to work.'
            : 'No debts tracked yet.',
        rationale: summary.hasIncomeOrGains
            ? 'You have \$${summary.recurringMonthlyIncome.toStringAsFixed(0)}/mo in recurring income'
                '${summary.oneTimeGainsTotal > 0 ? " and \$${summary.oneTimeGainsTotal.toStringAsFixed(0)} in one-time gains" : ""}'
                ' with \$0.00 in debt.'
            : summary.totalCash > 0
                ? 'You have \$${summary.totalCash.toStringAsFixed(2)} across your accounts and \$0.00 in debt.'
                : 'Add checking/savings balances, income/gains, and credit cards or loans to predict your debt payoff timeline.',
      );
    }

    final target = activePlan.firstTarget!.account;
    final targetLabel = target.displayLabel;
    final headline =
        'Pay $targetLabel first (${target.aprPercent.toStringAsFixed(2)}% APR)';

    final buf = StringBuffer();
    if (strategy == PayoffStrategy.snowball) {
      buf.write(
        '$targetLabel has the smallest balance (\$${target.balance.toStringAsFixed(2)} at ${target.aprPercent.toStringAsFixed(2)}% APR) so eliminating it first frees \$${target.effectiveMinPayment.toStringAsFixed(2)}/mo fastest.',
      );
    } else if (strategy == PayoffStrategy.cashFlowIndex) {
      buf.write(
        '$targetLabel has the best Cash Flow Index (frees \$${target.effectiveMinPayment.toStringAsFixed(2)}/mo per dollar paid), relieving monthly pressure sooner.',
      );
    } else {
      buf.write(
        '$targetLabel carries the highest APR at ${target.aprPercent.toStringAsFixed(2)}% (costing ~\$${target.monthlyInterestCost.toStringAsFixed(2)}/mo in interest alone).',
      );
    }

    if (incomeExtra > 0.5 || gainsLumpSum > 0.5) {
      final parts = <String>[
        if (incomeExtra > 0.5) '+\$${incomeExtra.toStringAsFixed(0)}/mo from income',
        if (gainsLumpSum > 0.5) '\$${gainsLumpSum.toStringAsFixed(0)} from gains',
      ];
      buf.write(
        ' Applying ${parts.join(' and ')} puts you debt-free in ${activePlan.hitMaxHorizon ? '600+ mo' : '${activePlan.monthsToDebtFree} month(s)'}.',
      );
    }

    if (activePlan.interestSavedVsMinimum > 0.5) {
      buf.write(
        ' Following this plan saves \$${activePlan.interestSavedVsMinimum.toStringAsFixed(0)} in interest'
        '${activePlan.monthsSavedVsMinimum > 0 ? " and ${activePlan.monthsSavedVsMinimum} month(s)" : ""} vs paying minimums.',
      );
    }
    if (!useExcessCash && excessCash >= 100 && target.aprPercent >= 8.0) {
      final deploy = math.min(excessCash, summary.totalDebt);
      buf.write(
        ' Tip: After keeping a \$${safeBuffer.toStringAsFixed(0)} cash buffer, you have \$${deploy.toStringAsFixed(0)} available to knock down ${target.aprPercent.toStringAsFixed(1)}% APR debt immediately.',
      );
    }

    return DebtPayoffRecommendation(
      summary: summary,
      activePlan: activePlan,
      minimumBaseline: minimumBaseline,
      avalanchePlan: avalanchePlan,
      snowballPlan: snowballPlan,
      cashFlowPlan: cashFlowPlan,
      emergencyBuffer: safeBuffer,
      excessCashAboveBuffer: excessCash,
      suggestedLumpSumFromCash: cashLumpSum,
      incomeExtraMonthlyUsed: incomeExtra,
      oneTimeGainsApplied: gainsLumpSum,
      manualExtraMonthly: manualExtra,
      cashFlowWarning: cashFlowWarning,
      headline: headline,
      rationale: buf.toString(),
    );
  }

  List<FinancialAccount> _sortByStrategy(
    List<FinancialAccount> debts,
    PayoffStrategy strategy,
  ) {
    final copy = List<FinancialAccount>.from(debts);
    copy.sort((a, b) {
      switch (strategy) {
        case PayoffStrategy.avalanche:
          final aprCmp = b.aprPercent.compareTo(a.aprPercent);
          if (aprCmp != 0) return aprCmp;
          return a.balance.compareTo(b.balance);
        case PayoffStrategy.snowball:
          final balCmp = a.balance.compareTo(b.balance);
          if (balCmp != 0) return balCmp;
          return b.aprPercent.compareTo(a.aprPercent);
        case PayoffStrategy.cashFlowIndex:
          final cfiA = a.effectiveMinPayment > 0
              ? a.balance / a.effectiveMinPayment
              : double.infinity;
          final cfiB = b.effectiveMinPayment > 0
              ? b.balance / b.effectiveMinPayment
              : double.infinity;
          final cfiCmp = cfiA.compareTo(cfiB);
          if (cfiCmp != 0) return cfiCmp;
          return b.aprPercent.compareTo(a.aprPercent);
        case PayoffStrategy.minimumOnly:
          return b.aprPercent.compareTo(a.aprPercent);
      }
    });
    return copy;
  }

  String _priorityReason(
    FinancialAccount account,
    PayoffStrategy strategy, {
    int priorityOrder = 1,
  }) {
    final isTop = priorityOrder == 1;
    switch (strategy) {
      case PayoffStrategy.avalanche:
        return isTop
            ? 'Highest APR (${account.aprPercent.toStringAsFixed(2)}%)'
            : '${account.aprPercent.toStringAsFixed(2)}% APR';
      case PayoffStrategy.snowball:
        return isTop
            ? 'Smallest balance (\$${account.balance.toStringAsFixed(0)})'
            : 'Balance \$${account.balance.toStringAsFixed(0)}';
      case PayoffStrategy.cashFlowIndex:
        final cfi = account.effectiveMinPayment > 0
            ? account.balance / account.effectiveMinPayment
            : 0.0;
        return isTop
            ? 'Best Cash Flow Index ${cfi.toStringAsFixed(1)}'
            : 'Cash Flow Index ${cfi.toStringAsFixed(1)}';
      case PayoffStrategy.minimumOnly:
        return 'Minimum payment only';
    }
  }

  String? _normalizeOwnerFilter(String? ownerFilter) {
    if (ownerFilter == null) return null;
    final trimmed = ownerFilter.trim().toLowerCase();
    if (trimmed.isEmpty || trimmed == 'all' || trimmed == 'household') {
      return null;
    }
    return trimmed;
  }
}

class _DebtSimState {
  final FinancialAccount account;
  final int priorityOrder;
  double remaining;
  final double minPayment;
  double totalInterestPaid = 0.0;
  double totalPaid = 0.0;
  double lumpSumApplied = 0.0;
  int? paidOffMonth;

  _DebtSimState({
    required this.account,
    required this.priorityOrder,
    required this.remaining,
    required this.minPayment,
  });
}

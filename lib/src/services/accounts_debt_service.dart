import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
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
  });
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
    required this.headline,
    required this.rationale,
  });
}

/// Manages multi-person/family financial accounts (cash, checking, savings,
/// credit cards, loans), weighted APR & interest calculations, and
/// Avalanche / Snowball / Cash-Flow debt payoff simulations offline.
class AccountsDebtService extends ChangeNotifier {
  static const String _prefsKey = 'financial_accounts_v1';
  static const int _maxSimulationMonths = 600;

  final SharedPreferences? _prefs;
  List<FinancialAccount> _cache = [];

  AccountsDebtService([this._prefs]) {
    _cache = _loadFromPrefs();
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

  Future<void> _saveToPrefs() async {
    final encoded = jsonEncode(_cache.map((a) => a.toJson()).toList());
    await _prefs?.setString(_prefsKey, encoded);
    notifyListeners();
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
          '${a.ownerName} ${a.accountName} ${a.institution ?? ''} ${a.type.label}'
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
    await _prefs?.remove(_prefsKey);
    notifyListeners();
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

  HouseholdAccountsSummary summarize({String? ownerFilter}) {
    final filtered = getAccounts(ownerFilter: ownerFilter);
    final cashAccounts = filtered.where((a) => !a.isDebt).toList();
    final debtAccounts = filtered.where((a) => a.isDebt).toList();

    final totalCash = cashAccounts.fold<double>(0.0, (s, a) => s + a.balance);
    final totalDebt = debtAccounts.fold<double>(0.0, (s, a) => s + a.balance);
    final weightedNumer = debtAccounts.fold<double>(
        0.0, (s, a) => s + (a.balance * a.aprPercent));
    final weightedApr = totalDebt > 0 ? weightedNumer / totalDebt : 0.0;
    final monthlyInterest =
        debtAccounts.fold<double>(0.0, (s, a) => s + a.monthlyInterestCost);
    final totalMinPayment =
        debtAccounts.fold<double>(0.0, (s, a) => s + a.effectiveMinPayment);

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
    DateTime? startDate,
  }) {
    final summary = summarize(ownerFilter: ownerFilter);
    final safeBuffer = math.max(0.0, emergencyBuffer);
    final excessCash = math.max(0.0, summary.totalCash - safeBuffer);
    final lumpSum =
        useExcessCash ? math.min(excessCash, summary.totalDebt) : 0.0;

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
      extraMonthlyPayment: extraMonthlyPayment,
      lumpSumFromCash: lumpSum,
      startDate: startDate,
      baselineForComparison: minimumBaseline,
    );
    final snowballPlan = simulatePayoffPlan(
      ownerFilter: ownerFilter,
      strategy: PayoffStrategy.snowball,
      extraMonthlyPayment: extraMonthlyPayment,
      lumpSumFromCash: lumpSum,
      startDate: startDate,
      baselineForComparison: minimumBaseline,
    );
    final cashFlowPlan = simulatePayoffPlan(
      ownerFilter: ownerFilter,
      strategy: PayoffStrategy.cashFlowIndex,
      extraMonthlyPayment: extraMonthlyPayment,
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
        headline: summary.totalCash > 0
            ? 'Debt-free! Keep growing your cash reserve.'
            : 'No debts tracked yet.',
        rationale: summary.totalCash > 0
            ? 'You have \$${summary.totalCash.toStringAsFixed(2)} across your accounts and \$0.00 in debt.'
            : 'Add checking/savings balances and credit cards or loans to see weighted APR and payoff guidance.',
      );
    }

    final target = activePlan.firstTarget!.account;
    final targetLabel = target.displayLabel;
    final headline = 'Pay $targetLabel first (${target.aprPercent.toStringAsFixed(2)}% APR)';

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
      suggestedLumpSumFromCash: lumpSum,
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

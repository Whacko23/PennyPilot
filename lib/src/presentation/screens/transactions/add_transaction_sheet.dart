import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/services/currency_api_service.dart';

class AddTransactionSheet extends ConsumerStatefulWidget {
  final double? initialAmount;
  final String? initialMerchant;
  final String? initialCurrency;
  final TransactionKind? initialKind;
  final String? initialCategory;
  final String? initialAccountId;
  final String? sourceBadge;

  const AddTransactionSheet({
    super.key,
    this.initialAmount,
    this.initialMerchant,
    this.initialCurrency,
    this.initialKind,
    this.initialCategory,
    this.initialAccountId,
    this.sourceBadge,
  });

  @override
  ConsumerState<AddTransactionSheet> createState() =>
      _AddTransactionSheetState();
}

class _AddTransactionSheetState extends ConsumerState<AddTransactionSheet> {
  final _formKey = GlobalKey<FormState>();
  TransactionKind _kind = TransactionKind.expense;
  late DateTime _selectedDate;
  final _amountController = TextEditingController();
  final _merchantController = TextEditingController();
  String? _category;
  String? _accountId;
  String? _toAccountId;
  bool _applyAccountBalance = true;
  bool _isRecurring = false;
  bool _isLoading = false;

  final List<String> _expenseCategories = const [
    'Food & Dining',
    'Shopping',
    'Transportation',
    'Utilities',
    'Entertainment',
    'Healthcare',
    'Housing',
    'Travel',
    'Other',
  ];

  final List<String> _incomeCategories = const [
    'Salary',
    'Freelance',
    'Investments',
    'Refunds',
    'Gifts',
    'Other',
  ];

  final List<String> _transferCategories = const [
    'Credit Card Payment',
    'Loan Payment',
    'Account Transfer',
    'Savings Transfer',
    'Other',
  ];
  String? _selectedCurrency;
  double? _convertedAmount;

  @override
  void initState() {
    super.initState();
    _selectedDate = DateTime.now();
    _kind = widget.initialKind ?? TransactionKind.expense;
    if (widget.initialAmount != null && widget.initialAmount! > 0) {
      _amountController.text = widget.initialAmount!.toStringAsFixed(2);
    }
    if (widget.initialMerchant != null &&
        widget.initialMerchant!.trim().isNotEmpty) {
      _merchantController.text = widget.initialMerchant!.trim();
    }
    _selectedCurrency = widget.initialCurrency;
    _category = widget.initialCategory;
    _accountId = widget.initialAccountId;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _merchantController.dispose();
    super.dispose();
  }

  Future<void> _saveTransaction() async {
    if (!_formKey.currentState!.validate()) return;

    final enteredAmount = double.tryParse(
        _amountController.text.replaceAll(RegExp(r'[^0-9.]'), ''));
    if (enteredAmount == null) return;

    setState(() => _isLoading = true);

    try {
      final isar = ref.read(isarProvider);
      final accountsService = ref.read(accountsDebtServiceProvider);

      final preferredCurrency = ref.read(appStateProvider).currencyCode;
      final finalAmount =
          (_selectedCurrency != preferredCurrency && _convertedAmount != null)
              ? _convertedAmount!
              : enteredAmount;

      final chosenCategory = _category ??
          (_kind == TransactionKind.transfer ? 'Account Transfer' : 'Other');
      final cats = ref.read(categoriesProvider).valueOrNull ?? const [];
      int? matchedCatId;
      for (final c in cats) {
        if (c.name.trim().toLowerCase() == chosenCategory.trim().toLowerCase()) {
          matchedCatId = c.id;
          break;
        }
      }

      var merchantLabel = _merchantController.text.trim();
      if (merchantLabel.isEmpty && _kind == TransactionKind.transfer) {
        final fromAcct =
            _accountId != null ? accountsService.findById(_accountId!) : null;
        final toAcct = _toAccountId != null
            ? accountsService.findById(_toAccountId!)
            : null;
        if (fromAcct != null && toAcct != null) {
          merchantLabel = '${fromAcct.accountName} -> ${toAcct.accountName}';
        } else {
          merchantLabel = chosenCategory;
        }
      }

      final transaction = TransactionModel()
        ..kind = _kind
        ..origin = TransactionOrigin.manual
        ..merchantName = merchantLabel
        ..rawMerchantName = merchantLabel
        ..amount = finalAmount
        ..date = _selectedDate
        ..category = chosenCategory
        ..categoryId = matchedCatId
        ..accountId = _accountId
        ..toAccountId = _kind == TransactionKind.transfer ? _toAccountId : null
        ..isRecurring = _isRecurring
        ..hasLineItems = false
        ..userVerified = true
        ..extractionConfidence = ConfidenceLevel.high
        ..currency = preferredCurrency
        ..createdAt = DateTime.now()
        ..updatedAt = DateTime.now();

      await isar.writeTxn(() async {
        await isar.transactionModels.put(transaction);
      });

      if (_applyAccountBalance &&
          (_accountId != null ||
              (_kind == TransactionKind.transfer && _toAccountId != null))) {
        await accountsService.applyTransactionToAccounts(
          kind: _kind,
          amount: finalAmount,
          accountId: _accountId,
          toAccountId: _toAccountId,
        );
      }

      if (!mounted) return;
      AppMotion.hapticMedium();
      Navigator.pop(context);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.transactionRecorded),
          ),
        );
    } catch (e) {
      debugPrint('Action fail: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save entry: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _updateConversion(Map<String, dynamic> rates, String defaultCurrency) {
    if (_amountController.text.isEmpty) {
      setState(() => _convertedAmount = 0.0);
      return;
    }

    final amount = double.tryParse(
        _amountController.text.replaceAll(RegExp(r'[^0-9.]'), ''));
    if (amount == null) return;

    if (_selectedCurrency == defaultCurrency) {
      setState(() => _convertedAmount = amount);
      return;
    }

    final fromVal = rates[_selectedCurrency];
    final toVal = rates[defaultCurrency];
    final fromRate = (fromVal is num) ? fromVal.toDouble() : null;
    final toRate = (toVal is num) ? toVal.toDouble() : null;

    if (fromRate != null && fromRate > 0 && toRate != null && toRate > 0) {
      setState(() {
        _convertedAmount = amount / fromRate * toRate;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final isIncome = _kind == TransactionKind.income;
    final isTransfer = _kind == TransactionKind.transfer;
    final categories = isIncome
        ? _incomeCategories
        : isTransfer
            ? _transferCategories
            : _expenseCategories;
    final dropdownCategories = List<String>.from(categories);
    if (_category != null && !dropdownCategories.contains(_category)) {
      dropdownCategories.add(_category!);
    }
    final localAccounts = ref.watch(accountsDebtServiceProvider).getAccounts();

    final l10n = AppLocalizations.of(context)!;
    final defaultCurrency = ref.watch(appStateProvider).currencyCode;
    _selectedCurrency ??= defaultCurrency;

    final exchangeRatesAsync = ref.watch(exchangeRatesProvider);
    final rawRates =
        exchangeRatesAsync.valueOrNull ?? CurrencyApiService.fallbackRates;
    final rates = <String, double>{
      for (final entry in rawRates.entries)
        if (entry.value is num && (entry.value as num) > 0)
          entry.key: (entry.value as num).toDouble(),
    };
    if (!rates.containsKey(_selectedCurrency)) {
      rates[_selectedCurrency!] =
          CurrencyApiService.fallbackRates[_selectedCurrency!] ?? 1.0;
    }

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (exchangeRatesAsync.isLoading)
            const LinearProgressIndicator(minHeight: 2),
          Flexible(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.sourceBadge != null
                          ? 'Confirm Purchase'
                          : l10n.newEntry,
                      style: theme.textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                    if (widget.sourceBadge != null) ...[
                      const SizedBox(height: 8),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(tokens.radiusSm),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.contactless_outlined,
                                size: 15,
                                color: theme.colorScheme.onPrimaryContainer,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                widget.sourceBadge!,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: theme.colorScheme.onPrimaryContainer,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    AdaptiveSegmentedControl<TransactionKind>(
                      values: const [
                        TransactionKind.expense,
                        TransactionKind.income,
                        TransactionKind.transfer,
                      ],
                      labels: {
                        TransactionKind.expense: l10n.expense,
                        TransactionKind.income: l10n.incomeLabel,
                        TransactionKind.transfer: 'Transfer',
                      },
                      icons: const {
                        TransactionKind.expense: Icons.arrow_upward,
                        TransactionKind.income: Icons.arrow_downward,
                        TransactionKind.transfer: Icons.swap_horiz,
                      },
                      selected: _kind,
                      onChanged: (next) {
                        setState(() {
                          _kind = next;
                          _category = _kind == TransactionKind.transfer
                              ? 'Account Transfer'
                              : null;
                        });
                      },
                    ),
                    const SizedBox(height: 16),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: _amountController,
                            autofocus: widget.initialAmount == null,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            textInputAction: TextInputAction.next,
                            onTapOutside: (_) =>
                                FocusManager.instance.primaryFocus?.unfocus(),
                            style: AppTheme.tabularStyle(
                              theme.textTheme.titleLarge,
                              color: isIncome
                                  ? fin.positive
                                  : theme.colorScheme.onSurface,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Amount',
                              prefixText:
                                  '${CurrencyInfo.getSymbol(_selectedCurrency ?? defaultCurrency)} ',
                            ),
                            onChanged: (_) =>
                                _updateConversion(rates, defaultCurrency),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return l10n.pleaseEnterAmount;
                              }
                              if (double.tryParse(value.replaceAll(
                                      RegExp(r'[^0-9.]'), '')) ==
                                  null) {
                                return l10n.invalidAmount;
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 1,
                          child: DropdownButtonFormField<String>(
                            initialValue: _selectedCurrency,
                            isExpanded: true,
                            decoration:
                                const InputDecoration(labelText: 'Currency'),
                            items: rates.keys
                                .map((code) => DropdownMenuItem(
                                      value: code,
                                      child: Text(code),
                                    ))
                                .toList(),
                            onChanged: (val) {
                              setState(() {
                                _selectedCurrency = val;
                              });
                              _updateConversion(rates, defaultCurrency);
                            },
                          ),
                        ),
                      ],
                    ),
                    if (_selectedCurrency != defaultCurrency &&
                        _convertedAmount != null &&
                        _convertedAmount! > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, left: 4),
                        child: Text(
                          '≈ ${NumberFormat.simpleCurrency(name: defaultCurrency).format(_convertedAmount)}',
                          style: AppTheme.tabularStyle(
                            theme.textTheme.bodySmall,
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    const SizedBox(height: 14),
                    AdaptiveTextField(
                      controller: _merchantController,
                      label: isTransfer
                          ? 'Description (e.g., Pay Visa Card)'
                          : isIncome
                              ? l10n.source
                              : l10n.merchantLabel,
                      prefixIcon: Icon(
                        isTransfer
                            ? Icons.swap_horiz
                            : isIncome
                                ? Icons.work_outline
                                : Icons.store_outlined,
                      ),
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.done,
                      validator: (value) {
                        if (isTransfer) return null;
                        if (value == null || value.isEmpty) {
                          return isIncome
                              ? l10n.pleaseEnterSource
                              : l10n.pleaseEnterMerchant;
                        }
                        return null;
                      },
                    ),
                    if (localAccounts.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String?>(
                        initialValue:
                            localAccounts.any((a) => a.id == _accountId)
                                ? _accountId
                                : null,
                        decoration: InputDecoration(
                          labelText: isTransfer
                              ? 'From Local Account'
                              : 'Local Account (Optional)',
                          prefixIcon:
                              const Icon(Icons.account_balance_wallet_outlined),
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('None / Unassigned'),
                          ),
                          ...localAccounts.map(
                            (a) => DropdownMenuItem<String?>(
                              value: a.id,
                              child:
                                  Text('${a.displayLabel} (${a.type.label})'),
                            ),
                          ),
                        ],
                        onChanged: (val) => setState(() => _accountId = val),
                      ),
                      if (isTransfer) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String?>(
                          initialValue:
                              localAccounts.any((a) => a.id == _toAccountId)
                                  ? _toAccountId
                                  : null,
                          decoration: const InputDecoration(
                            labelText: 'To Local Account / Debt Card',
                            prefixIcon: Icon(Icons.credit_card_outlined),
                          ),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('None / Unassigned'),
                            ),
                            ...localAccounts.map(
                              (a) => DropdownMenuItem<String?>(
                                value: a.id,
                                child:
                                    Text('${a.displayLabel} (${a.type.label})'),
                              ),
                            ),
                          ],
                          validator: (val) {
                            if (val != null &&
                                _accountId != null &&
                                val == _accountId) {
                              return 'Destination must differ from source';
                            }
                            return null;
                          },
                          onChanged: (val) =>
                              setState(() => _toAccountId = val),
                        ),
                      ],
                      if (_accountId != null ||
                          (isTransfer && _toAccountId != null))
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: AdaptiveSwitchTile(
                            contentPadding: EdgeInsets.zero,
                            title: 'Update local account balance',
                            subtitle:
                                'Adjust tracked account or debt balance offline',
                            value: _applyAccountBalance,
                            onChanged: (v) =>
                                setState(() => _applyAccountBalance = v),
                          ),
                        ),
                    ],
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      initialValue: _category,
                      decoration: InputDecoration(
                        labelText: l10n.category,
                        prefixIcon: const Icon(Icons.category_outlined),
                      ),
                      items: dropdownCategories
                          .map((c) => DropdownMenuItem(
                                value: c,
                                child: Text(c),
                              ))
                          .toList(),
                      onChanged: (value) => setState(() => _category = value),
                      validator: (value) => (isTransfer || value != null)
                          ? null
                          : l10n.pleaseSelectCategory,
                    ),
                    const SizedBox(height: 14),
                    InkWell(
                      onTap: () => _selectDate(context),
                      borderRadius: BorderRadius.circular(tokens.radiusControl),
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: l10n.date,
                          prefixIcon: const Icon(Icons.calendar_today_outlined),
                        ),
                        child: Text(
                          DateFormat.yMMMd().format(_selectedDate),
                          style: theme.textTheme.bodyLarge,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    AdaptiveSwitchTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.update,
                        color: _isRecurring
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                      title: l10n.recurring,
                      subtitle: isIncome
                          ? l10n.recurringIncomeDescription
                          : l10n.recurringExpenseDescription,
                      value: _isRecurring,
                      onChanged: (value) =>
                          setState(() => _isRecurring = value),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: _isLoading
                ? const Center(child: CircularProgressIndicator.adaptive())
                : AdaptiveButton(
                    expanded: true,
                    onPressed: _saveTransaction,
                    label: l10n.saveTransaction,
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await AdaptiveDatePicker.show(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
      });
    }
  }
}

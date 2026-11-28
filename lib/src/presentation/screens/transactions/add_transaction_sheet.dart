import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';

import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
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

  final List<String> _expenseCategories = [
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

  final List<String> _incomeCategories = [
    'Salary',
    'Freelance',
    'Investments',
    'Refunds',
    'Gifts',
    'Other',
  ];

  final List<String> _transferCategories = [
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
        ..currency =
            preferredCurrency // Always save in preferred currency for aggregation consistency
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
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(AppLocalizations.of(context)!.transactionRecorded)),
      );
    } catch (e) {
      debugPrint('Action fail: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Fixed-safe: ${e.toString()}')),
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

    // Conversion Logic
    // Rates are typically relative to a base (e.g. USD or EUR)
    // If rates provided by provider are: {"USD": 1.0, "EUR": 0.92, ...} with USD base
    // To convert FROM _selectedCurrency TO defaultCurrency:
    // Amount / Rate(_selectedCurrency) * Rate(defaultCurrency)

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

    // Initialize selected currency if null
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

    return Material(
      color: theme.colorScheme.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Handle bar
              Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 12),
                  width: 32,
                  height: 4,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.onSurfaceVariant.withAlpha(102),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              if (exchangeRatesAsync.isLoading)
                const LinearProgressIndicator(minHeight: 2),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        widget.sourceBadge != null
                            ? 'Confirm Purchase'
                            : l10n.newEntry,
                        style: theme.textTheme.headlineSmall,
                        textAlign: TextAlign.center,
                      ),
                      if (widget.sourceBadge != null) ...[
                        const SizedBox(height: 8),
                        Center(
                          child: Chip(
                            avatar: const Icon(Icons.contactless_outlined,
                                size: 16),
                            label: Text(widget.sourceBadge!),
                            backgroundColor:
                                theme.colorScheme.primaryContainer,
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),

                      // Type Selection
                      SegmentedButton<TransactionKind>(
                        segments: [
                          ButtonSegment(
                            value: TransactionKind.expense,
                            label: Text(l10n.expense),
                            icon: const Icon(Icons.arrow_upward, size: 16),
                          ),
                          ButtonSegment(
                            value: TransactionKind.income,
                            label: Text(l10n.incomeLabel),
                            icon: const Icon(Icons.arrow_downward, size: 16),
                          ),
                          const ButtonSegment(
                            value: TransactionKind.transfer,
                            label: Text('Transfer'),
                            icon: Icon(Icons.swap_horiz, size: 16),
                          ),
                        ],
                        selected: {_kind},
                        onSelectionChanged:
                            (Set<TransactionKind> newSelection) {
                          setState(() {
                            _kind = newSelection.first;
                            _category = _kind == TransactionKind.transfer
                                ? 'Account Transfer'
                                : null;
                          });
                        },
                        style: ButtonStyle(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),

                      const SizedBox(height: 24),

                      // Amount Row with Currency Dropdown
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextFormField(
                              controller: _amountController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              style: theme.textTheme.headlineMedium?.copyWith(
                                color: isIncome
                                    ? Colors.green
                                    : theme.colorScheme.onSurface,
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Amount',
                                prefixIcon: Icon(Icons.attach_money, size: 20),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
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
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 1,
                            child: DropdownButtonFormField<String>(
                              initialValue: _selectedCurrency,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: 'Currency',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 16),
                              ),
                              items: rates.keys
                                  .map((code) => DropdownMenuItem(
                                        value: code,
                                        child: Text(code,
                                            style:
                                                const TextStyle(fontSize: 14)),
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

                      // Conversion Preview
                      if (_selectedCurrency != defaultCurrency &&
                          _convertedAmount != null &&
                          _convertedAmount! > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 8, left: 4),
                          child: Text(
                            '≈ ${NumberFormat.simpleCurrency(name: defaultCurrency).format(_convertedAmount)}',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.tertiary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),

                      const SizedBox(height: 24),

                      // Merchant/Source Field
                      TextFormField(
                        controller: _merchantController,
                        decoration: InputDecoration(
                          labelText: isTransfer
                              ? 'Description (e.g., Pay Visa Card)'
                              : isIncome
                                  ? l10n.source
                                  : l10n.merchantLabel,
                          prefixIcon: Icon(
                            isTransfer
                                ? Icons.swap_horiz
                                : isIncome
                                    ? Icons.work
                                    : Icons.store,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          filled: true,
                          fillColor: theme.colorScheme.surfaceContainerHighest
                              .withAlpha(77),
                        ),
                        textCapitalization: TextCapitalization.sentences,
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
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String?>(
                          initialValue: localAccounts.any((a) => a.id == _accountId)
                              ? _accountId
                              : null,
                          decoration: InputDecoration(
                            labelText: isTransfer
                                ? 'From Local Account'
                                : 'Local Account (Optional)',
                            prefixIcon:
                                const Icon(Icons.account_balance_wallet_outlined),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            filled: true,
                            fillColor: theme.colorScheme.surfaceContainerHighest
                                .withAlpha(77),
                          ),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('None / Unassigned'),
                            ),
                            ...localAccounts.map(
                              (a) => DropdownMenuItem<String?>(
                                value: a.id,
                                child: Text('${a.displayLabel} (${a.type.label})'),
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
                            decoration: InputDecoration(
                              labelText: 'To Local Account / Debt Card',
                              prefixIcon: const Icon(Icons.credit_card_outlined),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              filled: true,
                              fillColor: theme
                                  .colorScheme.surfaceContainerHighest
                                  .withAlpha(77),
                            ),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('None / Unassigned'),
                              ),
                              ...localAccounts.map(
                                (a) => DropdownMenuItem<String?>(
                                  value: a.id,
                                  child: Text(
                                      '${a.displayLabel} (${a.type.label})'),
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
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Update local account balance'),
                            subtitle: const Text(
                                'Adjust tracked account/debt balance offline'),
                            value: _applyAccountBalance,
                            onChanged: (v) =>
                                setState(() => _applyAccountBalance = v),
                          ),
                      ],

                      const SizedBox(height: 16),

                      // Category Dropdown
                      DropdownButtonFormField<String>(
                        initialValue: _category,
                        decoration: InputDecoration(
                          labelText: l10n.category,
                          prefixIcon: const Icon(Icons.category),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          filled: true,
                          fillColor: theme.colorScheme.surfaceContainerHighest
                              .withAlpha(77),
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

                      const SizedBox(height: 16),

                      // Date Picker
                      InkWell(
                        onTap: () => _selectDate(context),
                        borderRadius: BorderRadius.circular(12),
                        child: InputDecorator(
                          decoration: InputDecoration(
                            labelText: l10n.date,
                            prefixIcon: const Icon(Icons.calendar_today),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            filled: true,
                            fillColor: theme.colorScheme.surfaceContainerHighest
                                .withAlpha(77),
                          ),
                          child: Text(
                            DateFormat.yMMMd().format(_selectedDate),
                            style: theme.textTheme.bodyLarge,
                          ),
                        ),
                      ),

                      const SizedBox(height: 16),

                      // Recurring Switch
                      SwitchListTile(
                        title: Text(l10n.recurring),
                        subtitle: Text(
                          isIncome
                              ? l10n.recurringIncomeDescription
                              : l10n.recurringExpenseDescription,
                          style: theme.textTheme.bodySmall,
                        ),
                        value: _isRecurring,
                        onChanged: (value) =>
                            setState(() => _isRecurring = value),
                        secondary: Icon(
                          Icons.update,
                          color: _isRecurring
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                        contentPadding: EdgeInsets.zero,
                      ),

                      const SizedBox(height: 32),

                      // Save Button
                      FilledButton(
                        onPressed: _isLoading ? null : _saveTransaction,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: _isLoading
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text(l10n.saveTransaction),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await showDatePicker(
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

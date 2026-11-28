import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/providers/transaction_provider.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';

class EditTransactionScreen extends ConsumerStatefulWidget {
  final TransactionModel transaction;

  const EditTransactionScreen({
    super.key,
    required this.transaction,
  });

  @override
  ConsumerState<EditTransactionScreen> createState() =>
      _EditTransactionScreenState();
}

class _EditTransactionScreenState extends ConsumerState<EditTransactionScreen> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _merchantController;
  late TextEditingController _amountController;
  late TextEditingController _notesController;
  late DateTime _selectedDate;
  late String _selectedCategory;
  late bool _isRecurring;
  late bool _isSubscription;
  late TransactionKind _transactionKind;
  String? _accountId;
  String? _toAccountId;

  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _merchantController =
        TextEditingController(text: widget.transaction.merchantName);
    _amountController = TextEditingController(
        text: widget.transaction.amount.toStringAsFixed(2));
    _notesController =
        TextEditingController(text: widget.transaction.notes ?? '');
    _selectedDate = widget.transaction.date;
    _selectedCategory = widget.transaction.category ?? 'Uncategorized';
    _isRecurring = widget.transaction.isRecurring;
    _isSubscription = widget.transaction.isSubscription;
    _transactionKind = widget.transaction.kind;
    _accountId = widget.transaction.accountId;
    _toAccountId = widget.transaction.toAccountId;
  }

  @override
  void dispose() {
    _merchantController.dispose();
    _amountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _selectDate() async {
    final picked = await AdaptiveDatePicker.show(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );

    if (picked != null) {
      setState(() {
        _selectedDate = picked;
      });
    }
  }

  Future<void> _saveTransaction() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() => _isSaving = true);

    try {
      final parsedAmount = double.parse(
        _amountController.text.trim().replaceAll(RegExp(r'[^0-9.]'), ''),
      );
      final updatedTransaction = widget.transaction
        ..merchantName = _merchantController.text.trim()
        ..amount = parsedAmount
        ..date = _selectedDate
        ..category = _selectedCategory
        ..notes = _notesController.text.trim().isEmpty
            ? null
            : _notesController.text.trim()
        ..isRecurring = _isRecurring
        ..isSubscription = _isSubscription
        ..kind = _transactionKind
        ..accountId = _accountId
        ..toAccountId =
            _transactionKind == TransactionKind.transfer ? _toAccountId : null
        ..isManuallyEdited = true
        ..manualEditTimestamp = DateTime.now()
        ..updatedAt = DateTime.now();

      await ref
          .read(transactionRepositoryProvider)
          .updateTransaction(updatedTransaction);

      if (mounted) {
        AppMotion.hapticMedium();
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('Transaction updated successfully')),
          );
      }
    } catch (e) {
      debugPrint('Action fail: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update entry: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final dateFormat = DateFormat('EEEE, MMMM d, y');
    final localAccounts = ref.watch(accountsDebtServiceProvider).getAccounts();

    return Scaffold(
      appBar: AdaptiveAppBar(
        title: 'Edit Transaction',
        actions: [
          if (_isSaving)
            const Padding(
              padding: EdgeInsets.all(14),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator.adaptive(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              icon: const Icon(Icons.check),
              onPressed: _saveTransaction,
              tooltip: 'Save',
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(16),
                children: [
                  SurfaceCard(
                    backgroundColor: fin.warningContainer,
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Icon(Icons.edit_outlined,
                            color: fin.onWarningContainer, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Manual edits override imported statement or receipt text.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: fin.onWarningContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  AdaptiveSegmentedControl<TransactionKind>(
                    values: TransactionKind.values,
                    labels: const {
                      TransactionKind.expense: 'Expense',
                      TransactionKind.income: 'Income',
                      TransactionKind.transfer: 'Transfer',
                    },
                    selected: _transactionKind,
                    onChanged: (v) => setState(() => _transactionKind = v),
                  ),
                  const SizedBox(height: 16),
                  AdaptiveTextField(
                    controller: _merchantController,
                    label: 'Merchant Name *',
                    prefixIcon: const Icon(Icons.store_outlined),
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Please enter a merchant name';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _amountController,
                    onTapOutside: (_) =>
                        FocusManager.instance.primaryFocus?.unfocus(),
                    style: AppTheme.tabularStyle(theme.textTheme.titleLarge),
                    decoration: InputDecoration(
                      labelText: 'Amount *',
                      prefixText:
                          '${CurrencyInfo.getSymbol(widget.transaction.currency)} ',
                      prefixIcon: const Icon(Icons.payments_outlined),
                      suffixText: widget.transaction.currency,
                    ),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                          RegExp(r'^\d+\.?\d{0,2}')),
                    ],
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Please enter an amount';
                      }
                      final amount = double.tryParse(value);
                      if (amount == null || amount <= 0) {
                        return 'Please enter a valid amount';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  InkWell(
                    onTap: _selectDate,
                    borderRadius: BorderRadius.circular(tokens.radiusControl),
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Date',
                        prefixIcon: Icon(Icons.calendar_today_outlined),
                      ),
                      child: Text(dateFormat.format(_selectedDate)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: _selectedCategory,
                    decoration: const InputDecoration(
                      labelText: 'Category',
                      prefixIcon: Icon(Icons.category_outlined),
                    ),
                    items: () {
                      final categories = [
                        'Uncategorized',
                        'Food & Dining',
                        'Shopping',
                        'Transportation',
                        'Entertainment',
                        'Bills & Utilities',
                        'Healthcare',
                        'Housing',
                        'Travel',
                        'Account Transfer',
                        'Other',
                      ];
                      if (!categories.contains(_selectedCategory)) {
                        categories.add(_selectedCategory);
                      }
                      return categories
                          .map((category) => DropdownMenuItem(
                                value: category,
                                child: Text(category),
                              ))
                          .toList();
                    }(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _selectedCategory = value);
                      }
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
                        labelText: _transactionKind == TransactionKind.transfer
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
                            child: Text(a.displayLabel),
                          ),
                        ),
                      ],
                      onChanged: (v) => setState(() => _accountId = v),
                    ),
                    if (_transactionKind == TransactionKind.transfer) ...[
                      const SizedBox(height: 14),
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
                              child: Text(a.displayLabel),
                            ),
                          ),
                        ],
                        onChanged: (v) => setState(() => _toAccountId = v),
                      ),
                    ],
                  ],
                  const SizedBox(height: 12),
                  SurfaceCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        AdaptiveSwitchTile(
                          leading: const Icon(Icons.repeat),
                          title: 'Recurring Transaction',
                          subtitle: 'This entry repeats regularly',
                          value: _isRecurring,
                          onChanged: (v) => setState(() => _isRecurring = v),
                        ),
                        const Divider(height: 1, indent: 56),
                        AdaptiveSwitchTile(
                          leading: const Icon(Icons.event_repeat_outlined),
                          title: 'Subscription',
                          subtitle: 'Track as an active subscription',
                          value: _isSubscription,
                          onChanged: (v) => setState(() => _isSubscription = v),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  AdaptiveTextField(
                    controller: _notesController,
                    label: 'Notes (Optional)',
                    prefixIcon: const Icon(Icons.notes_outlined),
                    maxLines: 3,
                    textCapitalization: TextCapitalization.sentences,
                  ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Row(
                children: [
                  Expanded(
                    child: AdaptiveButton(
                      variant: AdaptiveButtonVariant.outlined,
                      onPressed:
                          _isSaving ? null : () => Navigator.of(context).pop(),
                      label: 'Cancel',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: AdaptiveButton(
                      onPressed: _isSaving ? null : _saveTransaction,
                      icon: Icons.save_outlined,
                      label: _isSaving ? 'Saving...' : 'Save Changes',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

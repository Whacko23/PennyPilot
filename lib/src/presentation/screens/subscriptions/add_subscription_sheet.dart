import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/subscription_model.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';

class AddSubscriptionSheet extends ConsumerStatefulWidget {
  const AddSubscriptionSheet({super.key});

  @override
  ConsumerState<AddSubscriptionSheet> createState() =>
      _AddSubscriptionSheetState();
}

class _AddSubscriptionSheetState extends ConsumerState<AddSubscriptionSheet> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _amountController = TextEditingController();
  final _notesController = TextEditingController();

  DateTime _nextRenewalDate = DateTime.now().add(const Duration(days: 30));
  SubscriptionFrequency _frequency = SubscriptionFrequency.monthly;
  final SubscriptionLifecycleState _state = SubscriptionLifecycleState.active;
  int? _selectedCategoryId;
  bool _isLoading = false;

  @override
  void dispose() {
    _nameController.dispose();
    _amountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await AdaptiveDatePicker.show(
      context: context,
      initialDate: _nextRenewalDate,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (picked != null) {
      setState(() => _nextRenewalDate = picked);
    }
  }

  Future<void> _saveSubscription() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final isar = ref.read(isarProvider);

      final subscription = SubscriptionModel(
        serviceName: _nameController.text.trim(),
        amount: double.parse(
            _amountController.text.replaceAll(RegExp(r'[^0-9.]'), '')),
        nextRenewalDate: _nextRenewalDate,
        frequency: _frequency,
        lifecycleState: _state,
        categoryId: _selectedCategoryId,
        firstSeenDate: DateTime.now(),
        chargeCount: 0,
        frequencyConsistency: 100,
        detectionSource: SubscriptionDetectionSource.manual,
        notes: _notesController.text.trim(),
        userConfirmed: true,
        createdAt: DateTime.now(),
      );

      await isar.writeTxn(() async {
        await isar.subscriptionModels.put(subscription);
      });

      if (!mounted) return;
      AppMotion.hapticMedium();
      Navigator.pop(context);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
              content: Text(AppLocalizations.of(context)!.subscriptionAdded)),
        );
    } catch (e) {
      debugPrint('Add subscription fail: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save subscription: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final categoriesAsync = ref.watch(categoriesProvider);
    final l10n = AppLocalizations.of(context)!;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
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
                      l10n.addSubscription,
                      style: theme.textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 18),
                    AdaptiveTextField(
                      controller: _nameController,
                      autofocus: true,
                      label: '${l10n.serviceName} *',
                      hint: l10n.serviceNameHint,
                      prefixIcon: const Icon(Icons.event_repeat_outlined),
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      validator: (value) =>
                          value == null || value.isEmpty ? l10n.required : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _amountController,
                      onTapOutside: (_) =>
                          FocusManager.instance.primaryFocus?.unfocus(),
                      style: AppTheme.tabularStyle(theme.textTheme.titleLarge),
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: '${l10n.amount} *',
                        prefixText:
                            '${CurrencyInfo.getSymbol(ref.watch(appStateProvider.select((s) => s.currencyCode)))} ',
                        prefixIcon: const Icon(Icons.payments_outlined),
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return l10n.required;
                        }
                        if (double.tryParse(
                                value.replaceAll(RegExp(r'[^0-9.]'), '')) ==
                            null) {
                          return l10n.invalid;
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    categoriesAsync.when(
                      data: (categories) => DropdownButtonFormField<int>(
                        decoration: InputDecoration(
                          labelText: l10n.category,
                          prefixIcon: const Icon(Icons.category_outlined),
                        ),
                        initialValue: _selectedCategoryId,
                        items: categories
                            .map((c) => DropdownMenuItem(
                                  value: c.id,
                                  child: Text(c.name),
                                ))
                            .toList(),
                        onChanged: (val) =>
                            setState(() => _selectedCategoryId = val),
                      ),
                      loading: () => const LinearProgressIndicator(),
                      error: (e, s) => Text(l10n.failedToLoad),
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<SubscriptionFrequency>(
                      decoration: InputDecoration(
                        labelText: l10n.billingCycle,
                        prefixIcon: const Icon(Icons.repeat),
                      ),
                      initialValue: _frequency,
                      items: SubscriptionFrequency.values
                          .map((f) => DropdownMenuItem(
                                value: f,
                                child: Text(
                                    f.name[0].toUpperCase() + f.name.substring(1)),
                              ))
                          .toList(),
                      onChanged: (val) {
                        if (val != null) setState(() => _frequency = val);
                      },
                    ),
                    const SizedBox(height: 14),
                    InkWell(
                      onTap: () => _selectDate(context),
                      borderRadius: BorderRadius.circular(tokens.radiusControl),
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: l10n.nextRenewalDate,
                          prefixIcon: const Icon(Icons.calendar_today_outlined),
                        ),
                        child: Text(DateFormat.yMMMd().format(_nextRenewalDate)),
                      ),
                    ),
                    const SizedBox(height: 14),
                    AdaptiveTextField(
                      controller: _notesController,
                      maxLines: 2,
                      label: l10n.notesOptional,
                      prefixIcon: const Icon(Icons.notes_outlined),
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
                    onPressed: _saveSubscription,
                    label: l10n.addSubscription,
                  ),
          ),
        ],
      ),
    );
  }
}

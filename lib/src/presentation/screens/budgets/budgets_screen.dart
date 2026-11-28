import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/data/models/budget_model.dart';
import 'package:pennypilot/src/data/models/category_model.dart';
import 'package:pennypilot/src/helpers/icon_helper.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/budget_provider.dart';
import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/services/budget_service.dart';

class BudgetsScreen extends ConsumerWidget {
  const BudgetsScreen({super.key});

  Future<void> _openEditor(
    BuildContext context,
    WidgetRef ref, {
    BudgetModel? existing,
    int? initialCategoryId,
  }) async {
    final categories = ref.read(categoriesProvider).valueOrNull ?? const [];
    final symbol =
        CurrencyInfo.getSymbol(ref.read(appStateProvider).currencyCode);
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _BudgetEditorSheet(
        categories: categories,
        currencySymbol: symbol,
        existing: existing,
        initialCategoryId: initialCategoryId,
        onSave: ({
          required int? categoryId,
          required double limitAmount,
          required BudgetPeriod period,
          required bool rollover,
        }) async {
          await ref.read(budgetServiceProvider).setBudget(
                categoryId: categoryId,
                limitAmount: limitAmount,
                period: period,
                rollover: rollover,
              );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final statusesAsync = ref.watch(budgetStatusesProvider);
    final safeAsync = ref.watch(safeToSpendProvider);
    final appCurrency = ref.watch(appStateProvider).currencyCode;
    final symbol = CurrencyInfo.getSymbol(appCurrency);
    final money = NumberFormat.currency(symbol: symbol, decimalDigits: 2);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Budgets & Category Limits'),
        actions: [
          IconButton(
            icon: const Icon(Icons.autorenew),
            tooltip: 'Process Rollovers',
            onPressed: () async {
              final currencyService = ref.read(currencyApiServiceProvider);
              await ref.read(budgetServiceProvider).processRollovers(
                    targetCurrency: appCurrency,
                    currencyService: currencyService,
                  );
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Rollover balances checked and updated.'),
                  ),
                );
              }
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Set Budget'),
      ),
      body: statusesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error loading budgets: $e')),
        data: (statuses) {
          final overall = statuses.where((s) => s.isOverall).firstOrNull;
          final categoryStatuses =
              statuses.where((s) => !s.isOverall).toList();
          final safe = safeAsync.valueOrNull;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              _OverallBudgetHeroCard(
                overall: overall,
                safe: safe,
                money: money,
                onConfigureOverall: () => _openEditor(
                  context,
                  ref,
                  existing: overall?.budget,
                  initialCategoryId: null,
                ),
                onDeleteOverall: overall == null
                    ? null
                    : () async {
                        await ref
                            .read(budgetServiceProvider)
                            .deleteBudget(null);
                      },
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Category Budgets (${categoryStatuses.length})',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  TextButton.icon(
                    onPressed: () => _openEditor(context, ref),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add Category Limit'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (categoryStatuses.isEmpty)
                Card(
                  elevation: 0,
                  color: theme.colorScheme.surfaceContainerLow,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Icon(
                          Icons.pie_chart_outline,
                          size: 36,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'No category budgets set yet',
                          style: theme.textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Add monthly or weekly caps for Groceries, Dining, Shopping, or Bills to track real-time progress.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ...categoryStatuses.map(
                  (status) => _CategoryBudgetCard(
                    status: status,
                    money: money,
                    onEdit: () => _openEditor(
                      context,
                      ref,
                      existing: status.budget,
                    ),
                    onDelete: () async {
                      await ref
                          .read(budgetServiceProvider)
                          .deleteBudget(status.budget.categoryId);
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _OverallBudgetHeroCard extends StatelessWidget {
  final BudgetStatus? overall;
  final SafeToSpendResult? safe;
  final NumberFormat money;
  final VoidCallback onConfigureOverall;
  final VoidCallback? onDeleteOverall;

  const _OverallBudgetHeroCard({
    required this.overall,
    required this.safe,
    required this.money,
    required this.onConfigureOverall,
    this.onDeleteOverall,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (overall == null) {
      return Card(
        elevation: 0,
        color: theme.colorScheme.primaryContainer.withAlpha(90),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.auto_awesome, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Set Your Overall Monthly Budget',
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Sets your daily Safe-to-Spend allowance after subtracting upcoming subscriptions and monthly expenses.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: onConfigureOverall,
                icon: const Icon(Icons.tune),
                label: const Text('Configure Monthly Budget'),
              ),
            ],
          ),
        ),
      );
    }

    final statusColor = overall!.isOverBudget
        ? theme.colorScheme.error
        : overall!.isNearLimit
            ? Colors.orange.shade700
            : Colors.green.shade700;
    final progress = (overall!.percentUsed / 100.0).clamp(0.0, 1.0);

    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: theme.colorScheme.outlineVariant.withAlpha(70)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: statusColor.withAlpha(30),
                  child: Icon(Icons.account_balance_wallet, color: statusColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Overall Budget (${_periodLabel(overall!.budget.period)})',
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        '${money.format(overall!.spent)} spent of ${money.format(overall!.effectiveLimit)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  tooltip: 'Edit Overall Budget',
                  onPressed: onConfigureOverall,
                ),
                if (onDeleteOverall != null)
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    tooltip: 'Delete Overall Budget',
                    onPressed: onDeleteOverall,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 10,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                color: statusColor,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                Text(
                  overall!.isOverBudget
                      ? 'Over by ${money.format(overall!.remaining.abs())}'
                      : '${money.format(overall!.remaining)} remaining (${(100 - overall!.percentUsed).clamp(0, 100).toStringAsFixed(0)}%)',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (safe != null && safe!.isBudgetSet)
                  Text(
                    '• Safe today: ${money.format(safe!.dailySafeAmount)}/day',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                if (overall!.budget.rollover)
                  Text(
                    '• Rollover enabled',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryBudgetCard extends StatelessWidget {
  final BudgetStatus status;
  final NumberFormat money;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _CategoryBudgetCard({
    required this.status,
    required this.money,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusColor = status.isOverBudget
        ? theme.colorScheme.error
        : status.isNearLimit
            ? Colors.orange.shade700
            : Colors.green.shade700;
    final progress = (status.percentUsed / 100.0).clamp(0.0, 1.0);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: theme.colorScheme.outlineVariant.withAlpha(60)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: statusColor.withAlpha(28),
                  child: Icon(
                    IconHelper.getIconData(status.category?.icon ?? 'category'),
                    size: 18,
                    color: statusColor,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        status.label,
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        '${_periodLabel(status.budget.period)}'
                        '${status.budget.carryOverAmount > 0 ? ' • +${money.format(status.budget.carryOverAmount)} rollover' : ''}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  '${status.percentUsed.toStringAsFixed(0)}%',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 19),
                  tooltip: 'Edit budget',
                  onPressed: onEdit,
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline,
                      size: 19, color: Colors.red),
                  tooltip: 'Delete budget',
                  onPressed: onDelete,
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 8,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                color: statusColor,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${money.format(status.spent)} / ${money.format(status.effectiveLimit)}',
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  status.isOverBudget
                      ? 'Over by ${money.format(status.remaining.abs())}'
                      : '${money.format(status.remaining)} left',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _periodLabel(BudgetPeriod period) {
  switch (period) {
    case BudgetPeriod.weekly:
      return 'Weekly';
    case BudgetPeriod.biweekly:
      return 'Bi-weekly';
    case BudgetPeriod.monthly:
      return 'Monthly';
    case BudgetPeriod.quarterly:
      return 'Quarterly';
    case BudgetPeriod.yearly:
      return 'Yearly';
  }
}

class _BudgetEditorSheet extends StatefulWidget {
  final List<CategoryModel> categories;
  final String currencySymbol;
  final BudgetModel? existing;
  final int? initialCategoryId;
  final Future<void> Function({
    required int? categoryId,
    required double limitAmount,
    required BudgetPeriod period,
    required bool rollover,
  }) onSave;

  const _BudgetEditorSheet({
    required this.categories,
    required this.currencySymbol,
    required this.onSave,
    this.existing,
    this.initialCategoryId,
  });

  @override
  State<_BudgetEditorSheet> createState() => _BudgetEditorSheetState();
}

class _BudgetEditorSheetState extends State<_BudgetEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _limitController;
  int? _categoryId;
  late BudgetPeriod _period;
  late bool _rollover;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _categoryId = widget.existing != null
        ? widget.existing!.categoryId
        : widget.initialCategoryId;
    _period = widget.existing?.period ?? BudgetPeriod.monthly;
    _rollover = widget.existing?.rollover ?? false;
    _limitController = TextEditingController(
      text: widget.existing != null
          ? widget.existing!.limitAmount.toStringAsFixed(0)
          : '',
    );
  }

  @override
  void dispose() {
    _limitController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    final limit = double.tryParse(
          _limitController.text.replaceAll(RegExp(r'[^0-9.]'), ''),
        ) ??
        0.0;
    if (limit <= 0) return;

    setState(() => _saving = true);
    try {
      await widget.onSave(
        categoryId: _categoryId,
        limitAmount: limit,
        period: _period,
        rollover: _rollover,
      );
      if (mounted) Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.existing == null ? 'Set Budget Limit' : 'Edit Budget',
                style: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<int?>(
                initialValue: _categoryId,
                decoration: const InputDecoration(
                  labelText: 'Applies To',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('Overall Monthly Budget'),
                  ),
                  ...widget.categories.map(
                    (c) => DropdownMenuItem<int?>(
                      value: c.id,
                      child: Text(c.name),
                    ),
                  ),
                ],
                onChanged: widget.existing != null
                    ? null
                    : (val) => setState(() => _categoryId = val),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _limitController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Budget Limit',
                  prefixText: '${widget.currencySymbol} ',
                  border: const OutlineInputBorder(),
                ),
                validator: (v) {
                  final parsed = double.tryParse(
                    (v ?? '').replaceAll(RegExp(r'[^0-9.]'), ''),
                  );
                  if (parsed == null || parsed <= 0) {
                    return 'Enter a positive limit';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<BudgetPeriod>(
                initialValue: _period,
                decoration: const InputDecoration(
                  labelText: 'Budget Period',
                  border: OutlineInputBorder(),
                ),
                items: BudgetPeriod.values
                    .map(
                      (p) => DropdownMenuItem(
                        value: p,
                        child: Text(_periodLabel(p)),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _period = val);
                },
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Rollover unused budget'),
                subtitle: const Text(
                    'Carry unspent balance into the next period'),
                value: _rollover,
                onChanged: (v) => setState(() => _rollover = v),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _submit,
                child: const Text('Save Budget'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

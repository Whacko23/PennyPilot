import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/budget_model.dart';
import 'package:pennypilot/src/data/models/category_model.dart';
import 'package:pennypilot/src/helpers/icon_helper.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/budget_provider.dart';
import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/empty_state.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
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
    await AdaptiveSheet.show<bool>(
      context: context,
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
    final isIOS = AppTheme.isCupertinoPlatform(context);
    final bottomPad = 96 + MediaQuery.paddingOf(context).bottom;

    return AdaptiveScaffold(
      appBar: AdaptiveAppBar(
        title: 'Budgets & Limits',
        actions: [
          if (isIOS)
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: 'Set Budget',
              onPressed: () => _openEditor(context, ref),
            ),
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
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    const SnackBar(
                      content: Text('Rollover balances checked and updated.'),
                    ),
                  );
              }
            },
          ),
        ],
      ),
      androidFloatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Set Budget'),
      ),
      body: statusesAsync.when(
        loading: () => const LoadingState(),
        error: (e, _) => ErrorState(
          title: 'Could not load budgets',
          message: e.toString(),
          onRetry: () => ref.invalidate(budgetStatusesProvider),
        ),
        data: (statuses) {
          final overall = statuses.where((s) => s.isOverall).firstOrNull;
          final categoryStatuses =
              statuses.where((s) => !s.isOverall).toList();
          final safe = safeAsync.valueOrNull;

          return ListView(
            padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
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
                        final ok = await AdaptiveDialog.confirm(
                          context,
                          title: 'Delete Overall Budget?',
                          message:
                              'Removes your overall monthly cap and resets daily Safe-to-Spend.',
                          confirmLabel: 'Delete',
                          destructive: true,
                        );
                        if (!ok) return;
                        await ref
                            .read(budgetServiceProvider)
                            .deleteBudget(null);
                      },
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Category Budgets (${categoryStatuses.length})',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton.icon(
                    onPressed: () => _openEditor(context, ref),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add Limit'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (categoryStatuses.isEmpty)
                SurfaceCard(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Icon(
                        Icons.pie_chart_outline,
                        size: 32,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'No category budgets set yet',
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Add weekly or monthly caps for Groceries, Dining, Shopping, or Bills.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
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
                      final ok = await AdaptiveDialog.confirm(
                        context,
                        title: 'Delete "${status.label}" budget?',
                        message: 'Removes this category spending cap.',
                        confirmLabel: 'Delete',
                        destructive: true,
                      );
                      if (!ok) return;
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
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);

    if (overall == null) {
      return SurfaceCard(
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
                    'Set Overall Monthly Budget',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Calculates your daily Safe-to-Spend allowance after subtracting upcoming subscriptions and monthly expenses.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            AdaptiveButton(
              onPressed: onConfigureOverall,
              icon: Icons.tune,
              label: 'Configure Monthly Budget',
            ),
          ],
        ),
      );
    }

    final statusColor = overall!.isOverBudget
        ? fin.negative
        : overall!.isNearLimit
            ? fin.warning
            : fin.positive;
    final progress = overall!.spent > 0
        ? (overall!.percentUsed / 100.0).clamp(0.02, 1.0)
        : 0.0;

    return SurfaceCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: statusColor.withAlpha(28),
                  borderRadius: BorderRadius.circular(tokens.radiusControl),
                ),
                child: Icon(
                  Icons.account_balance_wallet_outlined,
                  color: statusColor,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Overall Budget (${_periodLabel(overall!.budget.period)})',
                      style: theme.textTheme.titleSmall,
                    ),
                    Text(
                      '${money.format(overall!.spent)} spent of ${money.format(overall!.effectiveLimit)}',
                      style: AppTheme.tabularStyle(
                        theme.textTheme.bodySmall,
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
                  icon: Icon(Icons.delete_outline, color: fin.negative),
                  tooltip: 'Delete Overall Budget',
                  onPressed: onDeleteOverall,
                ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(tokens.radiusSm),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 10,
              backgroundColor: theme.colorScheme.surfaceContainerHigh,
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
                style: AppTheme.tabularStyle(
                  theme.textTheme.labelMedium,
                  color: statusColor,
                ),
              ),
              if (safe != null && safe!.isBudgetSet)
                Text(
                  'Safe today: ${money.format(safe!.dailySafeAmount)}/day',
                  style: AppTheme.tabularStyle(
                    theme.textTheme.labelMedium,
                    color: theme.colorScheme.primary,
                  ),
                ),
              if (overall!.budget.rollover)
                Text(
                  'Rollover enabled',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ],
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
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final statusColor = status.isOverBudget
        ? fin.negative
        : status.isNearLimit
            ? fin.warning
            : fin.positive;
    final progress = status.spent > 0
        ? (status.percentUsed / 100.0).clamp(0.02, 1.0)
        : 0.0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SurfaceCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: statusColor.withAlpha(28),
                    borderRadius: BorderRadius.circular(tokens.radiusSm),
                  ),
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
                      Text(status.label, style: theme.textTheme.titleSmall),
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
                  style: AppTheme.tabularStyle(
                    theme.textTheme.labelLarge,
                    color: statusColor,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 19),
                  tooltip: 'Edit budget',
                  onPressed: onEdit,
                ),
                IconButton(
                  icon: Icon(Icons.delete_outline, size: 19, color: fin.negative),
                  tooltip: 'Delete budget',
                  onPressed: onDelete,
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(tokens.radiusSm),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 8,
                backgroundColor: theme.colorScheme.surfaceContainerHigh,
                color: statusColor,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${money.format(status.spent)} / ${money.format(status.effectiveLimit)}',
                  style: AppTheme.tabularStyle(theme.textTheme.bodySmall),
                ),
                Text(
                  status.isOverBudget
                      ? 'Over by ${money.format(status.remaining.abs())}'
                      : '${money.format(status.remaining)} left',
                  style: AppTheme.tabularStyle(
                    theme.textTheme.labelSmall,
                    color: statusColor,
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
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.existing == null ? 'Set Budget Limit' : 'Edit Budget',
                      style: theme.textTheme.titleLarge,
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<int?>(
                      initialValue: _categoryId,
                      decoration: const InputDecoration(labelText: 'Applies To'),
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
                      autofocus: true,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onTapOutside: (_) =>
                          FocusManager.instance.primaryFocus?.unfocus(),
                      decoration: InputDecoration(
                        labelText: 'Budget Limit *',
                        prefixText: '${widget.currencySymbol} ',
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
                      decoration:
                          const InputDecoration(labelText: 'Budget Period'),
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
                    AdaptiveSwitchTile(
                      contentPadding: EdgeInsets.zero,
                      title: 'Rollover unused budget',
                      subtitle: 'Carry unspent balance into the next period',
                      value: _rollover,
                      onChanged: (v) => setState(() => _rollover = v),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: AdaptiveButton(
              expanded: true,
              onPressed: _saving ? null : _submit,
              label: 'Save Budget',
            ),
          ),
        ],
      ),
    );
  }
}

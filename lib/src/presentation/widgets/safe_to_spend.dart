import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/budget_provider.dart';
import 'package:pennypilot/src/presentation/widgets/amount_display.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/services/budget_service.dart';

class SafeToSpend extends ConsumerWidget {
  const SafeToSpend({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final safeToSpendAsync = ref.watch(safeToSpendProvider);
    final statusesAsync = ref.watch(budgetStatusesProvider);
    final appCurrency = ref.watch(appStateProvider).currencyCode;

    return safeToSpendAsync.when(
      data: (SafeToSpendResult result) {
        final theme = Theme.of(context);
        final tokens = AppTokens.of(context);
        final fin = FinancialColors.of(context);
        final catCount = (statusesAsync.valueOrNull ?? const [])
            .where((s) => !s.isOverall)
            .length;

        if (!result.isBudgetSet) {
          return SurfaceCard(
            onTap: () => context.push('/budgets'),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(tokens.radiusControl),
                  ),
                  child: Icon(
                    Icons.pie_chart_outline,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Safe-to-Spend & Budgets',
                          style: theme.textTheme.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        catCount > 0
                            ? '$catCount category budget(s) active • Set monthly overall limit'
                            : 'Set a monthly budget limit to see your daily safe allowance.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
          );
        }

        final ratioLeft = result.monthlyBudget > 0
            ? (result.remainingMonthly / result.monthlyBudget).clamp(0.0, 1.0)
            : 0.0;
        final pctUsed = result.monthlyBudget > 0
            ? ((result.monthlyBudget - result.remainingMonthly) /
                    result.monthlyBudget *
                    100)
                .clamp(0.0, 999.0)
            : 0.0;

        final statusColor = result.remainingMonthly < 0
            ? fin.negative
            : ratioLeft < 0.2
                ? fin.warning
                : fin.positive;

        return SurfaceCard(
          onTap: () => context.push('/budgets'),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Safe to spend today',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Flexible(
                              child: AmountDisplay(
                                amount: result.dailySafeAmount,
                                currency: appCurrency,
                                style: AppTheme.tabularStyle(
                                  theme.textTheme.displaySmall,
                                  fontWeight: FontWeight.w700,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '/ day',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => context.push('/budgets'),
                    child: const Text('Budgets'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Monthly allowance',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    '${(ratioLeft * 100).toStringAsFixed(0)}% remaining',
                    style: AppTheme.tabularStyle(
                      theme.textTheme.labelMedium,
                      color: statusColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(tokens.radiusSm),
                child: LinearProgressIndicator(
                  value: (pctUsed / 100.0).clamp(0.02, 1.0),
                  minHeight: 8,
                  backgroundColor: theme.colorScheme.surfaceContainerHigh,
                  color: statusColor,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _BudgetMetric(
                      label: 'Monthly Limit',
                      child: AmountDisplay(
                        amount: result.monthlyBudget,
                        currency: appCurrency,
                        style: AppTheme.tabularStyle(
                          theme.textTheme.titleSmall,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: _BudgetMetric(
                      label: 'Remaining',
                      alignEnd: true,
                      child: AmountDisplay(
                        amount: result.remainingMonthly,
                        currency: appCurrency,
                        style: AppTheme.tabularStyle(
                          theme.textTheme.titleSmall,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (e, s) => const SizedBox.shrink(),
    );
  }
}

class _BudgetMetric extends StatelessWidget {
  final String label;
  final Widget child;
  final bool alignEnd;

  const _BudgetMetric({
    required this.label,
    required this.child,
    this.alignEnd = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment:
          alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        child,
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/widgets/amount_display.dart';

class CategoriesScroller extends ConsumerWidget {
  const CategoriesScroller({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final transactionsAsync = ref.watch(recentTransactionsProvider);
    final categoriesAsync = ref.watch(categoriesProvider);
    final appCurrency = ref.watch(appStateProvider).currencyCode;
    final currencyService = ref.watch(currencyApiServiceProvider);
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);

    return categoriesAsync.when(
      data: (categories) => transactionsAsync.when(
        data: (transactions) {
          final catMap = <int, double>{};
          for (final t in transactions) {
            if (t.kind != TransactionKind.expense) continue;
            if (t.categoryId != null) {
              final converted = currencyService.convertToTarget(
                t.amount,
                fromCurrency: t.currency,
                toCurrency: appCurrency,
              );
              catMap[t.categoryId!] = (catMap[t.categoryId!] ?? 0) + converted;
            }
          }

          final activeCats = categories
              .where((c) => catMap.containsKey(c.id))
              .toList()
            ..sort((a, b) => (catMap[b.id] ?? 0).compareTo(catMap[a.id] ?? 0));

          if (activeCats.isEmpty) return const SizedBox.shrink();

          return SizedBox(
            height: 84,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: activeCats.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final cat = activeCats[index];
                final amount = catMap[cat.id]!;
                final dotColor = _parseColor(cat.color, theme.colorScheme.primary);

                return Material(
                  color: fin.surfaceCard,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(tokens.radiusControl),
                    side: BorderSide(color: fin.hairlineBorder),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => context.go('/transactions'),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 132, maxWidth: 180),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: dotColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    cat.name,
                                    style: theme.textTheme.labelMedium?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            AmountDisplay(
                              amount: amount,
                              currency: appCurrency,
                              style: AppTheme.tabularStyle(
                                theme.textTheme.titleMedium,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
        loading: () => const SizedBox.shrink(),
        error: (e, s) => const SizedBox.shrink(),
      ),
      loading: () => const SizedBox.shrink(),
      error: (e, s) => const SizedBox.shrink(),
    );
  }

  Color _parseColor(String hex, Color fallback) {
    try {
      return Color(int.parse(hex.replaceFirst('#', '0xFF')));
    } catch (_) {
      return fallback;
    }
  }
}

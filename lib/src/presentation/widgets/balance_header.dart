import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';

class BalanceHeader extends ConsumerWidget {
  const BalanceHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final transactionsAsync = ref.watch(recentTransactionsProvider);
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final currencyFormat = NumberFormat.currency(symbol: 'S/.');

    return SurfaceCard(
      backgroundColor:
          theme.colorScheme.primaryContainer.withValues(alpha: 0.45),
      borderColor: theme.colorScheme.primary.withValues(alpha: 0.2),
      padding: EdgeInsets.all(tokens.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Monthly Spend',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
              Icon(Icons.trending_up, color: theme.colorScheme.primary),
            ],
          ),
          SizedBox(height: tokens.spaceSm),
          transactionsAsync.when(
            data: (transactions) {
              final total =
                  transactions.fold<double>(0, (sum, t) => sum + t.amount);
              return Text(
                currencyFormat.format(total),
                style: AppTheme.tabularStyle(theme.textTheme.headlineLarge)
                    .copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w700,
                ),
              );
            },
            loading: () => const CircularProgressIndicator.adaptive(),
            error: (e, s) => const Text('---'),
          ),
          SizedBox(height: tokens.spaceMd),
          Row(
            children: [
              Icon(Icons.check_circle, size: 16, color: fin.positive),
              SizedBox(width: tokens.spaceXs),
              Text(
                'All data local & encrypted',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/budget_provider.dart';
import 'package:pennypilot/src/presentation/widgets/empty_state.dart';
import 'package:pennypilot/src/services/budget_service.dart';

class SplitSettlementsSheet extends ConsumerWidget {
  const SplitSettlementsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final splitsAsync = ref.watch(allSplitsProvider);
    final symbol =
        CurrencyInfo.getSymbol(ref.watch(appStateProvider).currencyCode);
    final money = NumberFormat.currency(symbol: symbol, decimalDigits: 2);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          tokens.spaceLg,
          tokens.spaceMd,
          tokens.spaceLg,
          tokens.spaceLg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.call_split, color: theme.colorScheme.primary),
                SizedBox(width: tokens.spaceSm),
                Expanded(
                  child: Text(
                    'Bill Splits & Reimbursements',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            SizedBox(height: tokens.spaceSm),
            splitsAsync.when(
              loading: () => Padding(
                padding: EdgeInsets.all(tokens.spaceLg),
                child: const Center(child: CircularProgressIndicator.adaptive()),
              ),
              error: (e, _) => Text('Error loading splits: $e'),
              data: (items) {
                final owed = items
                    .where((i) =>
                        !i.split.isReimbursed &&
                        i.split.participant.trim().toLowerCase() != 'personal')
                    .toList();
                final pendingTotal =
                    owed.fold<double>(0.0, (s, i) => s + i.split.amount);

                if (items.isEmpty) {
                  return const EmptyState(
                    icon: Icons.call_split,
                    title: 'No split bills recorded',
                    message:
                        'Open any transaction and tap "Split Bill" to track shared expenses.',
                  );
                }

                return Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: EdgeInsets.all(tokens.spaceMd),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer
                              .withValues(alpha: 0.45),
                          borderRadius:
                              BorderRadius.circular(tokens.radiusControl),
                        ),
                        child: Text(
                          'Pending reimbursements (excluding Personal): '
                          '${money.format(pendingTotal)} across ${owed.length} split(s)',
                          style: AppTheme.tabularStyle(
                            theme.textTheme.bodySmall,
                          ).copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      SizedBox(height: tokens.spaceSm),
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: items.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (ctx, i) {
                            final SplitWithTransaction item = items[i];
                            final txName = item.transaction?.merchantName ??
                                'Transaction #${item.split.transactionId}';
                            final isPersonal = item.split.participant
                                    .trim()
                                    .toLowerCase() ==
                                'personal';
                            return CheckboxListTile.adaptive(
                              value: item.split.isReimbursed,
                              controlAffinity: ListTileControlAffinity.leading,
                              onChanged: (checked) async {
                                await ref
                                    .read(budgetServiceProvider)
                                    .markSplitReimbursed(
                                      item.split.id,
                                      checked ?? false,
                                    );
                              },
                              title: Text(
                                '${item.split.participant} • ${money.format(item.split.amount)}',
                                style: AppTheme.tabularStyle(
                                  theme.textTheme.bodyMedium,
                                ).copyWith(
                                  fontWeight: FontWeight.w600,
                                  decoration: item.split.isReimbursed
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              subtitle: Text(
                                '$txName'
                                '${isPersonal ? ' (Personal share)' : item.split.isReimbursed ? ' • Settled' : ' • Awaiting reimbursement'}',
                              ),
                              secondary: IconButton(
                                icon: Icon(
                                  Icons.delete_outline,
                                  size: 20,
                                  color: theme.colorScheme.error,
                                ),
                                tooltip: 'Delete split',
                                onPressed: () async {
                                  await ref
                                      .read(budgetServiceProvider)
                                      .deleteSplit(item.split.id);
                                },
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

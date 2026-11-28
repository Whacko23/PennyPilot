import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/budget_provider.dart';
import 'package:pennypilot/src/services/budget_service.dart';

class SplitSettlementsSheet extends ConsumerWidget {
  const SplitSettlementsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final splitsAsync = ref.watch(allSplitsProvider);
    final symbol =
        CurrencyInfo.getSymbol(ref.watch(appStateProvider).currencyCode);
    final money = NumberFormat.currency(symbol: symbol, decimalDigits: 2);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.call_split, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Bill Splits & Reimbursements',
                    style: theme.textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            splitsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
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
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text(
                        'No split bills recorded yet.\nOpen any transaction and tap "Split Bill".',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }

                return Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer
                              .withAlpha(90),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          'Pending reimbursements (excluding Personal): '
                          '${money.format(pendingTotal)} across ${owed.length} split(s)',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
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
                            return CheckboxListTile(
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
                                style: TextStyle(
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
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 19,
                                  color: Colors.red,
                                ),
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

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pennypilot/src/presentation/providers/budget_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/screens/transactions/receipt_scan_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/add_transaction_sheet.dart';
import 'package:pennypilot/src/presentation/screens/transactions/split_settlements_sheet.dart';
import 'package:pennypilot/src/presentation/screens/transactions/transaction_details_screen.dart';
import 'package:pennypilot/src/presentation/screens/subscriptions/subscription_details_screen.dart';
import 'package:pennypilot/src/presentation/widgets/transaction_shimmer.dart';
import 'package:pennypilot/src/presentation/widgets/accounts_debt_summary_card.dart';
import 'package:pennypilot/src/presentation/widgets/categories_scroller.dart';
import 'package:pennypilot/src/presentation/widgets/safe_to_spend.dart';
import 'package:pennypilot/src/presentation/widgets/spending_pulse_chart.dart';
import 'package:pennypilot/src/presentation/widgets/spending_summary_card.dart';
import 'package:pennypilot/src/presentation/widgets/category_pie_chart.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/widgets/transaction_card.dart';
import 'package:pennypilot/src/presentation/widgets/amount_display.dart';

class OverviewTab extends ConsumerWidget {
  final bool isDemoMode;

  const OverviewTab({super.key, this.isDemoMode = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recentTransactionsAsync = ref.watch(recentTransactionsProvider);
    final activeSubscriptionsAsync =
        ref.watch(subscriptionsProvider); // Simplified for now
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar.large(
            expandedHeight: 140,
            flexibleSpace: FlexibleSpaceBar(
              title: Text(
                _getGreeting(context),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              titlePadding:
                  const EdgeInsetsDirectional.only(start: 16, bottom: 16),
            ),
            actions: [
              if (isDemoMode)
                Padding(
                  padding: const EdgeInsets.only(right: 8.0),
                  child: Chip(
                    label: Text(l10n.demo),
                    visualDensity: VisualDensity.compact,
                    backgroundColor: theme.colorScheme.tertiaryContainer,
                    labelStyle:
                        TextStyle(color: theme.colorScheme.onTertiaryContainer),
                  ),
                ),
              IconButton(
                icon: const Icon(Icons.pie_chart_outline),
                tooltip: 'Budgets',
                onPressed: () => context.push('/budgets'),
              ),
              IconButton(
                icon: const Icon(Icons.insights_outlined),
                tooltip: l10n.insights,
                onPressed: () => context.push('/insights'),
              ),
              IconButton(
                icon: const Icon(Icons.settings_outlined),
                tooltip: l10n.settings,
                onPressed: () => context.push('/settings'),
              ),
            ],
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                const SizedBox(height: 8),
                const SpendingSummaryCard(),
                const SizedBox(height: 16),
                const AccountsDebtSummaryCard(),
                const SizedBox(height: 16),
                const SafeToSpend(),
                const _LocalRemindersBanner(),

                const SizedBox(height: 40),
                _sectionHeader(context, l10n.spendingByCategory),
                const SizedBox(height: 16),
                const CategoryPieChart(),
                const SizedBox(height: 20),
                const CategoriesScroller(),

                const SizedBox(height: 40),
                _sectionHeader(context, l10n.spendingPulse),
                const SizedBox(height: 16),
                const SpendingPulseChart(),

                const SizedBox(height: 40),
                _sectionHeader(
                  context,
                  l10n.recentTransactions,
                  trailing: TextButton(
                    onPressed: () => context.go('/transactions'),
                    child: Text(l10n.viewAll),
                  ),
                ),
                const SizedBox(height: 12),
                recentTransactionsAsync.when(
                  data: (transactions) {
                    if (transactions.isEmpty) {
                      return _buildEmptyTransactions(context);
                    }
                    final displayTransactions = transactions.take(3).toList();
                    return Column(
                      children: displayTransactions
                          .map<Widget>((t) => TransactionCard(
                                transaction: t,
                                expandable: false,
                                showConfidence: false,
                                onTap: () => Navigator.of(
                                  context,
                                  rootNavigator: true,
                                ).push(
                                  MaterialPageRoute(
                                    builder: (_) => TransactionDetailsScreen(
                                      transaction: t,
                                    ),
                                  ),
                                ),
                              ))
                          .toList(),
                    );
                  },
                  loading: () => const TransactionShimmer(),
                  error: (e, s) =>
                      Text(l10n.errorLoadingTransactions(e.toString())),
                ),

                const SizedBox(height: 40),
                _sectionHeader(
                  context,
                  l10n.upcomingSubscriptions,
                  trailing: TextButton(
                    onPressed: () => context.go('/subscriptions'),
                    child: Text(l10n.viewAll),
                  ),
                ),
                const SizedBox(height: 12),
                activeSubscriptionsAsync.when(
                  data: (subscriptions) {
                    if (subscriptions.isEmpty) {
                      return _buildEmptyStateCard(
                        context,
                        icon: Icons.subscriptions_outlined,
                        message: l10n.noActiveSubscriptions,
                      );
                    }
                    final topSubs = subscriptions.take(3).toList();
                    return _buildListCard(
                      context,
                      topSubs.map((s) {
                        final daysUntil = s.nextRenewalDate
                                .difference(DateTime.now())
                                .inDays +
                            1;
                        return ListTile(
                          onTap: () => Navigator.of(
                            context,
                            rootNavigator: true,
                          ).push(
                            MaterialPageRoute(
                              builder: (_) => SubscriptionDetailsScreen(
                                subscription: s,
                              ),
                            ),
                          ),
                          leading: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primaryContainer
                                  .withAlpha(51),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(Icons.event_repeat,
                                size: 20, color: theme.colorScheme.primary),
                          ),
                          title: Text(s.serviceName,
                              style: theme.textTheme.titleSmall
                                  ?.copyWith(fontWeight: FontWeight.bold)),
                          subtitle: Text(l10n
                              .renewingInDays(daysUntil > 0 ? daysUntil : 0)),
                          trailing: AmountDisplay(
                            amount: s.amount,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        );
                      }).toList(),
                    );
                  },
                  loading: () => const TransactionShimmer(),
                  error: (e, s) =>
                      Text(l10n.errorLoadingSubscriptions(e.toString())),
                ),
                const SizedBox(height: 100), // Space for FAB
              ]),
            ),
          ),
        ],
      ),
    );
  }

  String _getGreeting(BuildContext context) {
    final hour = DateTime.now().hour;
    if (hour < 5) return 'Late Night Pilot 🌙';
    if (hour < 12) return 'Good Morning ☀️';
    if (hour < 17) return 'Good Afternoon 🌤️';
    if (hour < 21) return 'Good Evening 🌙';
    return 'Night Owl 🦉';
  }

  Widget _sectionHeader(BuildContext context, String title,
      {Widget? trailing}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Container(
              width: 4,
              height: 24,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              title,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
            ),
          ],
        ),
        if (trailing != null) trailing,
      ],
    );
  }

  Widget _buildListCard(BuildContext context, List<Widget> children) {
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant.withAlpha(51)),
      ),
      child: Column(
        children: children,
      ),
    );
  }

  Widget _buildEmptyStateCard(BuildContext context,
      {required IconData icon, required String message}) {
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant.withAlpha(51)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          children: [
            Icon(icon,
                color: Theme.of(context)
                    .colorScheme
                    .onSurfaceVariant
                    .withAlpha(128),
                size: 32),
            const SizedBox(height: 12),
            Text(message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyTransactions(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant.withAlpha(51)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .primaryContainer
                    .withAlpha(51),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.receipt_long_outlined,
                size: 32,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              l10n.noTransactionsYet,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              'Scan a receipt or add an entry to start tracking your spending locally.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 24),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: () {
                    Navigator.of(context, rootNavigator: true).push(
                      MaterialPageRoute(
                        builder: (context) => const ReceiptScanScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.document_scanner),
                  label: Text(l10n.scanReceipt),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      builder: (context) => const AddTransactionSheet(),
                    );
                  },
                  icon: const Icon(Icons.add),
                  label: Text(l10n.addEntry),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LocalRemindersBanner extends ConsumerWidget {
  const _LocalRemindersBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final statuses = ref.watch(budgetStatusesProvider).valueOrNull ?? const [];
    final subs = ref.watch(activeSubscriptionsProvider).valueOrNull ?? const [];
    final splits = ref.watch(allSplitsProvider).valueOrNull ?? const [];

    final alerts = <({
      IconData icon,
      Color color,
      String text,
      VoidCallback onTap,
    })>[];

    for (final s in statuses) {
      if (s.isOverBudget) {
        alerts.add((
          icon: Icons.warning_amber_rounded,
          color: theme.colorScheme.error,
          text: '${s.label} is over budget (${s.percentUsed.toStringAsFixed(0)}%)',
          onTap: () => context.push('/budgets'),
        ));
      } else if (s.isNearLimit) {
        alerts.add((
          icon: Icons.pie_chart_outline,
          color: Colors.orange.shade700,
          text: '${s.label} reached ${s.percentUsed.toStringAsFixed(0)}% of limit',
          onTap: () => context.push('/budgets'),
        ));
      }
    }

    final now = DateTime.now();
    for (final sub in subs) {
      final days = sub.nextRenewalDate.difference(now).inDays + 1;
      if (days >= 0 && days <= 3) {
        alerts.add((
          icon: Icons.event_repeat,
          color: theme.colorScheme.primary,
          text: days == 0
              ? '${sub.serviceName} renews today'
              : '${sub.serviceName} renews in $days day(s)',
          onTap: () => context.go('/subscriptions'),
        ));
      }
    }

    final pendingSplits = splits
        .where((sp) =>
            !sp.split.isReimbursed &&
            sp.split.participant.trim().toLowerCase() != 'personal')
        .length;
    if (pendingSplits > 0) {
      alerts.add((
        icon: Icons.call_split,
        color: theme.colorScheme.tertiary,
        text: '$pendingSplits bill split(s) awaiting reimbursement',
        onTap: () {
          showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            builder: (_) => const SplitSettlementsSheet(),
          );
        },
      ));
    }

    if (alerts.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Card(
        elevation: 0,
        color: theme.colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: theme.colorScheme.outlineVariant.withAlpha(64)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: alerts.take(3).map((a) {
              return ListTile(
                dense: true,
                leading: Icon(a.icon, size: 20, color: a.color),
                title: Text(
                  a.text,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                trailing: const Icon(Icons.chevron_right, size: 18),
                onTap: a.onTap,
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}

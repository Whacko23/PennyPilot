import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/budget_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/providers/navigation_provider.dart';
import 'package:pennypilot/src/presentation/screens/subscriptions/subscription_details_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/add_transaction_sheet.dart';
import 'package:pennypilot/src/presentation/screens/transactions/receipt_scan_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/split_settlements_sheet.dart';
import 'package:pennypilot/src/presentation/screens/transactions/transaction_details_screen.dart';
import 'package:pennypilot/src/presentation/widgets/accounts_debt_summary_card.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/amount_display.dart';
import 'package:pennypilot/src/presentation/widgets/categories_scroller.dart';
import 'package:pennypilot/src/presentation/widgets/category_pie_chart.dart';
import 'package:pennypilot/src/presentation/widgets/safe_to_spend.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/presentation/widgets/spending_pulse_chart.dart';
import 'package:pennypilot/src/presentation/widgets/spending_summary_card.dart';
import 'package:pennypilot/src/presentation/widgets/transaction_card.dart';
import 'package:pennypilot/src/presentation/widgets/transaction_shimmer.dart';

class OverviewTab extends ConsumerWidget {
  final bool isDemoMode;

  const OverviewTab({super.key, this.isDemoMode = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recentTransactionsAsync = ref.watch(recentTransactionsProvider);
    final activeSubscriptionsAsync = ref.watch(subscriptionsProvider);
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final isWide = MediaQuery.sizeOf(context).width >= 720;
    final isIOS = AppTheme.isCupertinoPlatform(context);
    final bottomClearance = 96 + MediaQuery.paddingOf(context).bottom;
    final monthSubtitle = DateFormat('MMMM y').format(DateTime.now());

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            centerTitle: isIOS,
            title: Column(
              crossAxisAlignment:
                  isIOS ? CrossAxisAlignment.center : CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(l10n.overview, style: theme.textTheme.titleLarge),
                Text(
                  isDemoMode ? '$monthSubtitle • ${l10n.demo}' : monthSubtitle,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            actions: [
              if (isIOS)
                IconButton(
                  icon: const Icon(Icons.add),
                  tooltip: 'Quick actions',
                  onPressed: () => showQuickActionsMenu(context, ref),
                ),
              IconButton(
                icon: const Icon(Icons.pie_chart_outline),
                tooltip: 'Budgets',
                onPressed: () => context.push('/budgets'),
              ),
              AdaptiveMenu<String>(
                tooltip: 'More',
                items: [
                  AdaptiveMenuItem(
                    value: 'insights',
                    label: l10n.insights,
                    materialIcon: Icons.insights_outlined,
                  ),
                  const AdaptiveMenuItem(
                    value: 'wallet_tap',
                    label: 'Tap-to-Pay Popups',
                    materialIcon: Icons.contactless_outlined,
                  ),
                  AdaptiveMenuItem(
                    value: 'settings',
                    label: l10n.settings,
                    materialIcon: Icons.settings_outlined,
                  ),
                ],
                onSelected: (v) {
                  if (v == 'insights') context.push('/insights');
                  if (v == 'wallet_tap') context.push('/wallet-tap');
                  if (v == 'settings') context.push('/settings');
                },
              ),
            ],
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(tokens.spaceLg, tokens.spaceMd,
                tokens.spaceLg, bottomClearance),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                if (isWide)
                  const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: SpendingSummaryCard()),
                      SizedBox(width: 16),
                      Expanded(child: SafeToSpend()),
                    ],
                  )
                else ...[
                  const SpendingSummaryCard(),
                  const SizedBox(height: 12),
                  const SafeToSpend(),
                ],
                const SizedBox(height: 12),
                const AccountsDebtSummaryCard(),
                const _LocalRemindersBanner(),
                const SizedBox(height: 24),
                _sectionHeader(
                  context,
                  l10n.spendingByCategory,
                  trailing: TextButton(
                    onPressed: () => context.push('/insights'),
                    child: Text(l10n.insights),
                  ),
                ),
                const SizedBox(height: 10),
                const CategoryPieChart(),
                const SizedBox(height: 12),
                const CategoriesScroller(),
                const SizedBox(height: 24),
                _sectionHeader(context, l10n.spendingPulse),
                const SizedBox(height: 10),
                const SpendingPulseChart(),
                const SizedBox(height: 24),
                _sectionHeader(
                  context,
                  l10n.recentTransactions,
                  trailing: TextButton(
                    onPressed: () => context.go('/transactions'),
                    child: Text(l10n.viewAll),
                  ),
                ),
                const SizedBox(height: 8),
                recentTransactionsAsync.when(
                  data: (transactions) {
                    if (transactions.isEmpty) {
                      return _buildEmptyTransactions(context);
                    }
                    final displayTransactions = transactions.take(3).toList();
                    return Column(
                      children: displayTransactions
                          .map<Widget>(
                            (t) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: TransactionCard(
                                transaction: t,
                                margin: EdgeInsets.zero,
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
                              ),
                            ),
                          )
                          .toList(),
                    );
                  },
                  loading: () => const TransactionShimmer(),
                  error: (e, s) => Text(
                    l10n.errorLoadingTransactions(e.toString()),
                    style: TextStyle(color: fin.negative),
                  ),
                ),
                const SizedBox(height: 24),
                _sectionHeader(
                  context,
                  l10n.upcomingSubscriptions,
                  trailing: TextButton(
                    onPressed: () => context.go('/subscriptions'),
                    child: Text(l10n.viewAll),
                  ),
                ),
                const SizedBox(height: 8),
                activeSubscriptionsAsync.when(
                  data: (subscriptions) {
                    if (subscriptions.isEmpty) {
                      return SurfaceCard(
                        padding: const EdgeInsets.all(20),
                        child: Row(
                          children: [
                            Icon(Icons.event_repeat_outlined,
                                color: theme.colorScheme.onSurfaceVariant),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                l10n.noActiveSubscriptions,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    final topSubs = subscriptions.take(3).toList();
                    return SurfaceCard(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        children: topSubs.asMap().entries.map((entry) {
                          final s = entry.value;
                          final daysUntil = s.nextRenewalDate
                                  .difference(DateTime.now())
                                  .inDays +
                              1;
                          return Column(
                            children: [
                              if (entry.key > 0)
                                const Divider(height: 1, indent: 64),
                              ListTile(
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
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.primaryContainer,
                                    borderRadius: BorderRadius.circular(
                                        tokens.radiusControl),
                                  ),
                                  child: Icon(
                                    Icons.event_repeat,
                                    size: 20,
                                    color: theme.colorScheme.onPrimaryContainer,
                                  ),
                                ),
                                title: Text(
                                  s.serviceName,
                                  style: theme.textTheme.titleSmall,
                                ),
                                subtitle: Text(
                                  l10n.renewingInDays(
                                      daysUntil > 0 ? daysUntil : 0),
                                ),
                                trailing: AmountDisplay(
                                  amount: s.amount,
                                  currency: s.currency,
                                  style: AppTheme.tabularStyle(
                                    theme.textTheme.titleMedium,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                    );
                  },
                  loading: () => const TransactionShimmer(),
                  error: (e, s) => Text(
                    l10n.errorLoadingSubscriptions(e.toString()),
                    style: TextStyle(color: fin.negative),
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String title,
      {Widget? trailing}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (trailing != null) trailing,
      ],
    );
  }

  Widget _buildEmptyTransactions(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return SurfaceCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Icon(
            Icons.receipt_long_outlined,
            size: 28,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 10),
          Text(l10n.noTransactionsYet, style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            'Scan a receipt or add an entry to begin tracking locally.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              AdaptiveButton(
                label: l10n.scanReceipt,
                icon: Icons.document_scanner_outlined,
                onPressed: () {
                  Navigator.of(context, rootNavigator: true).push(
                    MaterialPageRoute(
                      builder: (_) => const ReceiptScanScreen(),
                    ),
                  );
                },
              ),
              AdaptiveButton(
                label: l10n.addEntry,
                icon: Icons.add,
                variant: AdaptiveButtonVariant.outlined,
                onPressed: () => AdaptiveSheet.show<void>(
                  context: context,
                  builder: (_) => const AddTransactionSheet(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LocalRemindersBanner extends ConsumerWidget {
  const _LocalRemindersBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final fin = FinancialColors.of(context);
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
          color: fin.negative,
          text: '${s.label} is over budget (${s.percentUsed.toStringAsFixed(0)}%)',
          onTap: () => context.push('/budgets'),
        ));
      } else if (s.isNearLimit) {
        alerts.add((
          icon: Icons.pie_chart_outline,
          color: fin.warning,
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
        color: fin.transfer,
        text: '$pendingSplits bill split(s) awaiting reimbursement',
        onTap: () {
          AdaptiveSheet.show<void>(
            context: context,
            builder: (_) => const SplitSettlementsSheet(),
          );
        },
      ));
    }

    if (alerts.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SurfaceCard(
        padding: const EdgeInsets.symmetric(vertical: 4),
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
    );
  }
}

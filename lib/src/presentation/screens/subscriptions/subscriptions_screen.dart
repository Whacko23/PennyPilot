import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/subscription_model.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/screens/subscriptions/add_subscription_sheet.dart';
import 'package:pennypilot/src/presentation/screens/subscriptions/subscription_details_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/bank_statement_import_screen.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/amount_display.dart';
import 'package:pennypilot/src/presentation/widgets/empty_state.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/presentation/widgets/subscription_card.dart';

class SubscriptionsScreen extends ConsumerStatefulWidget {
  const SubscriptionsScreen({super.key});

  @override
  ConsumerState<SubscriptionsScreen> createState() =>
      _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends ConsumerState<SubscriptionsScreen> {
  String _filter = 'all';

  void _showAddSheet() {
    AdaptiveSheet.show<void>(
      context: context,
      builder: (_) => const AddSubscriptionSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final subscriptionsAsync = ref.watch(subscriptionsProvider);
    final statsAsync = ref.watch(subscriptionStatsProvider);
    final l10n = AppLocalizations.of(context)!;
    final isIOS = AppTheme.isCupertinoPlatform(context);
    final bottomPad = 96 + MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      body: RefreshIndicator.adaptive(
        onRefresh: () async {
          ref.invalidate(subscriptionsProvider);
          ref.invalidate(subscriptionStatsProvider);
          await Future.delayed(const Duration(milliseconds: 400));
        },
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              centerTitle: isIOS,
              title: Text(l10n.subscriptions),
              actions: [
                IconButton(
                  icon: const Icon(Icons.psychology_outlined),
                  tooltip: l10n.intelligence,
                  onPressed: () => context.push('/intelligence'),
                ),
                if (isIOS)
                  IconButton(
                    icon: const Icon(Icons.add),
                    tooltip: l10n.addSubscription,
                    onPressed: _showAddSheet,
                  ),
                AdaptiveMenu<String>(
                  tooltip: 'More options',
                  items: [
                    const AdaptiveMenuItem(
                      value: 'add',
                      label: 'Add Subscription',
                      materialIcon: Icons.add,
                    ),
                    const AdaptiveMenuItem(
                      value: 'import',
                      label: 'Import Statement',
                      materialIcon: Icons.upload_file_outlined,
                    ),
                    AdaptiveMenuItem(
                      value: 'settings',
                      label: l10n.settings,
                      materialIcon: Icons.settings_outlined,
                    ),
                  ],
                  onSelected: (v) {
                    if (v == 'add') _showAddSheet();
                    if (v == 'import') {
                      Navigator.of(context, rootNavigator: true).push(
                        MaterialPageRoute(
                          builder: (_) => const BankStatementImportScreen(),
                        ),
                      );
                    }
                    if (v == 'settings') context.push('/settings');
                  },
                ),
              ],
            ),
            subscriptionsAsync.when(
              data: (subscriptions) {
                if (subscriptions.isEmpty) {
                  return SliverFillRemaining(
                    child: EmptyState(
                      icon: Icons.event_repeat_outlined,
                      title: l10n.noSubscriptionsFound,
                      message: l10n.noSubscriptionsDescription,
                      action: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          AdaptiveButton(
                            onPressed: _showAddSheet,
                            icon: Icons.add,
                            label: l10n.addManually,
                          ),
                          AdaptiveButton(
                            variant: AdaptiveButtonVariant.outlined,
                            onPressed: () {
                              Navigator.of(context, rootNavigator: true).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const BankStatementImportScreen(),
                                ),
                              );
                            },
                            icon: Icons.upload_file_outlined,
                            label: 'Import Statement',
                          ),
                        ],
                      ),
                    ),
                  );
                }

                var filteredSubscriptions = subscriptions;
                if (_filter != 'all') {
                  final filterState = _getLifecycleState(_filter);
                  filteredSubscriptions = subscriptions
                      .where((s) => s.lifecycleState == filterState)
                      .toList();
                }

                return SliverMainAxisGroup(
                  slivers: [
                    SliverToBoxAdapter(
                      child: statsAsync.when(
                        data: (stats) => Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                          child: _buildRefinedStats(context, stats),
                        ),
                        loading: () => const SizedBox(height: 96),
                        error: (_, _) => const SizedBox.shrink(),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 52,
                        child: ListView(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 6,
                          ),
                          scrollDirection: Axis.horizontal,
                          children: [
                            _buildFilterChip(l10n.all, 'all'),
                            _buildFilterChip(l10n.active, 'active'),
                            _buildFilterChip(l10n.trial, 'trial'),
                            _buildFilterChip(l10n.paused, 'paused'),
                            _buildFilterChip(l10n.ended, 'ended'),
                          ],
                        ),
                      ),
                    ),
                    if (filteredSubscriptions.isEmpty)
                      SliverFillRemaining(
                        child: EmptyState(
                          icon: Icons.filter_alt_off_outlined,
                          title: l10n.noFilteredSubscriptions(_filter == 'all'
                              ? l10n.all
                              : _filter.toUpperCase()),
                          message: l10n.trySelectingDifferentFilter,
                          action: AdaptiveButton(
                            variant: AdaptiveButtonVariant.text,
                            onPressed: () => setState(() => _filter = 'all'),
                            label: l10n.showAll,
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: EdgeInsets.only(bottom: bottomPad),
                        sliver: SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (context, index) {
                              final subscription = filteredSubscriptions[index];
                              return SubscriptionCard(
                                subscription: subscription,
                                showDetails: true,
                                onTap: () {
                                  Navigator.of(context, rootNavigator: true)
                                      .push(
                                    MaterialPageRoute(
                                      builder: (_) => SubscriptionDetailsScreen(
                                        subscription: subscription,
                                      ),
                                    ),
                                  );
                                },
                              );
                            },
                            childCount: filteredSubscriptions.length,
                          ),
                        ),
                      ),
                  ],
                );
              },
              loading: () => const SliverFillRemaining(child: LoadingState()),
              error: (error, stack) => SliverFillRemaining(
                child: ErrorState(
                  title: l10n.failedToLoad,
                  message: error.toString(),
                  onRetry: () => ref.refresh(subscriptionsProvider),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRefinedStats(BuildContext context, Map<String, dynamic> stats) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final monthlyTotal = (stats['totalMonthlySpend'] as num? ?? 0).toDouble();
    final annualTotal = monthlyTotal * 12;

    return SurfaceCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.monthlySpend, style: theme.textTheme.labelSmall),
                    const SizedBox(height: 2),
                    AmountDisplay(
                      amount: monthlyTotal,
                      style: AppTheme.tabularStyle(
                        theme.textTheme.titleLarge,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('Projected Annual', style: theme.textTheme.labelSmall),
                    const SizedBox(height: 2),
                    AmountDisplay(
                      amount: annualTotal,
                      style: AppTheme.tabularStyle(
                        theme.textTheme.titleMedium,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(height: 1),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildStatItem(context, l10n.active,
                  stats['active']?.toString() ?? '0'),
              _buildStatItem(context, l10n.trial,
                  stats['trial']?.toString() ?? '0'),
              _buildStatItem(context, l10n.paused,
                  stats['paused']?.toString() ?? '0'),
              _buildStatItem(context, l10n.ended,
                  stats['ended']?.toString() ?? '0'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem(BuildContext context, String label, String value) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: AppTheme.tabularStyle(theme.textTheme.titleMedium),
        ),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildFilterChip(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: _filter == value,
        onSelected: (_) => setState(() => _filter = value),
      ),
    );
  }

  SubscriptionLifecycleState _getLifecycleState(String filter) {
    switch (filter) {
      case 'active':
        return SubscriptionLifecycleState.active;
      case 'trial':
        return SubscriptionLifecycleState.trial;
      case 'paused':
        return SubscriptionLifecycleState.paused;
      case 'ended':
        return SubscriptionLifecycleState.ended;
      default:
        return SubscriptionLifecycleState.active;
    }
  }
}

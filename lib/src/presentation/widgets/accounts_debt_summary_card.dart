import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/screens/accounts/accounts_debt_screen.dart';
import 'package:pennypilot/src/presentation/widgets/amount_display.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/services/accounts_debt_service.dart';

class AccountsDebtSummaryCard extends ConsumerStatefulWidget {
  const AccountsDebtSummaryCard({super.key});

  @override
  ConsumerState<AccountsDebtSummaryCard> createState() =>
      _AccountsDebtSummaryCardState();
}

class _AccountsDebtSummaryCardState
    extends ConsumerState<AccountsDebtSummaryCard> {
  String? _ownerFilter;

  void _openPlanner(BuildContext context) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        builder: (_) => AccountsDebtScreen(initialOwnerFilter: _ownerFilter),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final service = ref.watch(accountsDebtServiceProvider);
    final owners = service.getOwners();
    if (_ownerFilter != null &&
        !owners.any((o) => o.toLowerCase() == _ownerFilter!.toLowerCase())) {
      _ownerFilter = null;
    }

    final currencyCode = ref.watch(appStateProvider).currencyCode;
    final symbol = CurrencyInfo.getSymbol(currencyCode);
    final money = NumberFormat.currency(symbol: symbol, decimalDigits: 2);
    final allAccounts = service.getAccounts();
    final allIncome = service.getIncomeAndGains();
    final allGoals = service.getSavingsGoals();

    if (allAccounts.isEmpty && allIncome.isEmpty && allGoals.isEmpty) {
      return SurfaceCard(
        onTap: () => _openPlanner(context),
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
                Icons.account_balance_outlined,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Cash, Debt & Payoff Planner',
                      style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    'Track local balances, APRs, household debts, and income projections.',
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

    final rec = service.buildRecommendation(
      ownerFilter: _ownerFilter,
      strategy: PayoffStrategy.avalanche,
    );
    final summary = rec.summary;

    return SurfaceCard(
      onTap: () => _openPlanner(context),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Cash & Debt Position',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              TextButton(
                onPressed: () => _openPlanner(context),
                child: const Text('Planner'),
              ),
            ],
          ),
          if (owners.length > 1) ...[
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ChoiceChip(
                    label: const Text('All'),
                    visualDensity: VisualDensity.compact,
                    selected: _ownerFilter == null,
                    onSelected: (_) => setState(() => _ownerFilter = null),
                  ),
                  const SizedBox(width: 6),
                  ...owners.map(
                    (o) => Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(o),
                        visualDensity: VisualDensity.compact,
                        selected: _ownerFilter?.toLowerCase() == o.toLowerCase(),
                        onSelected: (_) => setState(() => _ownerFilter = o),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _metric(
                  theme,
                  'Cash',
                  AmountDisplay(
                    amount: summary.totalCash,
                    currency: currencyCode,
                    style: AppTheme.tabularStyle(
                      theme.textTheme.titleMedium,
                      color: fin.positive,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: _metric(
                  theme,
                  'Debt',
                  AmountDisplay(
                    amount: summary.totalDebt,
                    currency: currencyCode,
                    style: AppTheme.tabularStyle(
                      theme.textTheme.titleMedium,
                      color: summary.totalDebt > 0 ? fin.negative : fin.positive,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: _metric(
                  theme,
                  'Weighted APR',
                  Text(
                    '${summary.weightedApr.toStringAsFixed(2)}%',
                    style: AppTheme.tabularStyle(
                      theme.textTheme.titleMedium,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (summary.hasIncomeOrGains || allGoals.isNotEmpty || summary.totalDebt > 0) ...[
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 10),
          ],
          if (summary.hasIncomeOrGains)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                'Income ${money.format(summary.recurringMonthlyIncome)}/mo'
                '${summary.oneTimeGainsTotal > 0 ? ' • Gains ${money.format(summary.oneTimeGainsTotal)}' : ''}'
                '${summary.totalDebt > 0 && !rec.activePlan.hitMaxHorizon ? ' • Debt-free in ${rec.activePlan.monthsToDebtFree} mo' : ''}',
                style: AppTheme.tabularStyle(
                  theme.textTheme.bodySmall,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (allGoals.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                'Savings Goals (${allGoals.length}): '
                '${money.format(allGoals.fold<double>(0.0, (s, g) => s + g.currentAmount))} '
                'of ${money.format(allGoals.fold<double>(0.0, (s, g) => s + g.targetAmount))}',
                style: AppTheme.tabularStyle(
                  theme.textTheme.bodySmall,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          if (summary.totalDebt > 0)
            Row(
              children: [
                Icon(Icons.lightbulb_outline,
                    size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${rec.headline} • Interest ~${money.format(summary.monthlyInterestCost)}/mo',
                    style: AppTheme.tabularStyle(
                      theme.textTheme.labelMedium,
                      color: theme.colorScheme.onSurface,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _metric(ThemeData theme, String label, Widget value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        value,
      ],
    );
  }
}

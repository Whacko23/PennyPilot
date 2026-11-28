import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/screens/accounts/accounts_debt_screen.dart';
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
    final service = ref.watch(accountsDebtServiceProvider);
    final owners = service.getOwners();
    if (_ownerFilter != null &&
        !owners.any((o) => o.toLowerCase() == _ownerFilter!.toLowerCase())) {
      _ownerFilter = null;
    }

    final symbol =
        CurrencyInfo.getSymbol(ref.watch(appStateProvider).currencyCode);
    final money = NumberFormat.currency(symbol: symbol, decimalDigits: 2);
    final allAccounts = service.getAccounts();
    final allIncome = service.getIncomeAndGains();
    final allGoals = service.getSavingsGoals();

    if (allAccounts.isEmpty && allIncome.isEmpty && allGoals.isEmpty) {
      return Card(
        elevation: 0,
        color: theme.colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: theme.colorScheme.outlineVariant.withAlpha(64),
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => _openPlanner(context),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: theme.colorScheme.primaryContainer,
                  child: Icon(
                    Icons.account_balance_outlined,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Cash, Family Debt & APR Planner',
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Add bank balances & family cards/loans to see weighted APR and what to pay off first.',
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
          ),
        ),
      );
    }

    final rec = service.buildRecommendation(
      ownerFilter: _ownerFilter,
      strategy: PayoffStrategy.avalanche,
    );
    final summary = rec.summary;

    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withAlpha(64),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () => _openPlanner(context),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.account_balance_wallet_outlined,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Cash, Debt & APR',
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _openPlanner(context),
                    child: const Text('Planner'),
                  ),
                ],
              ),
              if (owners.length > 1) ...[
                const SizedBox(height: 4),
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
                      ...owners.map((o) => Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(o),
                              visualDensity: VisualDensity.compact,
                              selected: _ownerFilter?.toLowerCase() ==
                                  o.toLowerCase(),
                              onSelected: (_) =>
                                  setState(() => _ownerFilter = o),
                            ),
                          )),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _metric(
                      theme,
                      'Cash',
                      money.format(summary.totalCash),
                      Colors.green.shade700,
                    ),
                  ),
                  Expanded(
                    child: _metric(
                      theme,
                      'Debt',
                      money.format(summary.totalDebt),
                      summary.totalDebt > 0
                          ? theme.colorScheme.error
                          : Colors.green.shade700,
                    ),
                  ),
                  Expanded(
                    child: _metric(
                      theme,
                      'Weighted APR',
                      '${summary.weightedApr.toStringAsFixed(2)}%',
                      theme.colorScheme.primary,
                    ),
                  ),
                ],
              ),
              if (summary.hasIncomeOrGains) ...[
                const SizedBox(height: 8),
                Text(
                  'Income: ${money.format(summary.recurringMonthlyIncome)}/mo'
                  '${summary.oneTimeGainsTotal > 0 ? ' • Gains ${money.format(summary.oneTimeGainsTotal)}' : ''}'
                  '${summary.totalDebt > 0 && !rec.activePlan.hitMaxHorizon ? ' • Debt-free in ${rec.activePlan.monthsToDebtFree} mo' : ''}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (allGoals.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'Savings Goals (${allGoals.length}): '
                  '${money.format(allGoals.fold<double>(0.0, (s, g) => s + g.currentAmount))} '
                  'of ${money.format(allGoals.fold<double>(0.0, (s, g) => s + g.targetAmount))}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (summary.totalDebt > 0) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer.withAlpha(80),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.lightbulb_outline,
                          size: 16, color: theme.colorScheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${rec.headline} • Interest ~${money.format(summary.monthlyInterestCost)}/mo',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _metric(ThemeData theme, String label, String val, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            val,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

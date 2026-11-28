import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/services/accounts_debt_service.dart';

class AccountsDebtScreen extends ConsumerStatefulWidget {
  final String? initialOwnerFilter;

  const AccountsDebtScreen({super.key, this.initialOwnerFilter});

  @override
  ConsumerState<AccountsDebtScreen> createState() => _AccountsDebtScreenState();
}

class _AccountsDebtScreenState extends ConsumerState<AccountsDebtScreen> {
  String? _selectedOwner; // null = All Household
  PayoffStrategy _strategy = PayoffStrategy.avalanche;
  double _extraMonthly = 0.0;
  bool _useExcessCash = false;
  bool _includeIncomeAndGains = true;
  bool _applyOneTimeGains = true;
  final double _emergencyBuffer = 1000.0;

  @override
  void initState() {
    super.initState();
    _selectedOwner = widget.initialOwnerFilter;
  }

  Future<void> _openAccountSheet({FinancialAccount? existing}) async {
    final service = ref.read(accountsDebtServiceProvider);
    final saved = await AdaptiveSheet.show<bool>(
      context: context,
      builder: (_) => _AccountEditorSheet(
        service: service,
        existing: existing,
        defaultOwner: _selectedOwner ?? 'Me',
        currencySymbol:
            CurrencyInfo.getSymbol(ref.read(appStateProvider).currencyCode),
      ),
    );
    if (saved == true && mounted) {
      final owners = service.getOwners();
      if (_selectedOwner != null &&
          !owners.any((o) => o.toLowerCase() == _selectedOwner!.toLowerCase())) {
        setState(() => _selectedOwner = null);
      }
    }
  }

  Future<void> _openIncomeGainSheet({IncomeOrGainEntry? existing}) async {
    final service = ref.read(accountsDebtServiceProvider);
    final saved = await AdaptiveSheet.show<bool>(
      context: context,
      builder: (_) => _IncomeGainEditorSheet(
        service: service,
        existing: existing,
        defaultOwner: _selectedOwner ?? 'Me',
        currencySymbol:
            CurrencyInfo.getSymbol(ref.read(appStateProvider).currencyCode),
      ),
    );
    if (saved == true && mounted) {
      final owners = service.getOwners();
      if (_selectedOwner != null &&
          !owners.any((o) => o.toLowerCase() == _selectedOwner!.toLowerCase())) {
        setState(() => _selectedOwner = null);
      }
    }
  }

  Future<void> _editMonthlyExpenses(AccountsDebtService service) async {
    final symbol =
        CurrencyInfo.getSymbol(ref.read(appStateProvider).currencyCode);
    final updated = await AdaptiveDialog.show<double>(
      context: context,
      builder: (_) => _MonthlyExpensesDialog(
        initialExpenses: service.monthlyLivingExpenses,
        currencySymbol: symbol,
      ),
    );
    if (updated == null) return;
    await service.setMonthlyLivingExpenses(updated);
  }

  Future<void> _quickUpdateBalance(FinancialAccount account) async {
    final symbol =
        CurrencyInfo.getSymbol(ref.read(appStateProvider).currencyCode);
    final result = await AdaptiveDialog.show<({double balance, double apr})>(
      context: context,
      builder: (_) => _QuickBalanceDialog(
        account: account,
        currencySymbol: symbol,
      ),
    );
    if (result == null) return;
    await ref.read(accountsDebtServiceProvider).updateBalanceAndApr(
          id: account.id,
          balance: result.balance,
          aprPercent: account.isDebt ? result.apr : null,
        );
  }

  Future<void> _openSavingsGoalSheet({SavingsGoal? existing}) async {
    final service = ref.read(accountsDebtServiceProvider);
    final symbol =
        CurrencyInfo.getSymbol(ref.read(appStateProvider).currencyCode);
    await AdaptiveSheet.show<bool>(
      context: context,
      builder: (_) => _SavingsGoalEditorSheet(
        service: service,
        existing: existing,
        currencySymbol: symbol,
      ),
    );
  }

  Future<void> _contributeToGoal(SavingsGoal goal) async {
    final symbol =
        CurrencyInfo.getSymbol(ref.read(appStateProvider).currencyCode);
    final delta = await AdaptiveDialog.show<double>(
      context: context,
      builder: (_) => _GoalContributeDialog(
        goal: goal,
        currencySymbol: symbol,
      ),
    );
    if (delta == null || delta <= 0) return;
    await ref.read(accountsDebtServiceProvider).contributeToGoal(goal.id, delta);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final isApple = AppTheme.isCupertinoPlatform(context);
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final service = ref.watch(accountsDebtServiceProvider);
    final owners = service.getOwners();
    if (_selectedOwner != null &&
        !owners.any((o) => o.toLowerCase() == _selectedOwner!.toLowerCase())) {
      _selectedOwner = null;
    }

    final currencySymbol =
        CurrencyInfo.getSymbol(ref.watch(appStateProvider).currencyCode);
    final money =
        NumberFormat.currency(symbol: currencySymbol, decimalDigits: 2);
    final moneyCompact =
        NumberFormat.currency(symbol: currencySymbol, decimalDigits: 0);

    final rec = service.buildRecommendation(
      ownerFilter: _selectedOwner,
      strategy: _strategy,
      extraMonthlyPayment: _extraMonthly,
      useExcessCash: _useExcessCash,
      emergencyBuffer: _emergencyBuffer,
      includeIncomeAndGains: _includeIncomeAndGains,
      applyOneTimeGains: _applyOneTimeGains,
    );
    final summary = rec.summary;

    return AdaptiveScaffold(
      appBar: AdaptiveAppBar(
        title: 'Accounts, Family & Debt',
        actions: [
          IconButton(
            icon: const Icon(Icons.trending_up),
            tooltip: 'Add income or gain',
            onPressed: () => _openIncomeGainSheet(),
          ),
          IconButton(
            icon: const Icon(Icons.add_circle_outline),
            tooltip: 'Add account or debt',
            onPressed: () => _openAccountSheet(),
          ),
        ],
      ),
      body: summary.accounts.isEmpty &&
              summary.incomeAndGains.isEmpty &&
              service.getSavingsGoals().isEmpty &&
              owners.isEmpty
          ? _buildEmptyState(theme)
          : ListView(
              padding: EdgeInsets.fromLTRB(
                tokens.spaceMd,
                tokens.spaceMd,
                tokens.spaceMd,
                (isApple ? tokens.spaceLg : 96) + bottomSafe,
              ),
              children: [
                if (owners.isNotEmpty) _buildOwnerFilterRow(owners),
                const SizedBox(height: 12),
                _buildKpiSummary(theme, summary, money),
                const SizedBox(height: 16),
                _buildPayoffPlannerCard(
                    theme, service, rec, money, moneyCompact),
                if (_selectedOwner == null && summary.people.length > 1) ...[
                  const SizedBox(height: 16),
                  _buildFamilyBreakdownSection(theme, summary, money),
                ],
                const SizedBox(height: 16),
                _buildIncomeGainsSection(
                  theme: theme,
                  service: service,
                  summary: summary,
                  money: money,
                ),
                const SizedBox(height: 16),
                _buildSavingsGoalsSection(
                  theme: theme,
                  service: service,
                  goals: service.getSavingsGoals(),
                  money: money,
                ),
                const SizedBox(height: 16),
                _buildAccountGroupSection(
                  theme: theme,
                  title: 'Cash & Bank Accounts',
                  icon: Icons.account_balance_wallet_outlined,
                  accounts: summary.cashAccounts,
                  money: money,
                  emptyHint: 'No checking, savings, or cash accounts added.',
                ),
                const SizedBox(height: 16),
                _buildAccountGroupSection(
                  theme: theme,
                  title: 'Credit Cards & Debts',
                  icon: Icons.credit_card_outlined,
                  accounts: summary.debtAccounts,
                  money: money,
                  emptyHint: 'No debts tracked for this view.',
                ),
              ],
            ),
      androidFloatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openAccountSheet(),
        icon: const Icon(Icons.add),
        label: const Text('Add Account / Debt'),
      ),
    );
  }

  Widget _buildEmptyState(ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer.withAlpha(80),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.account_balance_outlined,
                size: 42,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Track Cash, Family Debt & APR',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Add checking/savings balances plus credit cards or loans for yourself and family members. '
              'PennyPilot calculates weighted APR, monthly interest burn, and what to pay off first.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 10,
              children: [
                FilledButton.icon(
                  onPressed: () => _openAccountSheet(),
                  icon: const Icon(Icons.add),
                  label: const Text('Add First Account or Debt'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _openIncomeGainSheet(),
                  icon: const Icon(Icons.trending_up),
                  label: const Text('Add Income / Gain'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _openSavingsGoalSheet(),
                  icon: const Icon(Icons.flag_outlined),
                  label: const Text('Add Savings Goal'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSavingsGoalsSection({
    required ThemeData theme,
    required AccountsDebtService service,
    required List<SavingsGoal> goals,
    required NumberFormat money,
  }) {
    final totalSaved =
        goals.fold<double>(0.0, (s, g) => s + g.currentAmount);
    final totalTarget =
        goals.fold<double>(0.0, (s, g) => s + g.targetAmount);

    return ShadcnCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.flag_outlined, size: 20, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Savings Goals & Sinking Funds (${goals.length})',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              TextButton.icon(
                onPressed: () => _openSavingsGoalSheet(),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add Goal'),
              ),
            ],
          ),
          if (goals.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Saved ${money.format(totalSaved)} of ${money.format(totalTarget)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (goals.isEmpty)
            Text(
              'Create emergency fund, travel, or sinking fund goals to track savings alongside debt payoff.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else
            ...goals.map((goal) {
              final tokens = AppTokens.of(context);
              final fin = FinancialColors.of(context);
              final progress = (goal.progressPercent / 100.0).clamp(0.0, 1.0);
              final monthsLeft = goal.estimatedMonthsRemaining;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(tokens.radiusCard),
                  border: Border.all(color: fin.hairlineBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            goal.name,
                            style: theme.textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                        ),
                        Text(
                          '${goal.progressPercent.toStringAsFixed(0)}%',
                          style: AppTheme.tabularStyle(
                            theme.textTheme.labelLarge,
                          ).copyWith(
                            color: goal.isCompleted
                                ? fin.positive
                                : theme.colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(tokens.radiusSm),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 8,
                        backgroundColor:
                            theme.colorScheme.surfaceContainerHighest,
                        color: goal.isCompleted
                            ? fin.positive
                            : theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${money.format(goal.currentAmount)} / ${money.format(goal.targetAmount)}'
                      '${monthsLeft != null && monthsLeft > 0 ? ' • ~$monthsLeft mo at ${money.format(goal.monthlyContribution)}/mo' : ''}'
                      '${goal.isCompleted ? ' • Goal reached!' : ''}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton.icon(
                          onPressed: () => _contributeToGoal(goal),
                          icon: const Icon(Icons.add_circle_outline, size: 17),
                          label: const Text('Contribute'),
                        ),
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          tooltip: 'Edit goal',
                          onPressed: () =>
                              _openSavingsGoalSheet(existing: goal),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.delete_outline,
                            size: 18,
                            color: theme.colorScheme.error,
                          ),
                          tooltip: 'Delete goal',
                          onPressed: () => service.deleteSavingsGoal(goal.id),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildOwnerFilterRow(List<String> owners) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          ChoiceChip(
            label: const Text('All Household'),
            selected: _selectedOwner == null,
            onSelected: (_) => setState(() => _selectedOwner = null),
          ),
          const SizedBox(width: 8),
          ...owners.map(
            (owner) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                avatar: CircleAvatar(
                  radius: 10,
                  child: Text(
                    owner.isNotEmpty ? owner[0].toUpperCase() : '?',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
                label: Text(owner),
                selected: _selectedOwner?.toLowerCase() == owner.toLowerCase(),
                onSelected: (_) => setState(() => _selectedOwner = owner),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiSummary(
    ThemeData theme,
    HouseholdAccountsSummary summary,
    NumberFormat money,
  ) {
    final fin = FinancialColors.of(context);
    final netPositive = summary.netPosition >= 0;
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.65,
      children: [
        ShadcnCard(
          title: 'Cash Balance',
          subtitle: '${summary.cashAccounts.length} account(s)',
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              money.format(summary.totalCash),
              style: AppTheme.tabularStyle(theme.textTheme.titleLarge).copyWith(
                fontWeight: FontWeight.bold,
                color: fin.positive,
              ),
            ),
          ),
        ),
        ShadcnCard(
          title: 'Total Debt',
          subtitle: '${summary.debtAccounts.length} balance(s)',
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              money.format(summary.totalDebt),
              style: AppTheme.tabularStyle(theme.textTheme.titleLarge).copyWith(
                fontWeight: FontWeight.bold,
                color: summary.totalDebt > 0 ? fin.negative : fin.positive,
              ),
            ),
          ),
        ),
        ShadcnCard(
          title: 'Weighted APR',
          subtitle:
              'Interest ~${money.format(summary.monthlyInterestCost)}/mo',
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '${summary.weightedApr.toStringAsFixed(2)}%',
              style: AppTheme.tabularStyle(theme.textTheme.titleLarge).copyWith(
                fontWeight: FontWeight.bold,
                color: summary.weightedApr >= 15
                    ? fin.negative
                    : theme.colorScheme.primary,
              ),
            ),
          ),
        ),
        ShadcnCard(
          title: 'Net Position',
          subtitle: summary.creditUtilizationPercent != null
              ? 'Card util ${summary.creditUtilizationPercent!.toStringAsFixed(0)}%'
              : 'Min pay ${money.format(summary.totalMinPayment)}/mo',
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '${netPositive ? '' : '-'}${money.format(summary.netPosition.abs())}',
              style: AppTheme.tabularStyle(theme.textTheme.titleLarge).copyWith(
                fontWeight: FontWeight.bold,
                color: netPositive ? fin.positive : fin.negative,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPayoffPlannerCard(
    ThemeData theme,
    AccountsDebtService service,
    DebtPayoffRecommendation rec,
    NumberFormat money,
    NumberFormat moneyCompact,
  ) {
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final plan = rec.activePlan;
    final minPlan = rec.minimumBaseline;
    final summary = rec.summary;
    final hasDebt = summary.totalDebt > 0;

    return ShadcnCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.route_outlined, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Payoff Recommendation',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              TextButton.icon(
                onPressed: () => _openIncomeGainSheet(),
                icon: const Icon(Icons.trending_up, size: 16),
                label: const Text('Add Income'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withAlpha(90),
              borderRadius: BorderRadius.circular(tokens.radiusControl),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  rec.headline,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  rec.rationale,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          if (rec.cashFlowWarning != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: fin.negativeContainer.withAlpha(180),
                borderRadius: BorderRadius.circular(tokens.radiusControl),
              ),
              child: Row(
                children: [
                  Icon(Icons.warning_amber_rounded,
                      size: 18, color: fin.onNegativeContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      rec.cashFlowWarning!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: fin.onNegativeContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (hasDebt) ...[
            const SizedBox(height: 14),
            Text(
              'Strategy',
              style: theme.textTheme.labelMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            AdaptiveSegmentedControl<PayoffStrategy>(
              values: const [
                PayoffStrategy.avalanche,
                PayoffStrategy.snowball,
                PayoffStrategy.cashFlowIndex,
              ],
              labels: {
                for (final s in const [
                  PayoffStrategy.avalanche,
                  PayoffStrategy.snowball,
                  PayoffStrategy.cashFlowIndex,
                ])
                  s: s.label,
              },
              selected: _strategy,
              onChanged: (s) => setState(() => _strategy = s),
            ),
            if (summary.hasIncomeOrGains) ...[
              const SizedBox(height: 12),
              AdaptiveSwitchTile(
                contentPadding: EdgeInsets.zero,
                title: 'Include Income & Gains in Payoff Prediction',
                subtitle: 'Recurring ${money.format(summary.recurringMonthlyIncome)}/mo'
                    '${summary.monthlyLivingExpenses > 0 ? ' - ${money.format(summary.monthlyLivingExpenses)}/mo exp' : ''}'
                    ' -> +${moneyCompact.format(rec.incomeExtraMonthlyUsed)}/mo toward debt',
                value: _includeIncomeAndGains,
                onChanged: (v) => setState(() => _includeIncomeAndGains = v),
              ),
              if (_includeIncomeAndGains && summary.oneTimeGainsTotal > 0)
                AdaptiveSwitchTile(
                  contentPadding: EdgeInsets.zero,
                  title:
                      'Apply one-time gains (${money.format(summary.oneTimeGainsTotal)})',
                  subtitle:
                      'Put stock/bonus/windfall gains straight toward top-priority debt',
                  value: _applyOneTimeGains,
                  onChanged: (v) => setState(() => _applyOneTimeGains = v),
                ),
              if (_includeIncomeAndGains && summary.recurringMonthlyIncome > 0) ...[
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      summary.monthlyLivingExpenses > 0
                          ? 'Surplus Allocation to Debt'
                          : 'Income Allocation to Debt',
                      style: theme.textTheme.labelMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      '${summary.effectiveDebtAllocationPercent.toStringAsFixed(0)}% (+${moneyCompact.format(summary.predictedMonthlyDebtPower)}/mo)',
                      style: AppTheme.tabularStyle(theme.textTheme.labelMedium)
                          .copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                Slider.adaptive(
                  value: summary.effectiveDebtAllocationPercent.clamp(0.0, 100.0),
                  min: 0,
                  max: 100,
                  divisions: 20,
                  label: '${summary.effectiveDebtAllocationPercent.toStringAsFixed(0)}%',
                  onChanged: (v) => service.setDebtAllocationPercent(v),
                ),
              ],
            ],
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Extra Manual Payment',
                  style: theme.textTheme.labelMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                Text(
                  '+${moneyCompact.format(_extraMonthly)}/mo',
                  style: AppTheme.tabularStyle(theme.textTheme.titleSmall)
                      .copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            Slider.adaptive(
              value: _extraMonthly.clamp(0.0, 2000.0),
              min: 0,
              max: 2000,
              divisions: 40,
              label: '+${moneyCompact.format(_extraMonthly)}/mo',
              onChanged: (v) => setState(() => _extraMonthly = v),
            ),
            if (rec.excessCashAboveBuffer > 0)
              AdaptiveSwitchTile(
                contentPadding: EdgeInsets.zero,
                title:
                    'Apply excess cash above ${moneyCompact.format(_emergencyBuffer)} buffer',
                subtitle:
                    'One-time ${money.format(rec.excessCashAboveBuffer)} toward priority debt',
                value: _useExcessCash,
                onChanged: (v) => setState(() => _useExcessCash = v),
              ),
            const Divider(height: 20),
            if (rec.incomeExtraMonthlyUsed > 0 ||
                rec.oneTimeGainsApplied > 0 ||
                rec.manualExtraMonthly > 0) ...[
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: fin.positiveContainer.withAlpha(180),
                  borderRadius: BorderRadius.circular(tokens.radiusControl),
                  border: Border.all(color: fin.positive.withAlpha(70)),
                ),
                child: Text(
                  'Minimums only: ${minPlan.hitMaxHorizon ? '50+ yrs' : '${minPlan.monthsToDebtFree} mo'} (${moneyCompact.format(minPlan.totalInterestPaid)} int)  ->  '
                  'Your plan: ${plan.hitMaxHorizon ? '50+ yrs' : '${plan.monthsToDebtFree} mo'} (${moneyCompact.format(plan.totalInterestPaid)} int)',
                  style: AppTheme.tabularStyle(theme.textTheme.labelMedium)
                      .copyWith(
                    color: fin.onPositiveContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            Row(
              children: [
                Expanded(
                  child: _miniPlanStat(
                    theme,
                    'Debt-Free In',
                    plan.hitMaxHorizon
                        ? '50+ yrs'
                        : '${plan.monthsToDebtFree} mo',
                  ),
                ),
                Expanded(
                  child: _miniPlanStat(
                    theme,
                    'Est. Payoff',
                    plan.estimatedPayoffDate != null
                        ? DateFormat.yMMM().format(plan.estimatedPayoffDate!)
                        : 'Increase pay',
                  ),
                ),
                Expanded(
                  child: _miniPlanStat(
                    theme,
                    'Total Interest',
                    money.format(plan.totalInterestPaid),
                  ),
                ),
                Expanded(
                  child: _miniPlanStat(
                    theme,
                    'Saved vs Min',
                    moneyCompact.format(plan.interestSavedVsMinimum),
                    highlightColor: fin.positive,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'Recommended Payoff Order',
              style: theme.textTheme.labelMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            ...plan.schedule.map((item) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest
                        .withAlpha(90),
                    borderRadius: BorderRadius.circular(tokens.radiusControl),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 13,
                        backgroundColor: item.priorityOrder == 1
                            ? theme.colorScheme.primary
                            : theme.colorScheme.secondaryContainer,
                        child: Text(
                          '${item.priorityOrder}',
                          style: AppTheme.tabularStyle(
                            theme.textTheme.labelSmall,
                          ).copyWith(
                            fontWeight: FontWeight.bold,
                            color: item.priorityOrder == 1
                                ? theme.colorScheme.onPrimary
                                : theme.colorScheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.account.displayLabel,
                              style: theme.textTheme.bodyMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            Text(
                              '${item.reason} • Min ${money.format(item.account.effectiveMinPayment)}/mo'
                              '${item.lumpSumApplied > 0 ? ' • Lump -${money.format(item.lumpSumApplied)}' : ''}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            money.format(item.account.balance),
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            item.paidOffMonth == null
                                ? '600+ mo'
                                : item.paidOffMonth == 0
                                    ? 'Paid now'
                                    : 'Mo ${item.paidOffMonth}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                )),
          ],
        ],
      ),
    );
  }

  Widget _miniPlanStat(
    ThemeData theme,
    String label,
    String value, {
    Color? highlightColor,
  }) {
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
        Text(
          value,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: highlightColor,
          ),
        ),
      ],
    );
  }

  Widget _buildFamilyBreakdownSection(
    ThemeData theme,
    HouseholdAccountsSummary summary,
    NumberFormat money,
  ) {
    return ShadcnCard(
      title: 'By Family Member',
      subtitle: 'Tap a person to filter balances & payoff plan',
      padding: const EdgeInsets.all(16),
      child: Column(
        children: summary.people.map((person) {
          return ListTile(
            contentPadding: EdgeInsets.zero,
            onTap: () => setState(() => _selectedOwner = person.ownerName),
            leading: CircleAvatar(
              child: Text(
                person.ownerName.trim().isNotEmpty
                    ? person.ownerName.trim()[0].toUpperCase()
                    : '?',
              ),
            ),
            title: Text(
              '${person.ownerName} (${person.ownerRelation})',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              'Cash ${money.format(person.cashBalance)} • '
              'Debt ${money.format(person.totalDebt)}'
              '${person.totalDebt > 0 ? ' • ${person.weightedApr.toStringAsFixed(1)}% APR' : ''}',
            ),
            trailing: const Icon(Icons.chevron_right),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildIncomeGainsSection({
    required ThemeData theme,
    required AccountsDebtService service,
    required HouseholdAccountsSummary summary,
    required NumberFormat money,
  }) {
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final entries = summary.incomeAndGains;
    return ShadcnCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.trending_up, size: 20, color: fin.positive),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Income & Gains (${entries.length})',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              TextButton.icon(
                onPressed: () => _openIncomeGainSheet(),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _tagChip(
                theme,
                'Recurring: ${money.format(summary.recurringMonthlyIncome)}/mo',
              ),
              if (summary.oneTimeGainsTotal > 0)
                _tagChip(
                  theme,
                  'One-time Gains: ${money.format(summary.oneTimeGainsTotal)}',
                ),
              ActionChip(
                avatar: const Icon(Icons.receipt_long_outlined, size: 15),
                label: Text(
                  summary.monthlyLivingExpenses > 0
                      ? 'Expenses: ${money.format(summary.monthlyLivingExpenses)}/mo'
                      : 'Set Monthly Expenses',
                ),
                visualDensity: VisualDensity.compact,
                onPressed: () => _editMonthlyExpenses(service),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (entries.isEmpty)
            Text(
              'Add salary, side income, dividends, or stock/crypto gains to predict how fast you can pay off debt.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else
            ...entries.map((entry) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(tokens.radiusCard),
                    border: Border.all(color: fin.hairlineBorder),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 18,
                        backgroundColor: fin.positiveContainer,
                        child: Icon(
                          entry.kind.isGain
                              ? Icons.trending_up
                              : Icons.payments_outlined,
                          size: 18,
                          color: fin.onPositiveContainer,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.displayLabel,
                              style: theme.textTheme.titleSmall
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            Text(
                              entry.isOneTime
                                  ? '${entry.kind.label} • One-time lump sum'
                                  : '${entry.kind.label} • ${entry.frequency.label} (${money.format(entry.monthlyEquivalent)}/mo)',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        money.format(entry.amount),
                        style: AppTheme.tabularStyle(theme.textTheme.titleSmall)
                            .copyWith(
                          fontWeight: FontWeight.bold,
                          color: fin.positive,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Edit income or gain',
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: () => _openIncomeGainSheet(existing: entry),
                      ),
                      IconButton(
                        tooltip: 'Delete income or gain',
                        icon: Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: theme.colorScheme.error,
                        ),
                        onPressed: () => service.deleteIncomeOrGain(entry.id),
                      ),
                    ],
                  ),
                )),
        ],
      ),
    );
  }

  Widget _buildAccountGroupSection({
    required ThemeData theme,
    required String title,
    required IconData icon,
    required List<FinancialAccount> accounts,
    required NumberFormat money,
    required String emptyHint,
  }) {
    return ShadcnCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                '$title (${accounts.length})',
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (accounts.isEmpty)
            Text(
              emptyHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else
            ...accounts.map((acct) => _buildAccountTile(theme, acct, money)),
        ],
      ),
    );
  }

  Widget _buildAccountTile(
    ThemeData theme,
    FinancialAccount acct,
    NumberFormat money,
  ) {
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final util = acct.utilizationPercent;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(tokens.radiusCard),
        border: Border.all(color: fin.hairlineBorder),
      ),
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
                      acct.displayLabel,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      '${acct.type.label} • Owner: ${acct.ownerName} (${acct.ownerRelation})',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                money.format(acct.balance),
                style: AppTheme.tabularStyle(theme.textTheme.titleMedium)
                    .copyWith(
                  fontWeight: FontWeight.bold,
                  color: acct.isDebt ? fin.negative : fin.positive,
                ),
              ),
            ],
          ),
          if (acct.isDebt) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _tagChip(
                  theme,
                  '${acct.aprPercent.toStringAsFixed(2)}% APR',
                  highlight: acct.aprPercent >= 18.0,
                ),
                _tagChip(
                  theme,
                  'Interest ~${money.format(acct.monthlyInterestCost)}/mo',
                ),
                _tagChip(
                  theme,
                  '${acct.usesEstimatedMinPayment ? 'Est. ' : ''}Min ${money.format(acct.effectiveMinPayment)}/mo',
                ),
                if (util != null)
                  _tagChip(
                    theme,
                    'Util ${util.toStringAsFixed(0)}% of ${money.format(acct.creditLimit)}',
                    highlight: util >= 30.0,
                  ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: () => _quickUpdateBalance(acct),
                icon: const Icon(Icons.sync_alt, size: 16),
                label: const Text('Update Balance'),
              ),
              TextButton.icon(
                onPressed: () => _openAccountSheet(existing: acct),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Edit'),
              ),
              IconButton(
                icon: Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: theme.colorScheme.error,
                ),
                tooltip: 'Delete account',
                onPressed: () async {
                  await ref
                      .read(accountsDebtServiceProvider)
                      .deleteAccount(acct.id);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tagChip(ThemeData theme, String text, {bool highlight = false}) {
    final tokens = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: highlight
            ? theme.colorScheme.errorContainer.withAlpha(140)
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(tokens.radiusSm),
      ),
      child: Text(
        text,
        style: AppTheme.tabularStyle(theme.textTheme.labelSmall).copyWith(
          fontWeight: FontWeight.w600,
          color: highlight ? theme.colorScheme.onErrorContainer : null,
        ),
      ),
    );
  }
}

class _AccountEditorSheet extends StatefulWidget {
  final AccountsDebtService service;
  final FinancialAccount? existing;
  final String defaultOwner;
  final String currencySymbol;

  const _AccountEditorSheet({
    required this.service,
    this.existing,
    required this.defaultOwner,
    required this.currencySymbol,
  });

  @override
  State<_AccountEditorSheet> createState() => _AccountEditorSheetState();
}

class _AccountEditorSheetState extends State<_AccountEditorSheet> {
  late FinancialAccountType _type;
  late String _relation;
  late final TextEditingController _ownerCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _balanceCtrl;
  late final TextEditingController _aprCtrl;
  late final TextEditingController _minPayCtrl;
  late final TextEditingController _limitCtrl;
  String? _error;

  static const _relations = [
    'Self',
    'Spouse',
    'Parent',
    'Child',
    'Sibling',
    'Family',
    'Other',
  ];

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _type = e?.type ?? FinancialAccountType.checking;
    _relation = e?.ownerRelation ??
        (widget.defaultOwner.toLowerCase() == 'me' ? 'Self' : 'Family');
    _ownerCtrl = TextEditingController(text: e?.ownerName ?? widget.defaultOwner);
    _nameCtrl = TextEditingController(text: e?.accountName ?? '');
    _balanceCtrl = TextEditingController(
      text: e != null ? e.balance.toStringAsFixed(2) : '',
    );
    _aprCtrl = TextEditingController(
      text: e != null && e.aprPercent > 0 ? e.aprPercent.toStringAsFixed(2) : '',
    );
    _minPayCtrl = TextEditingController(
      text: e?.minMonthlyPayment != null && e!.minMonthlyPayment! > 0
          ? e.minMonthlyPayment!.toStringAsFixed(2)
          : '',
    );
    _limitCtrl = TextEditingController(
      text: e?.creditLimit != null && e!.creditLimit! > 0
          ? e.creditLimit!.toStringAsFixed(2)
          : '',
    );
  }

  @override
  void dispose() {
    _ownerCtrl.dispose();
    _nameCtrl.dispose();
    _balanceCtrl.dispose();
    _aprCtrl.dispose();
    _minPayCtrl.dispose();
    _limitCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final owner = _ownerCtrl.text.trim();
    final name = _nameCtrl.text.trim();
    final balance =
        double.tryParse(_balanceCtrl.text.trim().replaceAll(',', ''));
    final apr = double.tryParse(_aprCtrl.text.trim().replaceAll(',', '')) ?? 0.0;
    final minPay =
        double.tryParse(_minPayCtrl.text.trim().replaceAll(',', ''));
    final limit = double.tryParse(_limitCtrl.text.trim().replaceAll(',', ''));

    if (name.isEmpty) {
      setState(() => _error = 'Please enter an account or card name.');
      return;
    }
    if (balance == null || balance < 0) {
      setState(() => _error = 'Please enter a valid balance (>= 0).');
      return;
    }

    await widget.service.upsertAccount(
      id: widget.existing?.id,
      ownerName: owner.isEmpty ? 'Me' : owner,
      ownerRelation: _relation,
      accountName: name,
      type: _type,
      balance: balance,
      aprPercent: _type.isDebt ? apr : 0.0,
      minMonthlyPayment: _type.isDebt ? minPay : null,
      creditLimit: _type.isDebt ? limit : null,
    );
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final existingOwners = {
      'Me',
      'Spouse',
      'Mom',
      ...widget.service.getOwners(),
    }.toList();

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.existing == null
                  ? 'Add Bank Account or Debt'
                  : 'Edit Account / Debt',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<FinancialAccountType>(
              initialValue: _type,
              decoration: const InputDecoration(
                labelText: 'Account Type',
                border: OutlineInputBorder(),
              ),
              items: FinancialAccountType.values
                  .map((t) => DropdownMenuItem(
                        value: t,
                        child: Text(
                            '${t.label} (${t.isDebt ? 'Debt / Liability' : 'Cash / Asset'})'),
                      ))
                  .toList(),
              onChanged: (val) {
                if (val != null) setState(() => _type = val);
              },
            ),
            const SizedBox(height: 12),
            Text(
              'Owner / Family Member',
              style: theme.textTheme.labelMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: existingOwners
                  .map((o) => ActionChip(
                        label: Text(o),
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          setState(() {
                            _ownerCtrl.text = o;
                            if (o.toLowerCase() == 'me') {
                              _relation = 'Self';
                            } else if (o.toLowerCase() == 'mom' ||
                                o.toLowerCase() == 'dad') {
                              _relation = 'Parent';
                            } else if (o.toLowerCase() == 'spouse') {
                              _relation = 'Spouse';
                            } else {
                              _relation = 'Family';
                            }
                          });
                        },
                      ))
                  .toList(),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _ownerCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Person Name',
                      hintText: 'e.g. Me, Sarah, Mom',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    initialValue: _relations.contains(_relation)
                        ? _relation
                        : _relations.last,
                    decoration: const InputDecoration(
                      labelText: 'Relation',
                      border: OutlineInputBorder(),
                    ),
                    items: _relations
                        .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _relation = v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Account / Card Name',
                hintText: _type.isDebt
                    ? 'e.g. Chase Sapphire, Auto Loan'
                    : 'e.g. Chase Checking, High-Yield Savings',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _balanceCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: _type.isDebt ? 'Current Debt Balance' : 'Balance',
                prefixText: '${widget.currencySymbol} ',
                border: const OutlineInputBorder(),
              ),
            ),
            if (_type.isDebt) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _aprCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'APR %',
                        hintText: 'e.g. 24.99',
                        suffixText: '%',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _minPayCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Min Payment (opt)',
                        prefixText: '${widget.currencySymbol} ',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _limitCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Credit Limit (optional)',
                  prefixText: '${widget.currencySymbol} ',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            AdaptiveButton(
              onPressed: _save,
              label: 'Save Account',
              expanded: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickBalanceDialog extends StatefulWidget {
  final FinancialAccount account;
  final String currencySymbol;

  const _QuickBalanceDialog({
    required this.account,
    required this.currencySymbol,
  });

  @override
  State<_QuickBalanceDialog> createState() => _QuickBalanceDialogState();
}

class _QuickBalanceDialogState extends State<_QuickBalanceDialog> {
  late final TextEditingController _balCtrl;
  late final TextEditingController _aprCtrl;

  @override
  void initState() {
    super.initState();
    _balCtrl =
        TextEditingController(text: widget.account.balance.toStringAsFixed(2));
    _aprCtrl = TextEditingController(
        text: widget.account.aprPercent.toStringAsFixed(2));
  }

  @override
  void dispose() {
    _balCtrl.dispose();
    _aprCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Update ${widget.account.displayLabel}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _balCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Balance',
              prefixText: '${widget.currencySymbol} ',
              border: const OutlineInputBorder(),
            ),
          ),
          if (widget.account.isDebt) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _aprCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'APR %',
                suffixText: '%',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
          FilledButton(
            onPressed: () {
              final b = double.tryParse(_balCtrl.text.trim().replaceAll(',', '')) ??
                  widget.account.balance;
              final a = double.tryParse(_aprCtrl.text.trim().replaceAll(',', '')) ??
                  widget.account.aprPercent;
              Navigator.pop(context, (balance: b, apr: a));
            },
            child: const Text('Save'),
          ),
        ],
      );
    }
  }

class _IncomeGainEditorSheet extends StatefulWidget {
  final AccountsDebtService service;
  final IncomeOrGainEntry? existing;
  final String defaultOwner;
  final String currencySymbol;

  const _IncomeGainEditorSheet({
    required this.service,
    this.existing,
    required this.defaultOwner,
    required this.currencySymbol,
  });

  @override
  State<_IncomeGainEditorSheet> createState() => _IncomeGainEditorSheetState();
}

class _IncomeGainEditorSheetState extends State<_IncomeGainEditorSheet> {
  late IncomeSourceKind _kind;
  late IncomeFrequency _frequency;
  late final TextEditingController _ownerCtrl;
  late final TextEditingController _sourceCtrl;
  late final TextEditingController _amountCtrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _kind = e?.kind ?? IncomeSourceKind.salary;
    _frequency = e?.frequency ?? IncomeFrequency.monthly;
    _ownerCtrl = TextEditingController(text: e?.ownerName ?? widget.defaultOwner);
    _sourceCtrl = TextEditingController(text: e?.sourceName ?? '');
    _amountCtrl = TextEditingController(
      text: e != null ? e.amount.toStringAsFixed(2) : '',
    );
  }

  @override
  void dispose() {
    _ownerCtrl.dispose();
    _sourceCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final owner = _ownerCtrl.text.trim();
    final source = _sourceCtrl.text.trim();
    final amount =
        double.tryParse(_amountCtrl.text.trim().replaceAll(',', ''));

    if (amount == null || amount <= 0) {
      setState(() => _error = 'Please enter a positive amount.');
      return;
    }

    await widget.service.upsertIncomeOrGain(
      id: widget.existing?.id,
      ownerName: owner.isEmpty ? 'Me' : owner,
      sourceName: source.isEmpty ? _kind.label : source,
      kind: _kind,
      amount: amount,
      frequency: _frequency,
    );
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.existing == null
                  ? 'Add Income or Gain'
                  : 'Edit Income / Gain',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<IncomeSourceKind>(
              initialValue: _kind,
              decoration: const InputDecoration(
                labelText: 'Income / Gain Type',
                border: OutlineInputBorder(),
              ),
              items: IncomeSourceKind.values
                  .map((k) => DropdownMenuItem(
                        value: k,
                        child: Text(k.label),
                      ))
                  .toList(),
              onChanged: (val) {
                if (val == null) return;
                setState(() {
                  _kind = val;
                  if (widget.existing == null) {
                    _frequency = (val == IncomeSourceKind.capitalGain ||
                            val == IncomeSourceKind.bonus)
                        ? IncomeFrequency.oneTime
                        : IncomeFrequency.monthly;
                  }
                });
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<IncomeFrequency>(
              initialValue: _frequency,
              decoration: const InputDecoration(
                labelText: 'Frequency',
                border: OutlineInputBorder(),
              ),
              items: IncomeFrequency.values
                  .map((f) => DropdownMenuItem(
                        value: f,
                        child: Text(f.label),
                      ))
                  .toList(),
              onChanged: (val) {
                if (val != null) setState(() => _frequency = val);
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ownerCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Person Name',
                hintText: 'e.g. Me, Sarah',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _sourceCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Source Name',
                hintText: _kind.isGain
                    ? 'e.g. Stock Sale Gain, Dividend'
                    : 'e.g. Primary Paycheck, Side Gig',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: _frequency == IncomeFrequency.oneTime
                    ? 'Gain Amount'
                    : 'Amount (${_frequency.label})',
                prefixText: '${widget.currencySymbol} ',
                border: const OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            AdaptiveButton(
              onPressed: _save,
              label: 'Save Income / Gain',
              expanded: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthlyExpensesDialog extends StatefulWidget {
  final double initialExpenses;
  final String currencySymbol;

  const _MonthlyExpensesDialog({
    required this.initialExpenses,
    required this.currencySymbol,
  });

  @override
  State<_MonthlyExpensesDialog> createState() => _MonthlyExpensesDialogState();
}

class _MonthlyExpensesDialogState extends State<_MonthlyExpensesDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: widget.initialExpenses > 0
          ? widget.initialExpenses.toStringAsFixed(2)
          : '',
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Monthly Living Expenses'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Enter rent, groceries, bills, and regular spending (excluding debt payments) to calculate your exact net monthly surplus for debt payoff.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Monthly Expenses',
              prefixText: '${widget.currencySymbol} ',
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final parsed =
                double.tryParse(_ctrl.text.trim().replaceAll(',', '')) ?? 0.0;
            Navigator.pop(context, parsed < 0 ? 0.0 : parsed);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _SavingsGoalEditorSheet extends StatefulWidget {
  final AccountsDebtService service;
  final SavingsGoal? existing;
  final String currencySymbol;

  const _SavingsGoalEditorSheet({
    required this.service,
    required this.currencySymbol,
    this.existing,
  });

  @override
  State<_SavingsGoalEditorSheet> createState() =>
      _SavingsGoalEditorSheetState();
}

class _SavingsGoalEditorSheetState extends State<_SavingsGoalEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _targetCtrl;
  late final TextEditingController _savedCtrl;
  late final TextEditingController _monthlyCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _targetCtrl = TextEditingController(
      text: widget.existing != null
          ? widget.existing!.targetAmount.toStringAsFixed(0)
          : '',
    );
    _savedCtrl = TextEditingController(
      text: widget.existing != null
          ? widget.existing!.currentAmount.toStringAsFixed(0)
          : '0',
    );
    _monthlyCtrl = TextEditingController(
      text: (widget.existing?.monthlyContribution ?? 0) > 0
          ? widget.existing!.monthlyContribution.toStringAsFixed(0)
          : '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _targetCtrl.dispose();
    _savedCtrl.dispose();
    _monthlyCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    setState(() => _saving = true);
    try {
      final target = double.tryParse(
              _targetCtrl.text.replaceAll(RegExp(r'[^0-9.]'), '')) ??
          0.0;
      final saved = double.tryParse(
              _savedCtrl.text.replaceAll(RegExp(r'[^0-9.]'), '')) ??
          0.0;
      final monthly = double.tryParse(
              _monthlyCtrl.text.replaceAll(RegExp(r'[^0-9.]'), '')) ??
          0.0;
      await widget.service.upsertSavingsGoal(
        id: widget.existing?.id,
        name: _nameCtrl.text.trim(),
        targetAmount: target,
        currentAmount: saved,
        monthlyContribution: monthly,
      );
      if (mounted) Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.existing == null ? 'Add Savings Goal' : 'Edit Savings Goal',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Goal Name (e.g., Emergency Fund)',
                  border: OutlineInputBorder(),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Enter goal name' : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _targetCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Target Amount',
                  prefixText: '${widget.currencySymbol} ',
                  border: const OutlineInputBorder(),
                ),
                validator: (v) {
                  final parsed = double.tryParse(
                    (v ?? '').replaceAll(RegExp(r'[^0-9.]'), ''),
                  );
                  if (parsed == null || parsed <= 0) {
                    return 'Enter positive target amount';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _savedCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Saved So Far',
                        prefixText: '${widget.currencySymbol} ',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _monthlyCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Monthly Save (opt)',
                        prefixText: '${widget.currencySymbol} ',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              AdaptiveButton(
                onPressed: _saving ? null : _save,
                label: 'Save Goal',
                isLoading: _saving,
                expanded: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GoalContributeDialog extends StatefulWidget {
  final SavingsGoal goal;
  final String currencySymbol;

  const _GoalContributeDialog({
    required this.goal,
    required this.currencySymbol,
  });

  @override
  State<_GoalContributeDialog> createState() => _GoalContributeDialogState();
}

class _GoalContributeDialogState extends State<_GoalContributeDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Contribute to ${widget.goal.name}'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: 'Amount to add',
          prefixText: '${widget.currencySymbol} ',
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final parsed =
                double.tryParse(_ctrl.text.trim().replaceAll(',', '')) ?? 0.0;
            Navigator.pop(context, parsed);
          },
          child: const Text('Add'),
        ),
      ],
    );
  }
}

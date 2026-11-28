import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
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
  final double _emergencyBuffer = 1000.0;

  @override
  void initState() {
    super.initState();
    _selectedOwner = widget.initialOwnerFilter;
  }

  Future<void> _openAccountSheet({FinancialAccount? existing}) async {
    final service = ref.read(accountsDebtServiceProvider);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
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

  Future<void> _quickUpdateBalance(FinancialAccount account) async {
    final symbol =
        CurrencyInfo.getSymbol(ref.read(appStateProvider).currencyCode);
    final result = await showDialog<({double balance, double apr})>(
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
    );
    final summary = rec.summary;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Accounts, Family & Debt'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_circle_outline),
            tooltip: 'Add account or debt',
            onPressed: () => _openAccountSheet(),
          ),
        ],
      ),
      body: summary.accounts.isEmpty && owners.isEmpty
          ? _buildEmptyState(theme)
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              children: [
                if (owners.isNotEmpty) _buildOwnerFilterRow(owners),
                const SizedBox(height: 12),
                _buildKpiSummary(theme, summary, money),
                const SizedBox(height: 16),
                _buildPayoffPlannerCard(theme, rec, money, moneyCompact),
                if (_selectedOwner == null && summary.people.length > 1) ...[
                  const SizedBox(height: 16),
                  _buildFamilyBreakdownSection(theme, summary, money),
                ],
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
      floatingActionButton: FloatingActionButton.extended(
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
            FilledButton.icon(
              onPressed: () => _openAccountSheet(),
              icon: const Icon(Icons.add),
              label: const Text('Add First Account or Debt'),
            ),
          ],
        ),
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
                    style: const TextStyle(fontSize: 11),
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
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: Colors.green.shade700,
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
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: summary.totalDebt > 0
                    ? theme.colorScheme.error
                    : Colors.green.shade700,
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
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: summary.weightedApr >= 15
                    ? theme.colorScheme.error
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
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: netPositive
                    ? Colors.green.shade700
                    : theme.colorScheme.error,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPayoffPlannerCard(
    ThemeData theme,
    DebtPayoffRecommendation rec,
    NumberFormat money,
    NumberFormat moneyCompact,
  ) {
    final plan = rec.activePlan;
    final hasDebt = rec.summary.totalDebt > 0;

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
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withAlpha(90),
              borderRadius: BorderRadius.circular(14),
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
          if (hasDebt) ...[
            const SizedBox(height: 14),
            Text(
              'Strategy',
              style: theme.textTheme.labelMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                PayoffStrategy.avalanche,
                PayoffStrategy.snowball,
                PayoffStrategy.cashFlowIndex,
              ]
                  .map((s) => ChoiceChip(
                        label: Text(s.label),
                        selected: _strategy == s,
                        onSelected: (_) => setState(() => _strategy = s),
                      ))
                  .toList(),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Extra Monthly Payment',
                  style: theme.textTheme.labelMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                Text(
                  '+${moneyCompact.format(_extraMonthly)}/mo',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            Slider(
              value: _extraMonthly.clamp(0.0, 2000.0),
              min: 0,
              max: 2000,
              divisions: 40,
              label: '+${moneyCompact.format(_extraMonthly)}/mo',
              onChanged: (v) => setState(() => _extraMonthly = v),
            ),
            if (rec.excessCashAboveBuffer > 0)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  'Apply excess cash above ${moneyCompact.format(_emergencyBuffer)} buffer',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'One-time ${money.format(rec.excessCashAboveBuffer)} toward priority debt',
                  style: theme.textTheme.bodySmall,
                ),
                value: _useExcessCash,
                onChanged: (v) => setState(() => _useExcessCash = v),
              ),
            const Divider(height: 20),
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
                    highlightColor: Colors.green.shade700,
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
                    borderRadius: BorderRadius.circular(12),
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
                          style: TextStyle(
                            fontSize: 12,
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
    final util = acct.utilizationPercent;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withAlpha(64),
        ),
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
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: acct.isDebt
                      ? theme.colorScheme.error
                      : Colors.green.shade700,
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: highlight
            ? theme.colorScheme.errorContainer.withAlpha(140)
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(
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
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _save,
                child: const Text('Save Account'),
              ),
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

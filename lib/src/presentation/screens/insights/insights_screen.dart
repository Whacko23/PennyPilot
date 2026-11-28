import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:go_router/go_router.dart';
import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/data/models/category_model.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/screens/transactions/receipt_scan_screen.dart';
import 'package:pennypilot/src/services/accounts_debt_service.dart';
import 'package:pennypilot/src/services/currency_api_service.dart';

class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final transactionsAsync = ref.watch(transactionsProvider);
    final categoriesAsync = ref.watch(categoriesProvider);
    final appCurrency = ref.watch(appStateProvider).currencyCode;
    final currencySymbol = CurrencyInfo.getSymbol(appCurrency);
    final currencyService = ref.watch(currencyApiServiceProvider);
    final accountsService = ref.watch(accountsDebtServiceProvider);

    final currencyFormat = NumberFormat.currency(
      symbol: currencySymbol,
      decimalDigits: 2,
    );

    return Scaffold(
      body: transactionsAsync.when(
        data: (transactions) => categoriesAsync.when(
          data: (categories) => _buildInsights(
            context,
            transactions,
            categories,
            currencyFormat,
            appCurrency,
            currencyService,
            accountsService,
          ),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, s) => Center(
              child: Text(AppLocalizations.of(context)!
                  .errorLoadingCategories(e.toString()))),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, s) => Center(
            child: Text(AppLocalizations.of(context)!
                .errorLoadingTransactions(e.toString()))),
      ),
    );
  }

  Widget _buildInsights(
    BuildContext context,
    List<TransactionModel> transactions,
    List<CategoryModel> categories,
    NumberFormat currencyFormat,
    String baseCurrency,
    CurrencyApiService currencyService,
    AccountsDebtService accountsService,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final accountsSummary = accountsService.summarize();
    if (transactions.isEmpty) {
      return CustomScrollView(
        slivers: [
          SliverAppBar.large(
            title: Text(l10n.spendingInsights),
          ),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer.withAlpha(51),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.analytics_outlined,
                        size: 48, color: Theme.of(context).colorScheme.primary),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    l10n.notEnoughDataForInsights,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Scan a receipt or add transactions to see local spending insights.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const ReceiptScanScreen(),
                        ),
                      );
                    },
                    icon: const Icon(Icons.document_scanner),
                    label: Text(l10n.scanReceipt),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    // Calculate expenditure stats (expenses only so income & transfers do not inflate spend)
    final expenseTransactions = transactions
        .where((t) => t.kind == TransactionKind.expense)
        .toList();
    final incomeTransactions = transactions
        .where((t) => t.kind == TransactionKind.income)
        .toList();
    double toBase(TransactionModel t) => currencyService.convertToTarget(
          t.amount,
          fromCurrency: t.currency,
          toCurrency: baseCurrency,
        );
    final totalSpent =
        expenseTransactions.fold<double>(0, (sum, t) => sum + toBase(t));
    final totalIncome =
        incomeTransactions.fold<double>(0, (sum, t) => sum + toBase(t));
    final categoryTotals = <int, double>{};
    final merchantTotals = <String, double>{};

    for (final t in expenseTransactions) {
      final converted = toBase(t);
      if (t.categoryId != null) {
        categoryTotals[t.categoryId!] =
            (categoryTotals[t.categoryId!] ?? 0) + converted;
      }
      merchantTotals[t.merchantName] =
          (merchantTotals[t.merchantName] ?? 0) + converted;
    }

    // Sort merchants by spending
    final topMerchants = merchantTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    // Get time-based series (last 6 months)
    final monthlyData = _getMonthlyData(
      expenseTransactions,
      baseCurrency,
      currencyService,
    );
    final cashFlowData = _getCashFlowData(
      transactions,
      baseCurrency,
      currencyService,
    );

    return CustomScrollView(
      slivers: [
        SliverAppBar.large(
          title: Text(l10n.spendingInsights),
          actions: [
            IconButton(
              icon: const Icon(Icons.receipt_long_outlined),
              tooltip: l10n.transactions,
              onPressed: () => context.go('/transactions'),
            ),
            IconButton(
              icon: const Icon(Icons.settings_outlined),
              tooltip: l10n.settings,
              onPressed: () => context.push('/settings'),
            ),
          ],
        ),
        SliverPadding(
          padding: const EdgeInsets.all(16),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              _buildSummaryRow(
                  context, totalSpent, expenseTransactions, currencyFormat),
              const SizedBox(height: 16),
              _buildCashFlowSummaryCard(
                context,
                totalIncome,
                totalSpent,
                accountsSummary,
                currencyFormat,
              ),
              const SizedBox(height: 28),
              _sectionHeader(context, '6-Month Income vs Expenses'),
              const SizedBox(height: 12),
              _buildCashFlowChart(context, cashFlowData),
              const SizedBox(height: 32),
              _sectionHeader(context, l10n.spendingByCategory),
              const SizedBox(height: 12),
              _buildCategoryChart(
                  context, categoryTotals, categories, totalSpent),
              const SizedBox(height: 32),
              _sectionHeader(context, l10n.monthlyTrend),
              const SizedBox(height: 12),
              _buildMonthlyChart(context, monthlyData, currencyFormat),
              const SizedBox(height: 32),
              _sectionHeader(context, l10n.topMerchants),
              const SizedBox(height: 12),
              _buildTopMerchantsList(
                  context, topMerchants.take(5).toList(), currencyFormat),
              const SizedBox(height: 48),
            ]),
          ),
        ),
      ],
    );
  }

  Widget _sectionHeader(BuildContext context, String title) {
    return Text(
      title,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
    );
  }

  Widget _buildSummaryRow(BuildContext context, double total,
      List<TransactionModel> transactions, NumberFormat format) {
    final l10n = AppLocalizations.of(context)!;
    final avgPerDay = transactions.isEmpty
        ? 0.0
        : total /
            (DateTime.now().difference(transactions.last.date).inDays.abs() +
                1);
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(28),
        border:
            Border.all(color: theme.colorScheme.outlineVariant.withAlpha(51)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.totalVolume.toUpperCase(),
                    style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(
                  format.format(total),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
          Container(
              height: 40,
              width: 1,
              color: theme.colorScheme.outlineVariant.withAlpha(51)),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.avgPerDay.toUpperCase(),
                      style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text(
                    format.format(avgPerDay),
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryChart(BuildContext context, Map<int, double> totals,
      List<CategoryModel> categories, double grandTotal) {
    final theme = Theme.of(context);

    final sections = totals.entries.map((e) {
      final l10n = AppLocalizations.of(context)!;
      final cat = categories.firstWhere((c) => c.id == e.key,
          orElse: () => CategoryModel()
            ..name = l10n.other
            ..color = '#888888');
      final percentage = (e.value / grandTotal) * 100;

      return PieChartSectionData(
        color: _parseColor(cat.color),
        value: e.value,
        title: '${percentage.toStringAsFixed(0)}%',
        radius: 60,
        titleStyle: theme.textTheme.labelSmall
            ?.copyWith(color: Colors.white, fontWeight: FontWeight.bold),
      );
    }).toList();

    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant.withAlpha(51)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            SizedBox(
              height: 200,
              child: PieChart(
                PieChartData(
                  sections: sections,
                  centerSpaceRadius: 50,
                  sectionsSpace: 4,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: totals.entries.map((e) {
                final l10n = AppLocalizations.of(context)!;
                final cat = categories.firstWhere((c) => c.id == e.key,
                    orElse: () => CategoryModel()
                      ..name = l10n.other
                      ..color = '#888888');
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                            color: _parseColor(cat.color),
                            shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Text(cat.name, style: theme.textTheme.bodySmall),
                  ],
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMonthlyChart(
      BuildContext context, List<_MonthData> data, NumberFormat format) {
    final theme = Theme.of(context);

    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant.withAlpha(51)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 32, 24, 16),
        child: SizedBox(
          height: 200,
          child: BarChart(
            BarChartData(
              alignment: BarChartAlignment.spaceAround,
              maxY: data.isEmpty
                  ? 100
                  : data.map((d) => d.total).reduce((a, b) => a > b ? a : b) *
                      1.2,
              barGroups: data.asMap().entries.map((e) {
                return BarChartGroupData(
                  x: e.key,
                  barRods: [
                    BarChartRodData(
                      toY: e.value.total,
                      color: theme.colorScheme.primary,
                      width: 14,
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(4)),
                    ),
                  ],
                );
              }).toList(),
              titlesData: FlTitlesData(
                show: true,
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    getTitlesWidget: (value, meta) {
                      if (value.toInt() >= 0 && value.toInt() < data.length) {
                        return Padding(
                          padding: const EdgeInsets.only(top: 8.0),
                          child: Text(data[value.toInt()].label,
                              style: theme.textTheme.labelSmall),
                        );
                      }
                      return const Text('');
                    },
                  ),
                ),
                leftTitles:
                    const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                rightTitles:
                    const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                topTitles:
                    const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              ),
              borderData: FlBorderData(show: false),
              gridData: const FlGridData(show: false),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopMerchantsList(BuildContext context,
      List<MapEntry<String, double>> topMerchants, NumberFormat format) {
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant.withAlpha(51)),
      ),
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 8),
        physics: const NeverScrollableScrollPhysics(),
        itemCount: topMerchants.length,
        separatorBuilder: (context, index) => Divider(
            indent: 72,
            endIndent: 16,
            height: 1,
            color: Theme.of(context).colorScheme.outlineVariant.withAlpha(51)),
        itemBuilder: (context, index) {
          final entry = topMerchants[index];
          return ListTile(
            leading: CircleAvatar(
              backgroundColor:
                  Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Text(
                entry.key.trim().isNotEmpty
                    ? entry.key.trim()[0].toUpperCase()
                    : '?',
              ),
            ),
            title:
                Text(entry.key, style: Theme.of(context).textTheme.titleSmall),
            trailing: Text(format.format(entry.value),
                style: const TextStyle(fontWeight: FontWeight.bold)),
          );
        },
      ),
    );
  }

  List<_MonthData> _getMonthlyData(
    List<TransactionModel> transactions,
    String baseCurrency,
    CurrencyApiService currencyService,
  ) {
    final data = <String, double>{};
    final now = DateTime.now();

    for (int i = 5; i >= 0; i--) {
      final date = DateTime(now.year, now.month - i, 1);
      final key = DateFormat('MMM').format(date);
      data[key] = 0;
    }

    for (final t in transactions) {
      final key = DateFormat('MMM').format(t.date);
      if (data.containsKey(key)) {
        data[key] = (data[key] ?? 0) +
            currencyService.convertToTarget(
              t.amount,
              fromCurrency: t.currency,
              toCurrency: baseCurrency,
            );
      }
    }

    return data.entries.map((e) => _MonthData(e.key, e.value)).toList();
  }

  List<_CashFlowMonth> _getCashFlowData(
    List<TransactionModel> transactions,
    String baseCurrency,
    CurrencyApiService currencyService,
  ) {
    final months = <String, ({double income, double expense})>{};
    final now = DateTime.now();

    for (int i = 5; i >= 0; i--) {
      final date = DateTime(now.year, now.month - i, 1);
      final key = DateFormat('MMM yy').format(date);
      months[key] = (income: 0.0, expense: 0.0);
    }

    for (final t in transactions) {
      if (t.kind == TransactionKind.transfer) continue;
      final key = DateFormat('MMM yy').format(t.date);
      final cur = months[key];
      if (cur == null) continue;
      final amt = currencyService.convertToTarget(
        t.amount,
        fromCurrency: t.currency,
        toCurrency: baseCurrency,
      );
      if (t.kind == TransactionKind.income) {
        months[key] = (income: cur.income + amt, expense: cur.expense);
      } else {
        months[key] = (income: cur.income, expense: cur.expense + amt);
      }
    }

    return months.entries
        .map(
          (e) => _CashFlowMonth(
            label: e.key.split(' ').first,
            income: e.value.income,
            expense: e.value.expense,
          ),
        )
        .toList();
  }

  Widget _buildCashFlowSummaryCard(
    BuildContext context,
    double totalIncome,
    double totalSpent,
    HouseholdAccountsSummary accountsSummary,
    NumberFormat format,
  ) {
    final theme = Theme.of(context);
    final netCashFlow = totalIncome - totalSpent;
    final savingsRate =
        totalIncome > 0 ? ((netCashFlow / totalIncome) * 100.0) : null;
    final netWorth = accountsSummary.netPosition;

    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: theme.colorScheme.outlineVariant.withAlpha(51)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Wrap(
          spacing: 18,
          runSpacing: 12,
          children: [
            _flowMetric(
              theme,
              'Recorded Income',
              format.format(totalIncome),
              Colors.green.shade700,
            ),
            _flowMetric(
              theme,
              'Net Cash Flow',
              '${netCashFlow >= 0 ? '+' : '-'}${format.format(netCashFlow.abs())}',
              netCashFlow >= 0
                  ? Colors.green.shade700
                  : theme.colorScheme.error,
            ),
            if (savingsRate != null)
              _flowMetric(
                theme,
                'Savings Rate',
                '${savingsRate.toStringAsFixed(1)}%',
                savingsRate >= 0
                    ? theme.colorScheme.primary
                    : theme.colorScheme.error,
              ),
            if (accountsSummary.accounts.isNotEmpty)
              _flowMetric(
                theme,
                'Tracked Net Worth',
                '${netWorth >= 0 ? '' : '-'}${format.format(netWorth.abs())}',
                netWorth >= 0
                    ? Colors.green.shade700
                    : theme.colorScheme.error,
              ),
          ],
        ),
      ),
    );
  }

  Widget _flowMetric(
    ThemeData theme,
    String label,
    String value,
    Color color,
  ) {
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
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildCashFlowChart(
    BuildContext context,
    List<_CashFlowMonth> data,
  ) {
    final theme = Theme.of(context);
    var maxY = 100.0;
    for (final m in data) {
      if (m.income > maxY) maxY = m.income;
      if (m.expense > maxY) maxY = m.expense;
    }

    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: theme.colorScheme.outlineVariant.withAlpha(51)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 20, 14),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Icon(Icons.circle, size: 10, color: Colors.green.shade600),
                const SizedBox(width: 4),
                Text('Income', style: theme.textTheme.labelSmall),
                const SizedBox(width: 14),
                Icon(Icons.circle, size: 10, color: theme.colorScheme.error),
                const SizedBox(width: 4),
                Text('Expenses', style: theme.textTheme.labelSmall),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 180,
              child: BarChart(
                BarChartData(
                  alignment: BarChartAlignment.spaceAround,
                  maxY: maxY * 1.2,
                  barGroups: data.asMap().entries.map((entry) {
                    return BarChartGroupData(
                      x: entry.key,
                      barRods: [
                        BarChartRodData(
                          toY: entry.value.income,
                          color: Colors.green.shade600,
                          width: 10,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(3),
                          ),
                        ),
                        BarChartRodData(
                          toY: entry.value.expense,
                          color: theme.colorScheme.error,
                          width: 10,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(3),
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                  titlesData: FlTitlesData(
                    show: true,
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        getTitlesWidget: (value, meta) {
                          final i = value.toInt();
                          if (i >= 0 && i < data.length) {
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                data[i].label,
                                style: theme.textTheme.labelSmall,
                              ),
                            );
                          }
                          return const Text('');
                        },
                      ),
                    ),
                    leftTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  gridData: const FlGridData(show: false),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _parseColor(String? colorStr) {
    if (colorStr == null || !colorStr.startsWith('#')) return Colors.grey;
    try {
      return Color(int.parse(colorStr.substring(1), radix: 16) + 0xFF000000);
    } catch (e) {
      return Colors.grey;
    }
  }
}

class _MonthData {
  final String label;
  final double total;
  _MonthData(this.label, this.total);
}

class _CashFlowMonth {
  final String label;
  final double income;
  final double expense;

  const _CashFlowMonth({
    required this.label,
    required this.income,
    required this.expense,
  });
}

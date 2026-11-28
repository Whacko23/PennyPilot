import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/category_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/screens/transactions/receipt_scan_screen.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/empty_state.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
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
            currencySymbol,
            appCurrency,
            currencyService,
            accountsService,
          ),
          loading: () => const LoadingState(),
          error: (e, s) => ErrorState(
            title: 'Error loading categories',
            message: e.toString(),
            onRetry: () => ref.invalidate(categoriesProvider),
          ),
        ),
        loading: () => const LoadingState(),
        error: (e, s) => ErrorState(
          title: 'Error loading transactions',
          message: e.toString(),
          onRetry: () => ref.invalidate(transactionsProvider),
        ),
      ),
    );
  }

  Widget _buildInsights(
    BuildContext context,
    List<TransactionModel> transactions,
    List<CategoryModel> categories,
    NumberFormat currencyFormat,
    String currencySymbol,
    String baseCurrency,
    CurrencyApiService currencyService,
    AccountsDebtService accountsService,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final accountsSummary = accountsService.summarize();
    final isIOS = AppTheme.isCupertinoPlatform(context);
    final bottomPad = 96 + MediaQuery.paddingOf(context).bottom;

    if (transactions.isEmpty) {
      return CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            centerTitle: isIOS,
            title: Text(l10n.spendingInsights),
          ),
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: Icons.analytics_outlined,
              title: l10n.notEnoughDataForInsights,
              message:
                  'Scan a receipt or add transactions to view cash-flow trends and category breakdowns.',
              action: AdaptiveButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const ReceiptScanScreen(),
                    ),
                  );
                },
                icon: Icons.document_scanner_outlined,
                label: l10n.scanReceipt,
              ),
            ),
          ),
        ],
      );
    }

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

    final topMerchants = merchantTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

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
    final activeMonthsCount = cashFlowData
        .where((m) => m.income > 0 || m.expense > 0)
        .length;

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          pinned: true,
          centerTitle: isIOS,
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
          padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              _buildSummaryRow(
                context,
                totalSpent,
                expenseTransactions,
                currencyFormat,
              ),
              const SizedBox(height: 12),
              _buildCashFlowSummaryCard(
                context,
                totalIncome,
                totalSpent,
                accountsSummary,
                currencyFormat,
              ),
              const SizedBox(height: 24),
              _sectionHeader(context, '6-Month Income vs Expenses'),
              const SizedBox(height: 10),
              _buildCashFlowChart(
                context,
                cashFlowData,
                currencySymbol,
                activeMonthsCount: activeMonthsCount,
              ),
              if (categoryTotals.isNotEmpty) ...[
                const SizedBox(height: 24),
                _sectionHeader(context, l10n.spendingByCategory),
                const SizedBox(height: 10),
                _buildCategoryChart(
                    context, categoryTotals, categories, totalSpent),
              ],
              const SizedBox(height: 24),
              _sectionHeader(context, l10n.monthlyTrend),
              const SizedBox(height: 10),
              _buildMonthlyChart(context, monthlyData, currencySymbol),
              if (topMerchants.isNotEmpty) ...[
                const SizedBox(height: 24),
                _sectionHeader(context, l10n.topMerchants),
                const SizedBox(height: 10),
                _buildTopMerchantsList(
                    context, topMerchants.take(5).toList(), currencyFormat),
              ],
            ]),
          ),
        ),
      ],
    );
  }

  Widget _sectionHeader(BuildContext context, String title) {
    return Text(
      title,
      style: Theme.of(context).textTheme.titleMedium,
    );
  }

  Widget _buildSummaryRow(
    BuildContext context,
    double total,
    List<TransactionModel> transactions,
    NumberFormat format,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final avgPerDay = transactions.isEmpty
        ? 0.0
        : total /
            (DateTime.now().difference(transactions.last.date).inDays.abs() +
                1);
    final theme = Theme.of(context);

    return SurfaceCard(
      padding: const EdgeInsets.all(18),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.totalVolume, style: theme.textTheme.labelSmall),
                  const SizedBox(height: 4),
                  Text(
                    format.format(total),
                    style: AppTheme.tabularStyle(
                      theme.textTheme.titleLarge,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            const VerticalDivider(width: 24),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.avgPerDay, style: theme.textTheme.labelSmall),
                  const SizedBox(height: 4),
                  Text(
                    format.format(avgPerDay),
                    style: AppTheme.tabularStyle(theme.textTheme.titleLarge),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryChart(
    BuildContext context,
    Map<int, double> totals,
    List<CategoryModel> categories,
    double grandTotal,
  ) {
    final theme = Theme.of(context);

    final sections = totals.entries.map((e) {
      final l10n = AppLocalizations.of(context)!;
      final cat = categories.firstWhere((c) => c.id == e.key,
          orElse: () => CategoryModel()
            ..name = l10n.other
            ..color = '#64748B');
      final percentage = grandTotal > 0 ? (e.value / grandTotal) * 100 : 0.0;

      return PieChartSectionData(
        color: _parseColor(cat.color),
        value: e.value,
        title: percentage >= 8 ? '${percentage.toStringAsFixed(0)}%' : '',
        radius: 44,
        titleStyle: AppTheme.tabularStyle(
          theme.textTheme.labelSmall,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      );
    }).toList();

    return SurfaceCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          SizedBox(
            height: 190,
            child: PieChart(
              PieChartData(
                sections: sections,
                centerSpaceRadius: 50,
                sectionsSpace: 3,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 16,
            runSpacing: 8,
            children: totals.entries.map((e) {
              final l10n = AppLocalizations.of(context)!;
              final cat = categories.firstWhere((c) => c.id == e.key,
                  orElse: () => CategoryModel()
                    ..name = l10n.other
                    ..color = '#64748B');
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: _parseColor(cat.color),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(cat.name, style: theme.textTheme.bodySmall),
                ],
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthlyChart(
    BuildContext context,
    List<_MonthData> data,
    String currencySymbol,
  ) {
    final theme = Theme.of(context);
    final fin = FinancialColors.of(context);
    final rawMax = data.isEmpty
        ? 100.0
        : data.map((d) => d.total).reduce((a, b) => a > b ? a : b);
    final chartMax = rawMax <= 0 ? 100.0 : rawMax * 1.25;

    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(10, 20, 16, 14),
      child: SizedBox(
        height: 190,
        child: BarChart(
          BarChartData(
            alignment: BarChartAlignment.spaceAround,
            maxY: chartMax,
            barGroups: data.asMap().entries.map((e) {
              return BarChartGroupData(
                x: e.key,
                barRods: [
                  BarChartRodData(
                    toY: e.value.total,
                    color: theme.colorScheme.primary,
                    width: 16,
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
                    final i = value.toInt();
                    if (i >= 0 && i < data.length) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(data[i].label,
                            style: theme.textTheme.labelSmall),
                      );
                    }
                    return const Text('');
                  },
                ),
              ),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 44,
                  getTitlesWidget: (value, meta) {
                    if (value == meta.max) return const SizedBox.shrink();
                    return Text(
                      NumberFormat.compactCurrency(
                        symbol: currencySymbol,
                        decimalDigits: 0,
                      ).format(value),
                      style: AppTheme.tabularStyle(theme.textTheme.labelSmall),
                    );
                  },
                ),
              ),
              rightTitles:
                  const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              topTitles:
                  const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            ),
            borderData: FlBorderData(
              show: true,
              border: Border(bottom: BorderSide(color: fin.hairlineBorder)),
            ),
            gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              getDrawingHorizontalLine: (_) => FlLine(
                color: fin.hairlineBorder,
                strokeWidth: 1,
                dashArray: const [4, 4],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopMerchantsList(
    BuildContext context,
    List<MapEntry<String, double>> topMerchants,
    NumberFormat format,
  ) {
    final theme = Theme.of(context);
    return SurfaceCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: topMerchants.length,
        separatorBuilder: (context, index) =>
            const Divider(indent: 68, endIndent: 16, height: 1),
        itemBuilder: (context, index) {
          final entry = topMerchants[index];
          return ListTile(
            leading: CircleAvatar(
              backgroundColor: theme.colorScheme.surfaceContainerHigh,
              child: Text(
                entry.key.trim().isNotEmpty
                    ? entry.key.trim()[0].toUpperCase()
                    : '?',
                style: theme.textTheme.titleSmall,
              ),
            ),
            title: Text(entry.key, style: theme.textTheme.titleSmall),
            trailing: Text(
              format.format(entry.value),
              style: AppTheme.tabularStyle(theme.textTheme.titleSmall),
            ),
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
    final fin = FinancialColors.of(context);
    final netCashFlow = totalIncome - totalSpent;
    final savingsRate =
        totalIncome > 0 ? ((netCashFlow / totalIncome) * 100.0) : null;
    final netWorth = accountsSummary.netPosition;

    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Wrap(
        spacing: 20,
        runSpacing: 12,
        children: [
          _flowMetric(
            theme,
            'Recorded Income',
            format.format(totalIncome),
            fin.positive,
          ),
          _flowMetric(
            theme,
            'Net Cash Flow',
            '${netCashFlow >= 0 ? '+' : '-'}${format.format(netCashFlow.abs())}',
            netCashFlow >= 0 ? fin.positive : fin.negative,
          ),
          if (savingsRate != null)
            _flowMetric(
              theme,
              'Savings Rate',
              '${savingsRate.toStringAsFixed(1)}%',
              savingsRate >= 0 ? theme.colorScheme.primary : fin.negative,
            ),
          if (accountsSummary.accounts.isNotEmpty)
            _flowMetric(
              theme,
              'Tracked Net Worth',
              '${netWorth >= 0 ? '' : '-'}${format.format(netWorth.abs())}',
              netWorth >= 0 ? fin.positive : fin.negative,
            ),
        ],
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
          style: AppTheme.tabularStyle(
            theme.textTheme.titleSmall,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildCashFlowChart(
    BuildContext context,
    List<_CashFlowMonth> data,
    String currencySymbol, {
    required int activeMonthsCount,
  }) {
    final theme = Theme.of(context);
    final fin = FinancialColors.of(context);
    var maxY = 10.0;
    for (final m in data) {
      if (m.income > maxY) maxY = m.income;
      if (m.expense > maxY) maxY = m.expense;
    }

    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(10, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (activeMonthsCount <= 1)
                  Text(
                    'History builds across months',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  )
                else
                  const SizedBox.shrink(),
                Row(
                  children: [
                    Icon(Icons.circle, size: 9, color: fin.positive),
                    const SizedBox(width: 4),
                    Text('Income', style: theme.textTheme.labelSmall),
                    const SizedBox(width: 12),
                    Icon(Icons.circle, size: 9, color: fin.negative),
                    const SizedBox(width: 4),
                    Text('Expenses', style: theme.textTheme.labelSmall),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 185,
            child: BarChart(
              BarChartData(
                alignment: BarChartAlignment.spaceAround,
                maxY: maxY * 1.25,
                barGroups: data.asMap().entries.map((entry) {
                  return BarChartGroupData(
                    x: entry.key,
                    barRods: [
                      BarChartRodData(
                        toY: entry.value.income,
                        color: fin.positive,
                        width: 10,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(3),
                        ),
                      ),
                      BarChartRodData(
                        toY: entry.value.expense,
                        color: fin.negative,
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
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 44,
                      getTitlesWidget: (value, meta) {
                        if (value == meta.max) return const SizedBox.shrink();
                        return Text(
                          NumberFormat.compactCurrency(
                            symbol: currencySymbol,
                            decimalDigits: 0,
                          ).format(value),
                          style: AppTheme.tabularStyle(theme.textTheme.labelSmall),
                        );
                      },
                    ),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                ),
                borderData: FlBorderData(
                  show: true,
                  border: Border(bottom: BorderSide(color: fin.hairlineBorder)),
                ),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: fin.hairlineBorder,
                    strokeWidth: 1,
                    dashArray: const [4, 4],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color _parseColor(String? colorStr) {
    if (colorStr == null || !colorStr.startsWith('#')) {
      return const Color(0xFF64748B);
    }
    try {
      return Color(int.parse(colorStr.substring(1), radix: 16) + 0xFF000000);
    } catch (e) {
      return const Color(0xFF64748B);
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

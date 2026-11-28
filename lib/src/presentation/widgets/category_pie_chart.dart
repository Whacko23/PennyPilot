import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/category_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/services/currency_api_service.dart';

class CategoryPieChart extends ConsumerStatefulWidget {
  const CategoryPieChart({super.key});

  @override
  ConsumerState<CategoryPieChart> createState() => _CategoryPieChartState();
}

class _CategoryPieChartState extends ConsumerState<CategoryPieChart> {
  int touchedIndex = -1;

  @override
  Widget build(BuildContext context) {
    final transactionsAsync = ref.watch(recentTransactionsProvider);
    final categoriesAsync = ref.watch(categoriesProvider);
    final baseCurrency = ref.watch(appStateProvider).currencyCode;
    final currencyService = ref.watch(currencyApiServiceProvider);
    final theme = Theme.of(context);

    return transactionsAsync.when(
      data: (transactions) {
        if (transactions.isEmpty) return const SizedBox.shrink();

        return categoriesAsync.when(
          data: (categories) {
            final data = _processData(
              transactions,
              categories,
              baseCurrency,
              currencyService,
            );
            if (data.isEmpty) return const SizedBox.shrink();

            final total =
                data.values.fold<double>(0, (sum, d) => sum + d.amount);
            final symbol = CurrencyInfo.getSymbol(baseCurrency);
            final formattedTotal = NumberFormat.currency(
              symbol: symbol,
              decimalDigits: 2,
            ).format(total);

            return SurfaceCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  SizedBox(
                    height: 210,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        PieChart(
                          PieChartData(
                            pieTouchData: PieTouchData(
                              touchCallback: (event, pieTouchResponse) {
                                setState(() {
                                  if (!event.isInterestedForInteractions ||
                                      pieTouchResponse == null ||
                                      pieTouchResponse.touchedSection == null) {
                                    touchedIndex = -1;
                                    return;
                                  }
                                  touchedIndex = pieTouchResponse
                                      .touchedSection!.touchedSectionIndex;
                                });
                              },
                            ),
                            borderData: FlBorderData(show: false),
                            sectionsSpace: 3,
                            centerSpaceRadius: 62,
                            sections: _showingSections(data, theme),
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Total', style: theme.textTheme.labelMedium),
                            const SizedBox(height: 2),
                            Text(
                              formattedTotal,
                              style: AppTheme.tabularStyle(
                                theme.textTheme.titleLarge,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
          loading: () => const SizedBox(
            height: 220,
            child: Center(child: CircularProgressIndicator.adaptive()),
          ),
          error: (e, s) => const SizedBox.shrink(),
        );
      },
      loading: () => const SizedBox(
        height: 220,
        child: Center(child: CircularProgressIndicator.adaptive()),
      ),
      error: (e, s) => const SizedBox.shrink(),
    );
  }

  Map<String, _CategoryData> _processData(
    List<TransactionModel> transactions,
    List<CategoryModel> categories,
    String baseCurrency,
    CurrencyApiService currencyService,
  ) {
    final Map<String, _CategoryData> result = {};

    for (final t in transactions) {
      if (t.kind != TransactionKind.expense) continue;

      CategoryModel category;
      if (t.categoryId != null) {
        category = categories.firstWhere(
          (c) => c.id == t.categoryId,
          orElse: () => CategoryModel()
            ..name = t.category ?? 'Other'
            ..color = '#64748B',
        );
      } else if (t.category != null && t.category!.trim().isNotEmpty) {
        final norm = t.category!.trim().toLowerCase();
        category = categories.firstWhere(
          (c) => c.name.trim().toLowerCase() == norm,
          orElse: () => CategoryModel()
            ..name = t.category!.trim()
            ..color = '#64748B',
        );
      } else {
        continue;
      }

      final amount = currencyService.convertToTarget(
        t.amount,
        fromCurrency: t.currency,
        toCurrency: baseCurrency,
      );

      final existing = result[category.name];
      if (existing == null) {
        result[category.name] = _CategoryData(
          amount: amount,
          color: _parseColor(category.color),
        );
      } else {
        existing.amount += amount;
      }
    }

    return result;
  }

  Color _parseColor(String hex) {
    try {
      return Color(int.parse(hex.replaceFirst('#', '0xFF')));
    } catch (_) {
      return const Color(0xFF64748B);
    }
  }

  List<PieChartSectionData> _showingSections(
    Map<String, _CategoryData> data,
    ThemeData theme,
  ) {
    final total = data.values.fold<double>(0, (sum, d) => sum + d.amount);
    int index = 0;

    return data.entries.map((entry) {
      final isTouched = index == touchedIndex;
      final radius = isTouched ? 42.0 : 34.0;
      final percentage = total > 0 ? (entry.value.amount / total) * 100 : 0.0;

      final section = PieChartSectionData(
        color: entry.value.color,
        value: entry.value.amount,
        title: percentage >= 8 ? '${percentage.toStringAsFixed(0)}%' : '',
        radius: radius,
        titleStyle: AppTheme.tabularStyle(
          theme.textTheme.labelSmall,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      );
      index++;
      return section;
    }).toList();
  }
}

class _CategoryData {
  double amount;
  final Color color;

  _CategoryData({required this.amount, required this.color});
}

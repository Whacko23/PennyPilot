import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:syncfusion_flutter_charts/charts.dart';

class SpendingPulseChart extends ConsumerWidget {
  const SpendingPulseChart({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final transactionsAsync = ref.watch(recentTransactionsProvider);
    final baseCurrency = ref.watch(appStateProvider).currencyCode;
    final currencyService = ref.watch(currencyApiServiceProvider);
    final theme = Theme.of(context);
    final animMs = AppMotion.duration(context).inMilliseconds.toDouble();

    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 10),
      child: SizedBox(
        height: 148,
        child: transactionsAsync.when(
          data: (transactions) {
            final daily = <DateTime, double>{};
            final now = DateTime.now();
            for (int i = 6; i >= 0; i--) {
              final d = DateTime(now.year, now.month, now.day)
                  .subtract(Duration(days: i));
              daily[d] = 0;
            }
            for (final t in transactions) {
              if (t.kind != TransactionKind.expense) continue;
              final dateKey = DateTime(t.date.year, t.date.month, t.date.day);
              if (daily.containsKey(dateKey)) {
                final amt = currencyService.convertToTarget(
                  t.amount,
                  fromCurrency: t.currency,
                  toCurrency: baseCurrency,
                );
                daily[dateKey] = (daily[dateKey] ?? 0) + amt;
              }
            }

            final chartData = daily.entries
                .map((e) => _ChartData(e.key, e.value))
                .toList()
              ..sort((a, b) => a.date.compareTo(b.date));

            return SfCartesianChart(
              plotAreaBorderWidth: 0,
              primaryXAxis: DateTimeAxis(
                dateFormat: DateFormat.E(),
                intervalType: DateTimeIntervalType.days,
                majorGridLines: const MajorGridLines(width: 0),
                axisLine: AxisLine(
                  color: theme.colorScheme.outlineVariant,
                  width: 1,
                ),
                labelStyle: theme.textTheme.labelSmall,
              ),
              primaryYAxis: const NumericAxis(isVisible: false),
              series: <CartesianSeries<_ChartData, DateTime>>[
                ColumnSeries<_ChartData, DateTime>(
                  dataSource: chartData,
                  xValueMapper: (_ChartData data, _) => data.date,
                  yValueMapper: (_ChartData data, _) => data.amount,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(6),
                  ),
                  color: theme.colorScheme.primary,
                  animationDuration: animMs,
                ),
              ],
              tooltipBehavior: TooltipBehavior(enable: true, header: ''),
            );
          },
          loading: () =>
              const Center(child: CircularProgressIndicator.adaptive()),
          error: (e, s) => const Center(child: Text('Unable to load chart')),
        ),
      ),
    );
  }
}

class _ChartData {
  _ChartData(this.date, this.amount);
  final DateTime date;
  final double amount;
}

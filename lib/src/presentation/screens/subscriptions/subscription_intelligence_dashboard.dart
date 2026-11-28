import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/subscription_model.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/screens/settings/local_llm_settings_screen.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/services/llm_extraction_service.dart';
import '../../widgets/scanner/premium_ocr_scanner.dart';

class SubscriptionIntelligenceDashboard extends ConsumerStatefulWidget {
  const SubscriptionIntelligenceDashboard({super.key});

  @override
  ConsumerState<SubscriptionIntelligenceDashboard> createState() =>
      _SubscriptionIntelligenceDashboardState();
}

class _SubscriptionIntelligenceDashboardState
    extends ConsumerState<SubscriptionIntelligenceDashboard> {
  bool _isRefreshing = false;

  Future<void> _refreshIntelligence() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      final detected = await ref
          .read(subscriptionIntelligenceServiceProvider)
          .detectSubscriptions();
      ref.invalidate(subscriptionsProvider);
      ref.invalidate(subscriptionStatsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              detected.isEmpty
                  ? 'Intelligence refreshed.'
                  : 'Detected ${detected.length} recurring subscription(s).',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final subscriptionsAsync = ref.watch(subscriptionsProvider);
    final statsAsync = ref.watch(subscriptionStatsProvider);
    final llm = ref.watch(llmExtractionServiceProvider);
    final l10n = AppLocalizations.of(context)!;
    final tokens = AppTokens.of(context);
    final appCurrency = ref.watch(appStateProvider).currencyCode;
    final currencySymbol = CurrencyInfo.getSymbol(appCurrency);
    final bottomSafe = MediaQuery.paddingOf(context).bottom;

    return AdaptiveScaffold(
      appBar: AdaptiveAppBar(
        title: l10n.intelligence,
        actions: [
          IconButton(
            icon: const Icon(Icons.subscriptions_outlined),
            tooltip: l10n.subscriptions,
            onPressed: () => context.go('/subscriptions'),
          ),
          IconButton(
            icon: _isRefreshing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            tooltip: 'Refresh intelligence',
            onPressed: _isRefreshing ? null : _refreshIntelligence,
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: l10n.settings,
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          tokens.spaceMd,
          tokens.spaceMd,
          tokens.spaceMd,
          tokens.spaceXl + bottomSafe,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PremiumOCRScanner(),
            SizedBox(height: tokens.spaceMd),
            _buildLocalLlmCard(context, llm),
            SizedBox(height: tokens.spaceMd),
            _buildStatGrid(
              context,
              subscriptionsAsync,
              statsAsync,
              currencySymbol,
            ),
            SizedBox(height: tokens.spaceMd),
            _buildTrendChart(context, subscriptionsAsync, currencySymbol),
            SizedBox(height: tokens.spaceMd),
            _buildSubscriptionList(
              context,
              subscriptionsAsync,
              currencySymbol,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLocalLlmCard(BuildContext context, LLMExtractionService llm) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final isActive = llm.isInitialized;
    final isDownloading = llm.isDownloading;
    final isLoading = llm.isLoadingModel;

    return SurfaceCard(
      padding: EdgeInsets.all(tokens.spaceMd),
      onTap: () {
        Navigator.push(
          context,
          AdaptiveScaffold.pageRoute(
            context,
            builder: (_) => const LocalLlmSettingsScreen(),
          ),
        );
      },
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: isActive
                  ? fin.positiveContainer
                  : theme.colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(tokens.radiusControl),
            ),
            child: Icon(
              isActive ? Icons.memory : Icons.psychology_outlined,
              color: isActive ? fin.positive : theme.colorScheme.primary,
            ),
          ),
          SizedBox(width: tokens.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isActive
                      ? 'Local LLM: ${llm.activeModelName}'
                      : isDownloading
                          ? 'Downloading ${llm.downloadingModelName ?? 'model'}...'
                          : isLoading
                              ? 'Loading on-device LLM...'
                              : 'On-Device Local LLM',
                  style: theme.textTheme.titleSmall,
                ),
                SizedBox(height: tokens.spaceXs),
                Text(
                  isActive
                      ? 'Running locally via llama.cpp • ML Kit OCR active'
                      : isDownloading
                          ? '${(llm.downloadProgress * 100).toStringAsFixed(0)}% downloaded'
                          : 'Tap to download or load a local GGUF model (ML Kit OCR is active)',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            Icons.chevron_right,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }

  Widget _buildStatGrid(
    BuildContext context,
    AsyncValue<List<SubscriptionModel>> subscriptionsAsync,
    AsyncValue<Map<String, dynamic>> statsAsync,
    String currencySymbol,
  ) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final l10n = AppLocalizations.of(context)!;
    final monthlyTotal =
        (statsAsync.valueOrNull?['totalMonthlySpend'] as num?)?.toDouble() ??
            0.0;
    final subs = subscriptionsAsync.valueOrNull ?? [];
    final zombieCount = subs.where((s) {
      if (s.isZombie) return true;
      return s.lifecycleState == SubscriptionLifecycleState.active &&
          s.nextRenewalDate
              .isBefore(DateTime.now().subtract(const Duration(days: 90)));
    }).length;

    return Row(
      children: [
        Expanded(
          child: SurfaceCard(
            title: l10n.monthlyBurn,
            subtitle: l10n.totalSubscriptions,
            padding: EdgeInsets.fromLTRB(
              tokens.spaceMd,
              tokens.spaceSm,
              tokens.spaceMd,
              tokens.spaceMd,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                '$currencySymbol${monthlyTotal.toStringAsFixed(2)}',
                style: AppTheme.tabularStyle(theme.textTheme.headlineSmall)
                    .copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ),
        SizedBox(width: tokens.spaceSm),
        Expanded(
          child: SurfaceCard(
            title: l10n.zombieSubs,
            subtitle: l10n.potentialSavings,
            padding: EdgeInsets.fromLTRB(
              tokens.spaceMd,
              tokens.spaceSm,
              tokens.spaceMd,
              tokens.spaceMd,
            ),
            trailing: Icon(
              Icons.warning_amber_rounded,
              color: zombieCount > 0 ? fin.warning : theme.colorScheme.outline,
              size: 20,
            ),
            child: Text(
              '$zombieCount',
              style: AppTheme.tabularStyle(theme.textTheme.headlineSmall)
                  .copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTrendChart(
    BuildContext context,
    AsyncValue<List<SubscriptionModel>> subscriptionsAsync,
    String currencySymbol,
  ) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final subs = subscriptionsAsync.valueOrNull ?? [];

    if (subs.isEmpty) {
      return SurfaceCard(
        title: l10n.costTrend,
        subtitle: l10n.dailySubscriptionExpense,
        child: SizedBox(
          height: 120,
          child: Center(
            child: Text(
              'Add or scan recurring charges to see your subscription trend.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    final spots = subs.asMap().entries.map((entry) {
      return FlSpot(entry.key.toDouble(), entry.value.amount);
    }).toList();
    if (spots.length == 1) {
      spots.add(FlSpot(1, spots.first.y));
    }
    final maxY = spots.fold<double>(0, (m, s) => s.y > m ? s.y : m);
    final safeMaxY = maxY > 0 ? maxY * 1.2 : 10.0;

    return SurfaceCard(
      title: l10n.costTrend,
      subtitle: l10n.dailySubscriptionExpense,
      child: SizedBox(
        height: 180,
        child: LineChart(
          LineChartData(
            minY: 0,
            maxY: safeMaxY,
            gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              horizontalInterval: safeMaxY / 3,
              getDrawingHorizontalLine: (_) => FlLine(
                color: theme.colorScheme.outlineVariant,
                strokeWidth: 0.7,
              ),
            ),
            titlesData: FlTitlesData(
              topTitles:
                  const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles:
                  const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              bottomTitles:
                  const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 44,
                  interval: safeMaxY / 3,
                  getTitlesWidget: (value, meta) => Text(
                    '$currencySymbol${value.toInt()}',
                    style: AppTheme.tabularStyle(
                      theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            borderData: FlBorderData(show: false),
            lineBarsData: [
              LineChartBarData(
                spots: spots,
                isCurved: true,
                color: theme.colorScheme.primary,
                barWidth: 3,
                isStrokeCapRound: true,
                dotData: const FlDotData(show: true),
                belowBarData: BarAreaData(
                  show: true,
                  color: theme.colorScheme.primary.withValues(alpha: 0.1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSubscriptionList(
    BuildContext context,
    AsyncValue<List<SubscriptionModel>> subscriptionsAsync,
    String currencySymbol,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final subs = subscriptionsAsync.valueOrNull ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(vertical: tokens.spaceSm),
          child: Text(
            l10n.activeSubscriptions,
            style: theme.textTheme.titleMedium,
          ),
        ),
        if (subs.isEmpty)
          SurfaceCard(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(tokens.spaceLg),
                child: Text(l10n.noSubscriptionsDetected),
              ),
            ),
          )
        else
          ...subs.map(
            (sub) => Padding(
              padding: EdgeInsets.only(bottom: tokens.spaceSm),
              child: SurfaceCard(
                padding: EdgeInsets.symmetric(
                  horizontal: tokens.spaceMd,
                  vertical: tokens.spaceSm,
                ),
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius:
                          BorderRadius.circular(tokens.radiusControl),
                    ),
                    child: Text(
                      sub.serviceName.isNotEmpty
                          ? sub.serviceName.substring(0, 1).toUpperCase()
                          : '?',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  title: Text(
                    sub.serviceName,
                    style: theme.textTheme.titleSmall,
                  ),
                  subtitle: Text(
                    '${l10n.nextRenewal}: ${DateFormat.MMMd().format(sub.nextRenewalDate)}',
                  ),
                  trailing: Text(
                    '$currencySymbol${sub.amount.toStringAsFixed(2)}',
                    style: AppTheme.tabularStyle(theme.textTheme.titleSmall)
                        .copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

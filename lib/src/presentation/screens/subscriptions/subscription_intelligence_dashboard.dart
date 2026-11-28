import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/data/models/subscription_model.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/screens/settings/local_llm_settings_screen.dart';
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
    final appCurrency = ref.watch(appStateProvider).currencyCode;
    final currencySymbol = CurrencyInfo.getSymbol(appCurrency);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.intelligence,
          style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: -1),
        ),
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
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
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
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PremiumOCRScanner(),
            const SizedBox(height: 16),
            _buildLocalLlmCard(context, llm),
            const SizedBox(height: 16),
            _buildStatGrid(context, subscriptionsAsync, statsAsync, currencySymbol),
            const SizedBox(height: 16),
            _buildTrendChart(context, subscriptionsAsync),
            const SizedBox(height: 16),
            _buildSubscriptionList(context, subscriptionsAsync, currencySymbol),
            const SizedBox(height: 80),
          ],
        ),
      ),
    );
  }

  Widget _buildLocalLlmCard(BuildContext context, LLMExtractionService llm) {
    final theme = Theme.of(context);
    final isActive = llm.isInitialized;
    final isDownloading = llm.isDownloading;
    final isLoading = llm.isLoadingModel;

    return ShadcnCard(
      padding: const EdgeInsets.all(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const LocalLlmSettingsScreen(),
            ),
          );
        },
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: isActive
                  ? Colors.green.withValues(alpha: 0.15)
                  : theme.colorScheme.primaryContainer,
              child: Icon(
                isActive ? Icons.memory : Icons.psychology_outlined,
                color: isActive ? Colors.green : theme.colorScheme.primary,
              ),
            ),
            const SizedBox(width: 12),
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
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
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
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }

  Widget _buildStatGrid(
    BuildContext context,
    AsyncValue<List<SubscriptionModel>> subscriptionsAsync,
    AsyncValue<Map<String, dynamic>> statsAsync,
    String currencySymbol,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final monthlyTotal =
        (statsAsync.valueOrNull?['totalMonthlySpend'] as num?)?.toDouble() ?? 0.0;
    final subs = subscriptionsAsync.valueOrNull ?? [];
    final zombieCount = subs.where((s) {
      if (s.isZombie) return true;
      return s.lifecycleState == SubscriptionLifecycleState.active &&
          s.nextRenewalDate
              .isBefore(DateTime.now().subtract(const Duration(days: 90)));
    }).length;

    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 1.25,
      children: [
        ShadcnCard(
          title: l10n.monthlyBurn,
          subtitle: l10n.totalSubscriptions,
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '$currencySymbol${monthlyTotal.toStringAsFixed(2)}',
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                letterSpacing: -1,
              ),
            ),
          ),
        ),
        ShadcnCard(
          title: l10n.zombieSubs,
          subtitle: l10n.potentialSavings,
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
          trailing: Icon(Icons.warning_amber_rounded,
              color: Theme.of(context).colorScheme.error, size: 20),
          child: Text(
            '$zombieCount',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              letterSpacing: -1,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTrendChart(
    BuildContext context,
    AsyncValue<List<SubscriptionModel>> subscriptionsAsync,
  ) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final subs = subscriptionsAsync.valueOrNull ?? [];

    if (subs.isEmpty) {
      return ShadcnCard(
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

    return ShadcnCard(
      title: l10n.costTrend,
      subtitle: l10n.dailySubscriptionExpense,
      child: SizedBox(
        height: 180,
        child: LineChart(
          LineChartData(
            gridData: const FlGridData(show: false),
            titlesData: const FlTitlesData(show: false),
            borderData: FlBorderData(show: false),
            lineBarsData: [
              LineChartBarData(
                spots: spots,
                isCurved: true,
                color: theme.colorScheme.primary,
                barWidth: 4,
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
    final subs = subscriptionsAsync.valueOrNull ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            l10n.activeSubscriptions,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        if (subs.isEmpty)
          ShadcnCard(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: Text(l10n.noSubscriptionsDetected),
              ),
            ),
          )
        else
          ...subs.map((sub) => Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: ShadcnCard(
                  padding: const EdgeInsets.all(12),
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor:
                          theme.colorScheme.surfaceContainerHighest,
                      child: Text(sub.serviceName.isNotEmpty
                          ? sub.serviceName.substring(0, 1).toUpperCase()
                          : '?'),
                    ),
                    title: Text(
                      sub.serviceName,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${l10n.nextRenewal}: ${DateFormat.MMMd().format(sub.nextRenewalDate)}',
                    ),
                    trailing: Text(
                      '$currencySymbol${sub.amount.toStringAsFixed(2)}',
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              )),
      ],
    );
  }
}

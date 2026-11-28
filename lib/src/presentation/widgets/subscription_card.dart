import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/subscription_model.dart';
import 'package:pennypilot/src/presentation/widgets/amount_display.dart';
import 'package:pennypilot/src/presentation/widgets/lifecycle_badge.dart';

/// Subscription row card built on shared SurfaceCard tokens without heavy shadows.
class SubscriptionCard extends StatelessWidget {
  final SubscriptionModel subscription;
  final VoidCallback? onTap;
  final bool showDetails;

  const SubscriptionCard({
    super.key,
    required this.subscription,
    this.onTap,
    this.showDetails = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final dateFormat = DateFormat('MMM d, y');
    final radius = BorderRadius.circular(tokens.radiusCard);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: fin.surfaceCard,
        borderRadius: radius,
        border: Border.all(color: fin.hairlineBorder),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _buildServiceIcon(theme, tokens),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            subscription.serviceName,
                            style: theme.textTheme.titleSmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              LifecycleBadge(
                                state: subscription.lifecycleState.name,
                                compact: true,
                              ),
                              if (subscription.isTrial)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: fin.transferContainer,
                                    borderRadius:
                                        BorderRadius.circular(tokens.radiusSm),
                                  ),
                                  child: Text(
                                    'Trial',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: fin.onTransferContainer,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        AmountDisplay(
                          amount: subscription.amount,
                          currency: subscription.currency,
                          style: AppTheme.tabularStyle(
                            theme.textTheme.titleMedium,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        Text(
                          _getFrequencyLabel(),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                if (showDetails) ...[
                  const SizedBox(height: 14),
                  _buildDetailsGrid(context, dateFormat, tokens),
                  if (subscription.isZombie) _buildZombieAlert(theme, tokens, fin),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildServiceIcon(ThemeData theme, AppTokens tokens) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(tokens.radiusControl),
      ),
      child: Icon(
        _getServiceIcon(),
        color: theme.colorScheme.onPrimaryContainer,
        size: 20,
      ),
    );
  }

  Widget _buildDetailsGrid(
    BuildContext context,
    DateFormat dateFormat,
    AppTokens tokens,
  ) {
    return Row(
      children: [
        Expanded(
          child: _buildDetailItem(
            context,
            icon: Icons.calendar_today_outlined,
            label: 'Next Renewal',
            value: dateFormat.format(subscription.nextRenewalDate),
            tokens: tokens,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _buildDetailItem(
            context,
            icon: Icons.repeat,
            label: 'Charges (${subscription.consistencyLabel})',
            value: '${subscription.chargeCount}x',
            tokens: tokens,
          ),
        ),
      ],
    );
  }

  Widget _buildDetailItem(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String value,
    required AppTokens tokens,
  }) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(tokens.radiusControl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 13, color: theme.colorScheme.primary),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: AppTheme.tabularStyle(theme.textTheme.labelLarge),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildZombieAlert(
    ThemeData theme,
    AppTokens tokens,
    FinancialColors fin,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: fin.warningContainer,
          borderRadius: BorderRadius.circular(tokens.radiusControl),
        ),
        child: Row(
          children: [
            Icon(Icons.report_problem_outlined,
                color: fin.onWarningContainer, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Low Recent Activity',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: fin.onWarningContainer,
                    ),
                  ),
                  if (subscription.zombieReason != null)
                    Text(
                      subscription.zombieReason!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: fin.onWarningContainer,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _getFrequencyLabel() {
    switch (subscription.frequency) {
      case SubscriptionFrequency.weekly:
        return 'per week';
      case SubscriptionFrequency.biweekly:
        return 'bi-weekly';
      case SubscriptionFrequency.monthly:
        return 'per month';
      case SubscriptionFrequency.quarterly:
        return 'per quarter';
      case SubscriptionFrequency.semiannual:
        return 'semi-annual';
      case SubscriptionFrequency.yearly:
        return 'per year';
      case SubscriptionFrequency.unknown:
        return 'recurring';
    }
  }

  IconData _getServiceIcon() {
    final service = subscription.serviceName.toLowerCase();

    if (service.contains('netflix')) return Icons.movie_outlined;
    if (service.contains('spotify')) return Icons.music_note_outlined;
    if (service.contains('youtube')) return Icons.play_circle_outline;
    if (service.contains('amazon') || service.contains('prime')) {
      return Icons.shopping_bag_outlined;
    }
    if (service.contains('apple') || service.contains('icloud')) {
      return Icons.phone_iphone_outlined;
    }
    if (service.contains('google') || service.contains('drive')) {
      return Icons.cloud_outlined;
    }
    if (service.contains('dropbox')) return Icons.folder_outlined;
    if (service.contains('adobe')) return Icons.design_services_outlined;
    if (service.contains('microsoft') || service.contains('office')) {
      return Icons.business_outlined;
    }
    if (service.contains('gym') || service.contains('fitness')) {
      return Icons.fitness_center_outlined;
    }

    return Icons.event_repeat_outlined;
  }
}

extension _SubConsistencyLabel on SubscriptionModel {
  String get consistencyLabel => '$frequencyConsistency%';
}

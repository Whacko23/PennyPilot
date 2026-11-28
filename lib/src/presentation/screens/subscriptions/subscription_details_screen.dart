import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/subscription_model.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/amount_display.dart';
import 'package:pennypilot/src/presentation/widgets/details_row.dart';
import 'package:pennypilot/src/presentation/widgets/lifecycle_badge.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/services/subscription_intelligence_service.dart';

class SubscriptionDetailsScreen extends ConsumerWidget {
  final SubscriptionModel subscription;

  const SubscriptionDetailsScreen({
    super.key,
    required this.subscription,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final dateFormat = DateFormat('MMM d, y');

    return AdaptiveScaffold(
      appBar: AdaptiveAppBar(
        title: 'Subscription Details',
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => _showEditDialog(context, ref),
            tooltip: 'Edit',
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          tokens.spaceMd,
          tokens.spaceMd,
          tokens.spaceMd,
          tokens.spaceXl + bottomSafe,
        ),
        children: [
          // Header Card
          SurfaceCard(
            padding: EdgeInsets.all(tokens.spaceLg),
            child: Column(
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(tokens.radiusCard),
                  ),
                  child: Icon(
                    _getServiceIcon(),
                    size: 36,
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
                SizedBox(height: tokens.spaceMd),
                Text(
                  subscription.serviceName,
                  style: theme.textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: tokens.spaceSm),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    LifecycleBadge(
                      state: subscription.lifecycleState.name,
                      compact: false,
                    ),
                    if (subscription.isTrial) ...[
                      SizedBox(width: tokens.spaceSm),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.tertiaryContainer,
                          borderRadius: BorderRadius.circular(tokens.radiusSm),
                        ),
                        child: Text(
                          'Trial',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onTertiaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                SizedBox(height: tokens.spaceMd),
                AmountDisplay(
                  amount: subscription.amount,
                  currency: subscription.currency,
                  style: AppTheme.tabularStyle(theme.textTheme.displaySmall)
                      .copyWith(fontWeight: FontWeight.bold),
                ),
                Text(
                  _getFrequencyLabel(),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),

          SizedBox(height: tokens.spaceMd),

          // Details Card
          SurfaceCard(
            title: 'Details',
            padding: EdgeInsets.fromLTRB(
              tokens.spaceMd,
              tokens.spaceSm,
              tokens.spaceMd,
              tokens.spaceMd,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DetailsRow(
                  icon: Icons.calendar_today,
                  label: 'Next Renewal',
                  value: dateFormat.format(subscription.nextRenewalDate),
                ),
                DetailsRow(
                  icon: Icons.history,
                  label: 'First Seen',
                  value: dateFormat.format(subscription.firstSeenDate),
                ),
                if (subscription.lastChargedDate != null)
                  DetailsRow(
                    icon: Icons.payment,
                    label: 'Last Charged',
                    value: dateFormat.format(subscription.lastChargedDate!),
                  ),
                DetailsRow(
                  icon: Icons.repeat,
                  label: 'Consistency',
                  value: '${subscription.frequencyConsistency}%',
                ),
                DetailsRow(
                  icon: Icons.receipt,
                  label: 'Total Charges',
                  value: subscription.chargeCount.toString(),
                ),
                if (subscription.averageDaysBetweenCharges != null)
                  DetailsRow(
                    icon: Icons.schedule,
                    label: 'Avg Days Between',
                    value: subscription.averageDaysBetweenCharges!
                        .toStringAsFixed(1),
                  ),
                DetailsRow(
                  icon: Icons.source,
                  label: 'Detection Source',
                  value: _getDetectionSourceLabel(),
                ),
              ],
            ),
          ),

          SizedBox(height: tokens.spaceMd),

          // Price History Card
          if (subscription.priceHistoryJson != null) ...[
            SurfaceCard(
              padding: EdgeInsets.all(tokens.spaceMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.trending_up,
                        size: 20,
                        color: theme.colorScheme.primary,
                      ),
                      SizedBox(width: tokens.spaceSm),
                      Text(
                        'Price History',
                        style: theme.textTheme.titleMedium,
                      ),
                    ],
                  ),
                  SizedBox(height: tokens.spaceMd),
                  FutureBuilder<List<PriceChange>>(
                    future: _getPriceChanges(ref),
                    builder: (context, snapshot) {
                      final textScale = MediaQuery.textScalerOf(context).scale(1.0);
                      final maxLines = textScale > 1.2 ? 2 : 1;

                      if (snapshot.hasError) {
                        debugPrint('Price history error: ${snapshot.error}');
                        return Text(
                          'Failed to load price history',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        );
                      }

                      if (!snapshot.hasData || snapshot.data!.isEmpty) {
                        return Text(
                          'No price changes detected',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        );
                      }

                      return Column(
                        children: snapshot.data!.map((change) {
                          final isIncrease = change.changePercent > 0;
                          final accent = isIncrease ? fin.warning : fin.positive;
                          final bg = isIncrease
                              ? fin.warningContainer
                              : fin.positiveContainer;
                          final fg = isIncrease
                              ? fin.onWarningContainer
                              : fin.onPositiveContainer;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Row(
                              children: [
                                Icon(
                                  isIncrease
                                      ? Icons.arrow_upward
                                      : Icons.arrow_downward,
                                  size: 16,
                                  color: accent,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    dateFormat.format(change.date),
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ),
                                Flexible(
                                  child: Text(
                                    '${CurrencyInfo.getSymbol(subscription.currency)}${change.oldAmount.toStringAsFixed(2)} → ${CurrencyInfo.getSymbol(subscription.currency)}${change.newAmount.toStringAsFixed(2)}',
                                    style: AppTheme.tabularStyle(
                                      theme.textTheme.bodyMedium,
                                    ).copyWith(fontWeight: FontWeight.w600),
                                    maxLines: maxLines,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.right,
                                    softWrap: true,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: bg,
                                    borderRadius:
                                        BorderRadius.circular(tokens.radiusSm),
                                  ),
                                  child: Text(
                                    '${isIncrease ? '+' : ''}${change.changePercent.toStringAsFixed(1)}%',
                                    style: AppTheme.tabularStyle(
                                      theme.textTheme.labelSmall,
                                    ).copyWith(
                                      color: fg,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ],
              ),
            ),
            SizedBox(height: tokens.spaceMd),
          ],

          // Cycle History Card
          if (subscription.cycleHistoryJson != null) ...[
            SurfaceCard(
              padding: EdgeInsets.all(tokens.spaceMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.autorenew,
                        size: 20,
                        color: theme.colorScheme.primary,
                      ),
                      SizedBox(width: tokens.spaceSm),
                      Text(
                        'Billing Cycle History',
                        style: theme.textTheme.titleMedium,
                      ),
                    ],
                  ),
                  SizedBox(height: tokens.spaceMd),
                  FutureBuilder<List<CycleChange>>(
                    future: _getCycleChanges(ref),
                    builder: (context, snapshot) {
                      final textScale = MediaQuery.textScalerOf(context).scale(1.0);
                      final maxLines = textScale > 1.2 ? 2 : 1;

                      if (snapshot.hasError) {
                        debugPrint('Cycle history error: ${snapshot.error}');
                        return Text(
                          'Failed to load cycle history',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        );
                      }

                      if (!snapshot.hasData || snapshot.data!.isEmpty) {
                        return Text(
                          'No cycle changes detected',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        );
                      }

                      return Column(
                        children: snapshot.data!.map((change) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.swap_horiz,
                                  size: 16,
                                  color: theme.colorScheme.tertiary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    dateFormat.format(change.date),
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ),
                                Flexible(
                                  child: Text(
                                    '${_frequencyName(change.oldFrequency)} → ${_frequencyName(change.newFrequency)}',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                    maxLines: maxLines,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.right,
                                    softWrap: true,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ],
              ),
            ),
            SizedBox(height: tokens.spaceMd),
          ],

          // Notes Card
          if (subscription.notes != null) ...[
            SurfaceCard(
              title: 'Notes',
              padding: EdgeInsets.fromLTRB(
                tokens.spaceMd,
                tokens.spaceSm,
                tokens.spaceMd,
                tokens.spaceMd,
              ),
              child: Text(
                subscription.notes!,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            SizedBox(height: tokens.spaceMd),
          ],

          // Action Buttons
          Row(
            children: [
              Expanded(
                child: AdaptiveButton(
                  onPressed: () => _showCancelDialog(context, ref),
                  icon: Icons.cancel_outlined,
                  label: 'Mark Cancelled',
                  variant: AdaptiveButtonVariant.outlined,
                  expanded: true,
                ),
              ),
              SizedBox(width: tokens.spaceMd),
              Expanded(
                child: AdaptiveButton(
                  onPressed: () => _showNoteDialog(context, ref),
                  icon: Icons.note_add_outlined,
                  label: 'Add Note',
                  expanded: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<List<PriceChange>> _getPriceChanges(WidgetRef ref) async {
    final service = ref.read(subscriptionIntelligenceServiceProvider);
    return await service.detectPriceChanges(subscription.id);
  }

  Future<List<CycleChange>> _getCycleChanges(WidgetRef ref) async {
    final service = ref.read(subscriptionIntelligenceServiceProvider);
    return await service.detectCycleChanges(subscription.id);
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
        return 'frequency unknown';
    }
  }

  String _getDetectionSourceLabel() {
    switch (subscription.detectionSource) {
      case SubscriptionDetectionSource.email:
        return 'Email';
      case SubscriptionDetectionSource.manual:
        return 'Manual';
      case SubscriptionDetectionSource.pattern:
        return 'Pattern Detection';
      case SubscriptionDetectionSource.keyword:
        return 'Keyword';
    }
  }

  String _frequencyName(SubscriptionFrequency freq) {
    return freq.name[0].toUpperCase() + freq.name.substring(1);
  }

  IconData _getServiceIcon() {
    final service = subscription.serviceName.toLowerCase();

    if (service.contains('netflix')) return Icons.movie;
    if (service.contains('spotify')) return Icons.music_note;
    if (service.contains('youtube')) return Icons.play_circle;
    if (service.contains('amazon') || service.contains('prime')) {
      return Icons.shopping_bag;
    }
    if (service.contains('apple') || service.contains('icloud')) {
      return Icons.apple;
    }
    if (service.contains('google') || service.contains('drive')) {
      return Icons.cloud;
    }

    return Icons.subscriptions;
  }

  void _showEditDialog(BuildContext context, WidgetRef ref) {
    AdaptiveDialog.show<void>(
      context: context,
      builder: (_) => _EditSubscriptionDialog(subscription: subscription),
    );
  }

  void _showCancelDialog(BuildContext context, WidgetRef ref) {
    AdaptiveDialog.show<void>(
      context: context,
      builder: (context) {
        bool isLoading = false;
        return StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: const Text('Mark as Cancelled?'),
            content: const Text(
              'This will change the subscription status to cancelled. It will no longer appear in your active subscriptions.',
            ),
            actions: [
              TextButton(
                onPressed: isLoading ? null : () => Navigator.pop(context),
                child: const Text('No, Keep Active'),
              ),
              FilledButton(
                onPressed: isLoading
                    ? null
                    : () async {
                        setState(() => isLoading = true);
                        try {
                          final isar = ref.read(isarProvider);
                          await isar.writeTxn(() async {
                            subscription.lifecycleState =
                                SubscriptionLifecycleState.cancelled;
                            await isar.subscriptionModels.put(subscription);
                          });

                          if (context.mounted) {
                            Navigator.pop(context);
                            Navigator.pop(context); // Go back to list
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text('Subscription cancelled')),
                            );
                          }
                        } catch (e) {
                          debugPrint('Cancel subscription failed: $e');
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  content: Text('Fixed-safe: ${e.toString()}')),
                            );
                          }
                        } finally {
                          if (context.mounted) {
                            setState(() => isLoading = false);
                          }
                        }
                      },
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                ),
                child: isLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                      )
                    : const Text('Yes, Cancel It'),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showNoteDialog(BuildContext context, WidgetRef ref) {
    AdaptiveDialog.show<void>(
      context: context,
      builder: (_) => _SubscriptionNoteDialog(subscription: subscription),
    );
  }
}

class _EditSubscriptionDialog extends ConsumerStatefulWidget {
  final SubscriptionModel subscription;
  const _EditSubscriptionDialog({required this.subscription});

  @override
  ConsumerState<_EditSubscriptionDialog> createState() =>
      _EditSubscriptionDialogState();
}

class _EditSubscriptionDialogState
    extends ConsumerState<_EditSubscriptionDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _amountController;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _nameController =
        TextEditingController(text: widget.subscription.serviceName);
    _amountController =
        TextEditingController(text: widget.subscription.amount.toString());
  }

  @override
  void dispose() {
    _nameController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit Subscription'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(labelText: 'Service Name'),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _amountController,
            decoration: const InputDecoration(labelText: 'Amount'),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _isLoading ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isLoading
              ? null
              : () async {
                  final newName = _nameController.text.trim();
                  final newAmount = double.tryParse(_amountController.text) ??
                      widget.subscription.amount;

                  if (newName.isNotEmpty) {
                    setState(() => _isLoading = true);
                    try {
                      final isar = ref.read(isarProvider);
                      await isar.writeTxn(() async {
                        widget.subscription.serviceName = newName;
                        widget.subscription.amount = newAmount;
                        await isar.subscriptionModels.put(widget.subscription);
                      });

                      if (context.mounted) {
                        Navigator.pop(context);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Subscription updated')),
                        );
                      }
                    } catch (e) {
                      debugPrint('Edit subscription failed: $e');
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                              content: Text('Fixed-safe: ${e.toString()}')),
                        );
                      }
                    } finally {
                      if (mounted) {
                        setState(() => _isLoading = false);
                      }
                    }
                  }
                },
          child: _isLoading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                )
              : const Text('Save'),
        ),
      ],
    );
  }
}

class _SubscriptionNoteDialog extends ConsumerStatefulWidget {
  final SubscriptionModel subscription;
  const _SubscriptionNoteDialog({required this.subscription});

  @override
  ConsumerState<_SubscriptionNoteDialog> createState() =>
      _SubscriptionNoteDialogState();
}

class _SubscriptionNoteDialogState
    extends ConsumerState<_SubscriptionNoteDialog> {
  late final TextEditingController _noteController;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController(text: widget.subscription.notes);
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add Note'),
      content: TextField(
        controller: _noteController,
        decoration: const InputDecoration(
          labelText: 'Notes',
          hintText: 'Add details like login info or contract end date...',
        ),
        maxLines: 3,
      ),
      actions: [
        TextButton(
          onPressed: _isLoading ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isLoading
              ? null
              : () async {
                  setState(() => _isLoading = true);
                  try {
                    final isar = ref.read(isarProvider);
                    await isar.writeTxn(() async {
                      widget.subscription.notes =
                          _noteController.text.trim().isEmpty
                              ? null
                              : _noteController.text.trim();
                      await isar.subscriptionModels.put(widget.subscription);
                    });

                    if (context.mounted) {
                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Note saved')),
                      );
                    }
                  } catch (e) {
                    debugPrint('Save note failed: $e');
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Fixed-safe: ${e.toString()}')),
                      );
                    }
                  } finally {
                    if (mounted) {
                      setState(() => _isLoading = false);
                    }
                  }
                },
          child: _isLoading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                )
              : const Text('Save'),
        ),
      ],
    );
  }
}

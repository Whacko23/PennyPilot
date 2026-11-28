import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:isar/isar.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/email_sender_preference_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/providers/database_provider.dart';
import 'package:pennypilot/src/presentation/providers/email_provider.dart';
import 'package:pennypilot/src/presentation/screens/auth/connect_email_screen.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/empty_state.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';

// Email sender preferences provider
final emailSenderPreferencesProvider =
    StreamProvider<List<EmailSenderPreferenceModel>>((ref) async* {
  final isar = ref.watch(isarProvider);

  yield* isar.emailSenderPreferenceModels
      .where()
      .sortByTotalEmailsProcessedDesc()
      .watch(fireImmediately: true);
});

class EmailScannerControlsScreen extends ConsumerStatefulWidget {
  const EmailScannerControlsScreen({super.key});

  @override
  ConsumerState<EmailScannerControlsScreen> createState() =>
      _EmailScannerControlsScreenState();
}

class _EmailScannerControlsScreenState
    extends ConsumerState<EmailScannerControlsScreen> {
  bool _showOnlyEnabled = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final isApple = AppTheme.isCupertinoPlatform(context);
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final sendersAsync = ref.watch(emailSenderPreferencesProvider);

    return AdaptiveScaffold(
      appBar: AdaptiveAppBar(
        title: 'Email Scanner Controls',
        actions: [
          if (isApple)
            IconButton(
              icon: const Icon(Icons.preview_outlined),
              onPressed: () => _showDryRunDialog(context),
              tooltip: 'Dry Run Preview',
            ),
          IconButton(
            icon: const Icon(Icons.help_outline),
            onPressed: () => _showHelpDialog(context),
            tooltip: 'Help',
          ),
        ],
      ),
      body: sendersAsync.when(
        data: (senders) {
          if (senders.isEmpty) {
            return EmptyState(
              icon: Icons.email,
              title: 'No Email Senders Yet',
              message:
                  'Connect your email account to start scanning for receipts',
              action: AdaptiveButton(
                onPressed: () {
                  Navigator.of(context).push(
                    AdaptiveScaffold.pageRoute(
                      context,
                      builder: (context) => const ConnectEmailScreen(),
                    ),
                  );
                },
                icon: Icons.email_outlined,
                label: 'Connect Email',
              ),
            );
          }

          // Apply filter
          var filteredSenders = senders;
          if (_showOnlyEnabled) {
            filteredSenders = senders.where((s) => s.scanEnabled).toList();
          }

          return Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  tokens.spaceMd,
                  tokens.spaceMd,
                  tokens.spaceMd,
                  tokens.spaceSm,
                ),
                child: SurfaceCard(
                  backgroundColor: theme.colorScheme.surfaceContainerLow,
                  padding: EdgeInsets.all(tokens.spaceMd),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _buildSummaryItem(
                        context,
                        'Total Senders',
                        senders.length.toString(),
                        Icons.email_outlined,
                      ),
                      Container(
                        width: 1,
                        height: 36,
                        color: theme.colorScheme.outlineVariant,
                      ),
                      _buildSummaryItem(
                        context,
                        'Enabled',
                        senders.where((s) => s.scanEnabled).length.toString(),
                        Icons.check_circle_outline,
                      ),
                      Container(
                        width: 1,
                        height: 36,
                        color: theme.colorScheme.outlineVariant,
                      ),
                      _buildSummaryItem(
                        context,
                        'Merchants',
                        senders
                            .where((s) => s.isRecognizedMerchant)
                            .length
                            .toString(),
                        Icons.store_outlined,
                      ),
                    ],
                  ),
                ),
              ),

              // Filter Toggle
              Padding(
                padding: EdgeInsets.symmetric(horizontal: tokens.spaceSm),
                child: AdaptiveSwitchTile(
                  title: 'Show Only Enabled',
                  value: _showOnlyEnabled,
                  onChanged: (value) {
                    setState(() {
                      _showOnlyEnabled = value;
                    });
                  },
                  leading: const Icon(Icons.filter_list),
                ),
              ),

              const Divider(height: 1),

              // Senders List
              Expanded(
                child: filteredSenders.isEmpty
                    ? EmptyState(
                        icon: Icons.filter_alt_off,
                        title: 'No Enabled Senders',
                        message: 'Enable some senders to see them here',
                        action: AdaptiveButton(
                          variant: AdaptiveButtonVariant.text,
                          label: 'Show All',
                          onPressed: () {
                            setState(() {
                              _showOnlyEnabled = false;
                            });
                          },
                        ),
                      )
                    : ListView.builder(
                        itemCount: filteredSenders.length,
                        padding: EdgeInsets.fromLTRB(
                          tokens.spaceMd,
                          tokens.spaceSm,
                          tokens.spaceMd,
                          isApple
                              ? tokens.spaceLg + bottomSafe
                              : 96 + bottomSafe,
                        ),
                        itemBuilder: (context, index) {
                          final sender = filteredSenders[index];
                          return _buildSenderCard(context, sender);
                        },
                      ),
              ),
            ],
          );
        },
        loading: () => const LoadingState(message: 'Loading email senders...'),
        error: (error, stack) => ErrorState(
          title: 'Failed to Load',
          message: error.toString(),
          onRetry: () => ref.refresh(emailSenderPreferencesProvider),
        ),
      ),
      androidFloatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showDryRunDialog(context),
        icon: const Icon(Icons.preview),
        label: const Text('Dry Run'),
      ),
    );
  }

  Widget _buildSummaryItem(
    BuildContext context,
    String label,
    String value,
    IconData icon,
  ) {
    final theme = Theme.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 20,
          color: theme.colorScheme.primary,
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: AppTheme.tabularStyle(theme.textTheme.titleLarge).copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildSenderCard(
      BuildContext context, EmailSenderPreferenceModel sender) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final dateFormat = DateFormat('MMM d, y');

    return Padding(
      padding: EdgeInsets.only(bottom: tokens.spaceSm),
      child: SurfaceCard(
        padding: EdgeInsets.zero,
        child: ExpansionTile(
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: sender.scanEnabled
                  ? theme.colorScheme.primaryContainer
                  : theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(tokens.radiusControl),
            ),
            child: Icon(
              sender.isRecognizedMerchant ? Icons.store : Icons.email,
              color: sender.scanEnabled
                  ? theme.colorScheme.onPrimaryContainer
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
          title: Text(
            sender.senderDisplayName ?? sender.senderEmail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            sender.senderDomain,
            style: theme.textTheme.bodySmall,
          ),
          trailing: AdaptiveSwitch(
            value: sender.scanEnabled,
            onChanged: (value) => _toggleSenderScan(sender, value),
          ),
          children: [
            Padding(
              padding: EdgeInsets.all(tokens.spaceMd),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _buildStatBox(
                          context,
                          'Emails Processed',
                          sender.totalEmailsProcessed.toString(),
                          Icons.email_outlined,
                        ),
                      ),
                      SizedBox(width: tokens.spaceSm),
                      Expanded(
                        child: _buildStatBox(
                          context,
                          'Transactions',
                          sender.totalTransactionsExtracted.toString(),
                          Icons.receipt_outlined,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: tokens.spaceSm),
                  Row(
                    children: [
                      Expanded(
                        child: _buildStatBox(
                          context,
                          'Avg Confidence',
                          sender.averageConfidence != null
                              ? '${(sender.averageConfidence! * 100).toStringAsFixed(0)}%'
                              : 'N/A',
                          Icons.psychology_outlined,
                        ),
                      ),
                      SizedBox(width: tokens.spaceSm),
                      Expanded(
                        child: _buildStatBox(
                          context,
                          'Last Scan',
                          sender.lastScannedDate != null
                              ? dateFormat.format(sender.lastScannedDate!)
                              : 'Never',
                          Icons.schedule,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: tokens.spaceMd),
                  Row(
                    children: [
                      Expanded(
                        child: AdaptiveButton(
                          onPressed: () => _rescanSender(sender),
                          icon: Icons.refresh,
                          label: 'Rescan',
                          variant: AdaptiveButtonVariant.outlined,
                          expanded: true,
                        ),
                      ),
                      SizedBox(width: tokens.spaceSm),
                      Expanded(
                        child: AdaptiveButton(
                          onPressed: () => _editSenderNotes(context, sender),
                          icon: Icons.edit_note,
                          label: 'Notes',
                          variant: AdaptiveButtonVariant.outlined,
                          expanded: true,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatBox(
    BuildContext context,
    String label,
    String value,
    IconData icon,
  ) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);

    return Container(
      padding: EdgeInsets.all(tokens.spaceSm),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(tokens.radiusSm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                icon,
                size: 14,
                color: theme.colorScheme.onSurfaceVariant,
              ),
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
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  void _toggleSenderScan(
      EmailSenderPreferenceModel sender, bool enabled) async {
    final isar = ref.read(isarProvider);

    await isar.writeTxn(() async {
      sender.scanEnabled = enabled;
      sender.updatedAt = DateTime.now();
      await isar.emailSenderPreferenceModels.put(sender);
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            enabled
                ? 'Enabled scanning for ${sender.senderDomain}'
                : 'Disabled scanning for ${sender.senderDomain}',
          ),
        ),
      );
    }
  }

  void _rescanSender(EmailSenderPreferenceModel sender) async {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Rescanning ${sender.senderDomain}...'),
      ),
    );

    try {
      await ref.read(emailServiceProvider).scanEmails();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Scan complete')),
      );
    } catch (e) {
      debugPrint('Rescan fail: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Fixed-safe: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  Future<void> _editSenderNotes(
      BuildContext context, EmailSenderPreferenceModel sender) async {
    final messenger = ScaffoldMessenger.of(context);
    final saved = await AdaptiveDialog.show<bool>(
      context: context,
      builder: (_) => _EditSenderNotesDialog(sender: sender),
    );
    if (saved == true && mounted) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Notes saved')),
      );
    }
  }

  void _showDryRunDialog(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    BuildContext? loadingDialogContext;

    AdaptiveDialog.show<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        loadingDialogContext = dialogCtx;
        return const AlertDialog(
          icon: Icon(Icons.preview, size: 32),
          title: Text('Dry Run Preview'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'This will preview what would be scanned from your emails '
                'without actually importing anything.',
              ),
              SizedBox(height: 16),
              CircularProgressIndicator.adaptive(),
            ],
          ),
        );
      },
    );

    try {
      final emailService = ref.read(emailServiceProvider);
      final previewResults = await emailService.previewScan(limit: 5);

      if (loadingDialogContext != null && loadingDialogContext!.mounted) {
        Navigator.pop(loadingDialogContext!);
      }
      loadingDialogContext = null;

      if (!context.mounted) return;
      if (previewResults.isEmpty) {
        AdaptiveDialog.show<void>(
          context: context,
          builder: (dialogCtx) => AlertDialog(
            icon: const Icon(Icons.info_outline, size: 32),
            title: const Text('No Results'),
            content: const Text('No new receipt emails found to preview.'),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      } else {
        _showPreviewResults(context, previewResults);
      }
    } catch (e) {
      if (loadingDialogContext != null && loadingDialogContext!.mounted) {
        Navigator.pop(loadingDialogContext!);
      }
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Preview failed: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  void _showPreviewResults(
      BuildContext context, List<TransactionModel> results) {
    final theme = Theme.of(context);
    final fin = FinancialColors.of(context);
    final dateFormat = DateFormat('MMM d, y');

    AdaptiveDialog.show<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Preview Results'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Found ${results.length} potential transactions',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: results.length,
                  itemBuilder: (context, index) {
                    final tx = results[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SurfaceCard(
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          leading: CircleAvatar(
                            child: Text(
                              tx.merchantName.trim().isNotEmpty
                                  ? tx.merchantName.trim()[0].toUpperCase()
                                  : '?',
                            ),
                          ),
                          title: Text(tx.merchantName),
                          subtitle: Text(dateFormat.format(tx.date)),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '\$${tx.amount.toStringAsFixed(2)}',
                                style: AppTheme.tabularStyle(
                                  theme.textTheme.titleMedium,
                                ).copyWith(fontWeight: FontWeight.bold),
                              ),
                              Text(
                                tx.extractionConfidence.name,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: tx.extractionConfidence ==
                                          ConfidenceLevel.high
                                      ? fin.positive
                                      : tx.extractionConfidence ==
                                              ConfidenceLevel.medium
                                          ? fin.warning
                                          : theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _showHelpDialog(BuildContext context) {
    AdaptiveDialog.show<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.help_outline, size: 32),
        title: const Text('Email Scanner Help'),
        content: const SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Per-Sender Controls',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 8),
              Text(
                'Toggle scanning on/off for each email sender individually. '
                'This gives you fine-grained control over which merchants '
                'are tracked.',
              ),
              SizedBox(height: 16),
              Text(
                'Statistics',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 8),
              Text(
                '• Emails Processed: Total emails scanned\n'
                '• Transactions: Successfully extracted receipts\n'
                '• Avg Confidence: Average extraction quality\n'
                '• Last Scan: Most recent scan date',
              ),
              SizedBox(height: 16),
              Text(
                'Dry Run',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 8),
              Text(
                'Preview what would be scanned without actually importing. '
                'Useful for testing your settings.',
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Got It'),
          ),
        ],
      ),
    );
  }
}

class _EditSenderNotesDialog extends ConsumerStatefulWidget {
  final EmailSenderPreferenceModel sender;

  const _EditSenderNotesDialog({required this.sender});

  @override
  ConsumerState<_EditSenderNotesDialog> createState() =>
      _EditSenderNotesDialogState();
}

class _EditSenderNotesDialogState
    extends ConsumerState<_EditSenderNotesDialog> {
  late final TextEditingController _controller;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.sender.userNotes);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      final isar = ref.read(isarProvider);
      await isar.writeTxn(() async {
        widget.sender.userNotes =
            _controller.text.isEmpty ? null : _controller.text;
        widget.sender.updatedAt = DateTime.now();
        await isar.emailSenderPreferenceModels.put(widget.sender);
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      debugPrint('Save notes fail: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save notes: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit Notes'),
      content: TextField(
        controller: _controller,
        enabled: !_isSaving,
        decoration: const InputDecoration(
          labelText: 'Notes',
          hintText: 'Add notes about this sender...',
        ),
        maxLines: 3,
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _save,
          child: _isSaving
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

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/presentation/providers/email_provider.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/empty_state.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/services/auth_service.dart';

class ManageAccountsScreen extends ConsumerStatefulWidget {
  const ManageAccountsScreen({super.key});

  @override
  ConsumerState<ManageAccountsScreen> createState() =>
      _ManageAccountsScreenState();
}

class _ManageAccountsScreenState extends ConsumerState<ManageAccountsScreen> {
  final Map<String, DateTime?> _syncTimes = {};
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSyncTimes();
  }

  Future<void> _loadSyncTimes() async {
    final authService = ref.read(authServiceProvider.notifier);
    final emails = authService.connectedEmails;

    for (final email in emails) {
      final time = await authService.getLastSyncTime(email);
      _syncTimes[email] = time;
    }

    if (mounted) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _resyncAccount(String email) async {
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Syncing $email...')),
      );

      await ref.read(emailServiceProvider).scanAccount(email);

      final now = DateTime.now();
      await ref.read(authServiceProvider.notifier).setLastSyncTime(email, now);

      if (mounted) {
        setState(() {
          _syncTimes[email] = now;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sync complete for $email')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sync failed: $e')),
        );
      }
    }
  }

  Future<void> _disconnectAccount(String email) async {
    final confirmed = await AdaptiveDialog.confirm(
      context,
      title: 'Disconnect Account?',
      message:
          'Are you sure you want to disconnect $email? This will not delete your transactions, only stop future email receipt scans.',
      confirmLabel: 'Disconnect',
      destructive: true,
    );

    if (confirmed) {
      await ref.read(authServiceProvider.notifier).signOut();
      await _loadSyncTimes();
    }
  }

  Future<void> _addAccount() async {
    try {
      await ref.read(authServiceProvider.notifier).signInWithGoogle();
      await _loadSyncTimes();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to add account: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(authServiceProvider);
    final emails = ref.watch(authServiceProvider.notifier).connectedEmails;
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final isApple = AppTheme.isCupertinoPlatform(context);
    final bottomSafe = MediaQuery.paddingOf(context).bottom;

    return AdaptiveScaffold(
      appBar: AdaptiveAppBar(
        title: 'Manage Accounts',
        actions: isApple
            ? [
                IconButton(
                  icon: const Icon(Icons.add),
                  tooltip: 'Add Account',
                  onPressed: _addAccount,
                ),
              ]
            : null,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator.adaptive())
          : emails.isEmpty
              ? EmptyState(
                  icon: Icons.mail_outline,
                  title: 'No accounts connected',
                  message:
                      'Connect an email account to scan receipts locally.',
                  action: AdaptiveButton(
                    label: 'Connect My First Account',
                    icon: Icons.add,
                    onPressed: _addAccount,
                  ),
                )
              : ListView.separated(
                  padding: EdgeInsets.fromLTRB(
                    tokens.spaceMd,
                    tokens.spaceMd,
                    tokens.spaceMd,
                    isApple ? tokens.spaceLg + bottomSafe : 96 + bottomSafe,
                  ),
                  itemCount: emails.length,
                  separatorBuilder: (_, _) => SizedBox(height: tokens.spaceMd),
                  itemBuilder: (context, index) {
                    final email = emails[index];
                    final syncTime = _syncTimes[email];

                    return SurfaceCard(
                      padding: EdgeInsets.all(tokens.spaceMd),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primaryContainer,
                                  borderRadius: BorderRadius.circular(
                                    tokens.radiusControl,
                                  ),
                                ),
                                child: Icon(
                                  Icons.email_outlined,
                                  color: theme.colorScheme.onPrimaryContainer,
                                ),
                              ),
                              SizedBox(width: tokens.spaceMd),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      email,
                                      style: theme.textTheme.titleMedium,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      syncTime != null
                                          ? 'Last synced: ${DateFormat.yMMMd().add_jm().format(syncTime)}'
                                          : 'Never synced',
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: tokens.spaceMd),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              AdaptiveButton(
                                label: 'Disconnect',
                                icon: Icons.link_off,
                                variant: AdaptiveButtonVariant.destructive,
                                onPressed: () => _disconnectAccount(email),
                              ),
                              SizedBox(width: tokens.spaceSm),
                              AdaptiveButton(
                                label: 'Sync Now',
                                icon: Icons.sync,
                                onPressed: () => _resyncAccount(email),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
      androidFloatingActionButton: FloatingActionButton.extended(
        onPressed: _addAccount,
        icon: const Icon(Icons.add),
        label: const Text('Add Account'),
      ),
    );
  }
}

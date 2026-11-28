import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/backup_provider.dart';
import 'package:pennypilot/src/presentation/providers/privacy_provider.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/services/auth_service.dart';
import 'package:pennypilot/src/services/secure_storage_service.dart';

class PrivacySecurityScreen extends ConsumerWidget {
  const PrivacySecurityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final fin = FinancialColors.of(context);
    final privacyService = ref.watch(privacyServiceProvider);
    final backupService = ref.watch(backupServiceProvider);
    final l10n = AppLocalizations.of(context)!;

    final isLocalOnly = ref.watch(isLocalOnlyModeProvider);
    final isBiometric = ref.watch(isBiometricEnabledProvider);

    return Scaffold(
      appBar: AdaptiveAppBar(title: l10n.privacySecurity),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
            16, 12, 16, 32 + MediaQuery.paddingOf(context).bottom),
        children: [
          _buildSectionHeader(context, l10n.securitySection),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                ref.watch(canCheckBiometricsProvider).when(
                      data: (canDoBiometrics) => AdaptiveSwitchTile(
                        leading: Icon(Icons.fingerprint,
                            color: theme.colorScheme.primary),
                        title: l10n.biometricLock,
                        subtitle: canDoBiometrics
                            ? l10n.biometricLockAvailableSubtitle
                            : l10n.biometricLockUnavailableSubtitle,
                        value: isBiometric,
                        onChanged: canDoBiometrics
                            ? (value) async {
                                try {
                                  if (value) {
                                    final success =
                                        await privacyService.authenticate();
                                    if (!success) return;
                                  }
                                  await privacyService
                                      .setBiometricEnabled(value);
                                  ref
                                      .read(isBiometricEnabledProvider.notifier)
                                      .state = value;
                                } catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                          content: Text(
                                              'Biometric setup failed: $e')),
                                    );
                                  }
                                }
                              }
                            : null,
                      ),
                      loading: () => AdaptiveSwitchTile(
                        leading: Icon(Icons.fingerprint,
                            color: theme.colorScheme.primary),
                        title: l10n.biometricLock,
                        subtitle: l10n.biometricLockUnavailableSubtitle,
                        value: isBiometric,
                        onChanged: null,
                      ),
                      error: (_, _) => AdaptiveSwitchTile(
                        leading: Icon(Icons.fingerprint,
                            color: theme.colorScheme.primary),
                        title: l10n.biometricLock,
                        subtitle: l10n.biometricLockUnavailableSubtitle,
                        value: isBiometric,
                        onChanged: null,
                      ),
                    ),
                const Divider(height: 1, indent: 56),
                AdaptiveSwitchTile(
                  leading:
                      Icon(Icons.cloud_off, color: theme.colorScheme.primary),
                  title: l10n.localOnlyMode,
                  subtitle: l10n.localOnlyModeSubtitle,
                  value: isLocalOnly,
                  onChanged: (value) async {
                    try {
                      await privacyService.setLocalOnlyMode(value);
                      ref.read(isLocalOnlyModeProvider.notifier).state = value;
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Update failed: $e')),
                        );
                      }
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _buildSectionHeader(context, l10n.dataManagementSection),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              leading: Icon(Icons.table_chart_outlined,
                  color: theme.colorScheme.primary),
              title: Text(l10n.exportCsv),
              subtitle: Text(l10n.exportCsvSubtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                try {
                  await backupService.exportToCsv();
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('CSV export failed: $e')),
                    );
                  }
                }
              },
            ),
          ),
          const SizedBox(height: 20),
          _buildSectionHeader(context, l10n.dangerZone, isError: true),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              leading: Icon(Icons.delete_forever_outlined, color: fin.negative),
              title: Text(
                l10n.nuclearWipe,
                style: TextStyle(
                  color: fin.negative,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(l10n.nuclearWipeSubtitle),
              onTap: () => _showWipeConfirmation(context, ref),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(
    BuildContext context,
    String title, {
    bool isError = false,
  }) {
    final fin = FinancialColors.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Text(
        title,
        style: theme.textTheme.labelLarge?.copyWith(
          color: isError ? fin.negative : theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Future<void> _showWipeConfirmation(
      BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await AdaptiveDialog.confirm(
      context,
      title: l10n.wipeConfirmTitle,
      message: l10n.wipeConfirmBody,
      cancelLabel: l10n.wipeCancel,
      confirmLabel: l10n.wipeConfirmAction,
      destructive: true,
    );
    if (!confirmed) return;

    try {
      await ref.read(backupServiceProvider).nuclearWipe();
      await ref.read(authServiceProvider.notifier).signOut();
      await ref.read(privacyServiceProvider).resetPrivacySettings();
      ref.read(isLocalOnlyModeProvider.notifier).state = false;
      ref.read(isBiometricEnabledProvider.notifier).state = false;
      ref.read(isSensitiveDataMaskedProvider.notifier).state = false;
      await ref.read(appStateProvider.notifier).factoryResetAppState();
      await ref.read(secureStorageServiceProvider.notifier).deleteAll();
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.wipeSuccessMessage)),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Wipe failed: $e')),
      );
    }
  }
}

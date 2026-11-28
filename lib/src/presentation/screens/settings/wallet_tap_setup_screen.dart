import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/services/wallet_tap_service.dart';

class WalletTapSetupScreen extends ConsumerStatefulWidget {
  const WalletTapSetupScreen({super.key});

  @override
  ConsumerState<WalletTapSetupScreen> createState() =>
      _WalletTapSetupScreenState();
}

class _WalletTapSetupScreenState extends ConsumerState<WalletTapSetupScreen>
    with WidgetsBindingObserver {
  AndroidWalletStatus _androidStatus = const AndroidWalletStatus(
    notificationAccessGranted: false,
    postNotificationsGranted: false,
    overlayGranted: false,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshAndroidStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshAndroidStatus();
    }
  }

  Future<void> _refreshAndroidStatus() async {
    final status =
        await ref.read(walletTapServiceProvider).getAndroidStatus();
    if (mounted) {
      setState(() => _androidStatus = status);
    }
  }

  Future<void> _copyTemplate(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Copied $label URL template')),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final walletService = ref.watch(walletTapServiceProvider);
    final symbol =
        CurrencyInfo.getSymbol(ref.watch(appStateProvider).currencyCode);
    final isAndroid = !kIsWeb && Platform.isAndroid;
    final isIos = AppTheme.isCupertinoPlatform(context) || (!kIsWeb && Platform.isIOS);

    final iosCard = SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Apple Pay (iOS Shortcuts Automation)',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            isIos
                ? 'Trigger a confirmation popup automatically on every Apple Pay tap:'
                : 'On iPhone / Apple Watch, Apple Shortcuts natively triggers on every Apple Pay tap:',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            '1. Open Shortcuts -> Automation -> + -> Transaction.\n'
            '2. Choose your cards and select "Run Immediately".\n'
            '3. URL Encode [Merchant], then open:\n'
            '   pennypilot://quick-add?amount=[Amount]&merchant=[Merchant]&card=[Card]&source=apple_pay',
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(tokens.radiusControl),
              border: Border.all(color: fin.hairlineBorder),
            ),
            child: SelectableText(
              WalletTapService.appleShortcutTemplate,
              style: theme.textTheme.labelSmall
                  ?.copyWith(fontFamily: 'monospace'),
            ),
          ),
          const SizedBox(height: 12),
          AdaptiveButton(
            variant: AdaptiveButtonVariant.outlined,
            icon: Icons.copy,
            label: 'Copy Shortcut URL Template',
            onPressed: () => _copyTemplate(
              WalletTapService.appleShortcutTemplate,
              'Apple Shortcut',
            ),
          ),
        ],
      ),
    );

    final androidCard = SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Google Wallet / Android Tap Capture',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Reads local Google Wallet / Google Pay tap notifications on-device (still zero bank login):',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          AdaptiveSwitchTile(
            contentPadding: EdgeInsets.zero,
            title: 'Auto-capture Google Wallet notifications',
            subtitle: 'Parses tap notifications and fires a confirmation popup',
            value: walletService.androidAutoCaptureEnabled,
            onChanged: (val) async {
              await walletService.setAndroidAutoCaptureEnabled(val);
              if (val && isAndroid) {
                if (!_androidStatus.postNotificationsGranted) {
                  await walletService.requestAndroidNotificationPermission();
                }
                if (!_androidStatus.notificationAccessGranted) {
                  await walletService.openAndroidNotificationAccessSettings();
                }
                await _refreshAndroidStatus();
              }
            },
          ),
          AdaptiveSwitchTile(
            contentPadding: EdgeInsets.zero,
            title: 'Also watch Samsung Wallet taps',
            value: walletService.includeSamsungWallet,
            onChanged: walletService.setIncludeSamsungWallet,
          ),
          AdaptiveSwitchTile(
            contentPadding: EdgeInsets.zero,
            title: 'Auto-open popup screen on tap',
            subtitle: isAndroid && _androidStatus.overlayGranted
                ? 'Display over other apps granted — opens automatically'
                : 'Requires Display over other apps (falls back to heads-up alert)',
            value: walletService.androidAutoOpenOverlayEnabled,
            onChanged: (val) async {
              await walletService.setAndroidAutoOpenOverlayEnabled(val);
              if (val && isAndroid && !_androidStatus.overlayGranted) {
                await walletService.openAndroidOverlaySettings();
                await _refreshAndroidStatus();
              }
            },
          ),
          if (isAndroid) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _StatusActionChip(
                  label: _androidStatus.notificationAccessGranted
                      ? 'Notification Access: ON'
                      : 'Grant Notification Access',
                  granted: _androidStatus.notificationAccessGranted,
                  onTap: () => walletService.openAndroidNotificationAccessSettings(),
                ),
                _StatusActionChip(
                  label: _androidStatus.postNotificationsGranted
                      ? 'Heads-Up Alerts: ON'
                      : 'Allow Notifications',
                  granted: _androidStatus.postNotificationsGranted,
                  onTap: () async {
                    await walletService.requestAndroidNotificationPermission();
                    await _refreshAndroidStatus();
                  },
                ),
                _StatusActionChip(
                  label: _androidStatus.overlayGranted
                      ? 'Auto-Open Overlay: ON'
                      : 'Allow Auto-Open Popup',
                  granted: _androidStatus.overlayGranted,
                  onTap: () => walletService.openAndroidOverlaySettings(),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          AdaptiveButton(
            variant: AdaptiveButtonVariant.outlined,
            icon: Icons.copy,
            label: 'Copy Android URL Template',
            onPressed: () => _copyTemplate(
              WalletTapService.googleTemplate,
              'Google / Tasker',
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      appBar: AdaptiveAppBar(
        title: isIos ? 'Apple Pay Popups' : 'Google Wallet Popups',
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
            16, 12, 16, 32 + MediaQuery.paddingOf(context).bottom),
        children: [
          SurfaceCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.contactless_outlined,
                        color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Instant Tap Confirmation • No Bank Link',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Every wallet tap opens a pre-filled confirmation sheet with merchant, amount, category, and matching local card — 100% offline without connecting any bank login.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    AdaptiveButton(
                      icon: Icons.play_arrow,
                      label: 'Test Tap Popup',
                      onPressed: () {
                        walletService.triggerSimulatedTap(
                          amount: 14.25,
                          merchant: 'Chipotle',
                          source: isIos ? 'apple_pay' : 'google_wallet',
                        );
                      },
                    ),
                    if (isAndroid)
                      AdaptiveButton(
                        variant: AdaptiveButtonVariant.outlined,
                        icon: Icons.notifications_active_outlined,
                        label: 'Test Android Alert',
                        onPressed: () async {
                          final ok = await walletService
                              .testAndroidWalletNotification();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                SnackBar(
                                  content: Text(
                                    ok
                                        ? 'Sent test Google Wallet notification.'
                                        : 'Enable Android notifications first.',
                                  ),
                                ),
                              );
                          }
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: AdaptiveSwitchTile(
              title: 'Auto-save silently instead of popup',
              subtitle:
                  'Off (recommended): confirm each tap. On: log immediately.',
              value: walletService.autoSaveEnabled,
              onChanged: walletService.setAutoSaveEnabled,
            ),
          ),
          const SizedBox(height: 16),
          if (isIos) iosCard else androidCard,
          const SizedBox(height: 12),
          Theme(
            data: theme.copyWith(dividerColor: Colors.transparent),
            child: SurfaceCard(
              padding: EdgeInsets.zero,
              child: ExpansionTile(
                title: Text(
                  isIos
                      ? 'Other Platform: Google Wallet on Android'
                      : 'Other Platform: Apple Pay on iPhone',
                  style: theme.textTheme.titleSmall,
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: isIos
                        ? Text(
                            'Android catches Google Wallet notifications natively via NotificationListenerService or ${WalletTapService.googleTemplate}',
                            style: theme.textTheme.bodySmall,
                          )
                        : Text(
                            'iPhone uses Apple Shortcuts -> Automation -> Transaction -> Open URL:\n${WalletTapService.appleShortcutTemplate}',
                            style: theme.textTheme.bodySmall,
                          ),
                  ),
                ],
              ),
            ),
          ),
          if (walletService.recentHistory.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              'Recent Tap Triggers (${walletService.recentHistory.length})',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            SurfaceCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: walletService.recentHistory.take(5).map((tap) {
                  return ListTile(
                    leading: const Icon(Icons.contactless_outlined),
                    title: Text(tap.merchant),
                    subtitle: Text(
                      '${tap.sourceDisplayLabel} • ${DateFormat.jm().format(tap.receivedAt)}'
                      '${tap.cardHint != null ? ' • ${tap.cardHint}' : ''}',
                    ),
                    trailing: Text(
                      tap.amount != null
                          ? '$symbol${tap.amount!.toStringAsFixed(2)}'
                          : '?',
                      style: AppTheme.tabularStyle(theme.textTheme.titleSmall),
                    ),
                    onTap: () =>
                        walletService.handleIncomingUrlString(tap.rawUri),
                  );
                }).toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusActionChip extends StatelessWidget {
  final String label;
  final bool granted;
  final VoidCallback onTap;

  const _StatusActionChip({
    required this.label,
    required this.granted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fin = FinancialColors.of(context);
    return ActionChip(
      avatar: Icon(
        granted ? Icons.check_circle : Icons.settings_outlined,
        size: 16,
        color: granted ? fin.positive : null,
      ),
      label: Text(label),
      onPressed: onTap,
    );
  }
}

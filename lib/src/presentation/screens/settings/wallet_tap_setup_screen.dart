import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Copied $label URL template')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final walletService = ref.watch(walletTapServiceProvider);
    final symbol =
        CurrencyInfo.getSymbol(ref.watch(appStateProvider).currencyCode);
    final isAndroid = !kIsWeb && Platform.isAndroid;
    final isIos = !kIsWeb && Platform.isIOS;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Apple Pay & Google Wallet Popups'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 48),
        children: [
          Card(
            elevation: 0,
            color: theme.colorScheme.primaryContainer.withAlpha(90),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.contactless, color: theme.colorScheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Instant Purchase Popup • No Bank App Link',
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'When you pay with Apple Pay or Google Wallet, PennyPilot opens a pre-filled confirmation popup with merchant, amount, category, and matching local card — completely offline without connecting any bank login.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () {
                          walletService.triggerSimulatedTap(
                            amount: 14.25,
                            merchant: 'Chipotle',
                            source: isAndroid ? 'google_wallet' : 'apple_pay',
                          );
                        },
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Test Tap Popup'),
                      ),
                      if (isAndroid)
                        OutlinedButton.icon(
                          onPressed: () async {
                            final ok = await walletService
                                .testAndroidWalletNotification();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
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
                          icon: const Icon(Icons.notifications_active_outlined),
                          label: const Text('Test Android Alert'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          SwitchListTile(
            title: const Text('Auto-save silently instead of popup'),
            subtitle: const Text(
              'OFF (recommended): Always show pre-filled popup to confirm.\n'
              'ON: Save tap-to-pay URLs silently in the background.',
            ),
            value: walletService.autoSaveEnabled,
            onChanged: walletService.setAutoSaveEnabled,
          ),
          const Divider(height: 28),
          Text(
            'Apple Pay (iOS Shortcuts Automation)',
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Card(
            elevation: 0,
            color: theme.colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(
                color: theme.colorScheme.outlineVariant.withAlpha(64),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isIos
                        ? 'Your iPhone has a built-in Transaction automation trigger in Apple Shortcuts:'
                        : 'On iPhone / Apple Watch, Apple Shortcuts natively triggers on every Apple Pay tap:',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    '1. Open the Apple Shortcuts app -> Automation -> + -> Transaction.\n'
                    '2. Select your cards/passes (or Any Card) & select "Run Immediately".\n'
                    '3. Add action: URL Encode (Merchant) -> Text/URL:\n'
                    '   pennypilot://quick-add?amount=[Amount]&merchant=[Merchant]&card=[Card or Pass]&source=apple_pay\n'
                    '4. Add action: "Open URLs" -> choose that URL.\n'
                    'Every Apple Pay tap now pops open PennyPilot pre-filled in 1 tap!',
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SelectableText(
                      WalletTapService.appleShortcutTemplate,
                      style: theme.textTheme.labelSmall
                          ?.copyWith(fontFamily: 'monospace'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => _copyTemplate(
                      WalletTapService.appleShortcutTemplate,
                      'Apple Shortcut',
                    ),
                    icon: const Icon(Icons.copy, size: 18),
                    label: const Text('Copy Apple Shortcut URL Template'),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 28),
          Text(
            'Google Wallet / Android Tap Capture',
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Card(
            elevation: 0,
            color: theme.colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(
                color: theme.colorScheme.outlineVariant.withAlpha(64),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Android catches Google Wallet / Google Pay tap notifications locally on your phone (or triggers via Tasker / MacroDroid / Samsung Modes & Routines) — still zero bank app login:',
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto-capture Google Wallet notifications'),
                    subtitle: const Text(
                      'Parses local Wallet tap alerts and pops a confirmation alert',
                    ),
                    value: walletService.androidAutoCaptureEnabled,
                    onChanged: (val) async {
                      await walletService.setAndroidAutoCaptureEnabled(val);
                      if (val && isAndroid) {
                        if (!_androidStatus.postNotificationsGranted) {
                          await walletService
                              .requestAndroidNotificationPermission();
                        }
                        if (!_androidStatus.notificationAccessGranted) {
                          await walletService
                              .openAndroidNotificationAccessSettings();
                        }
                        await _refreshAndroidStatus();
                      }
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Also watch Samsung Wallet taps'),
                    value: walletService.includeSamsungWallet,
                    onChanged: walletService.setIncludeSamsungWallet,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto-open popup screen on tap'),
                    subtitle: Text(
                      isAndroid && _androidStatus.overlayGranted
                          ? 'Display over apps granted — popup opens automatically'
                          : 'Requires "Display over other apps" permission (otherwise shows high-priority heads-up notification)',
                    ),
                    value: walletService.androidAutoOpenOverlayEnabled,
                    onChanged: (val) async {
                      await walletService
                          .setAndroidAutoOpenOverlayEnabled(val);
                      if (val && isAndroid && !_androidStatus.overlayGranted) {
                        await walletService.openAndroidOverlaySettings();
                        await _refreshAndroidStatus();
                      }
                    },
                  ),
                  if (isAndroid) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _StatusActionChip(
                          label: _androidStatus.notificationAccessGranted
                              ? 'Notification Access: ON'
                              : 'Grant Notification Access',
                          granted: _androidStatus.notificationAccessGranted,
                          onTap: () async {
                            await walletService
                                .openAndroidNotificationAccessSettings();
                          },
                        ),
                        _StatusActionChip(
                          label: _androidStatus.postNotificationsGranted
                              ? 'Heads-Up Alerts: ON'
                              : 'Allow Notifications',
                          granted: _androidStatus.postNotificationsGranted,
                          onTap: () async {
                            await walletService
                                .requestAndroidNotificationPermission();
                            await _refreshAndroidStatus();
                          },
                        ),
                        _StatusActionChip(
                          label: _androidStatus.overlayGranted
                              ? 'Auto-Open Overlay: ON'
                              : 'Allow Auto-Open Popup',
                          granted: _androidStatus.overlayGranted,
                          onTap: () async {
                            await walletService.openAndroidOverlaySettings();
                          },
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => _copyTemplate(
                      WalletTapService.googleTemplate,
                      'Google / Tasker',
                    ),
                    icon: const Icon(Icons.copy, size: 18),
                    label: const Text('Copy Android Automation URL Template'),
                  ),
                ],
              ),
            ),
          ),
          if (walletService.recentHistory.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              'Recent Tap Triggers (${walletService.recentHistory.length})',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            ...walletService.recentHistory.take(5).map(
                  (tap) => ListTile(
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
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onTap: () => walletService.handleIncomingUrlString(tap.rawUri),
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
    return ActionChip(
      avatar: Icon(
        granted ? Icons.check_circle : Icons.settings_outlined,
        size: 16,
        color: granted ? Colors.green.shade700 : null,
      ),
      label: Text(label),
      onPressed: onTap,
    );
  }
}

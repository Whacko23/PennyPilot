import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:go_router/go_router.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/presentation/screens/dashboard/overview_tab.dart';
import 'package:pennypilot/src/presentation/screens/transactions/transactions_screen.dart';
import 'package:pennypilot/src/presentation/screens/subscriptions/subscriptions_screen.dart';
import 'package:pennypilot/src/presentation/screens/insights/insights_screen.dart';
import 'package:pennypilot/src/presentation/screens/settings/settings_screen.dart';
import 'package:pennypilot/src/presentation/screens/onboarding/welcome_screen.dart';
import 'package:pennypilot/src/presentation/screens/onboarding/onboarding_screen.dart';
import 'package:pennypilot/src/presentation/screens/auth/connect_email_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/add_transaction_sheet.dart';
import 'package:pennypilot/src/presentation/screens/subscriptions/add_subscription_sheet.dart';
import 'package:pennypilot/src/presentation/screens/transactions/receipt_scan_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/bank_statement_import_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/products_list_screen.dart';
import 'package:pennypilot/src/presentation/screens/accounts/accounts_debt_screen.dart';
import 'package:pennypilot/src/presentation/screens/assistant/assistant_screen.dart';
import 'package:pennypilot/src/presentation/screens/budgets/budgets_screen.dart';
import 'package:pennypilot/src/presentation/screens/settings/wallet_tap_setup_screen.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/status_dialogs.dart';
import 'package:pennypilot/src/presentation/providers/email_provider.dart';
import 'package:pennypilot/src/presentation/screens/subscriptions/subscription_intelligence_dashboard.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';

part 'navigation_provider.g.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();
final shellNavigatorKey = GlobalKey<NavigatorState>();

@riverpod
GoRouter router(RouterRef ref) {
  var activeTabIndex = 0;
  var tabSlideDirection = 0.0;

  Page<void> buildTabPage(
    BuildContext context,
    GoRouterState state,
    int tabIndex,
    Widget child,
  ) {
    if (tabIndex != activeTabIndex) {
      tabSlideDirection = tabIndex > activeTabIndex ? 1.0 : -1.0;
      activeTabIndex = tabIndex;
    } else {
      tabSlideDirection = 0.0;
    }
    final duration = AppMotion.duration(context, AppMotion.fast);
    return CustomTransitionPage<void>(
      key: state.pageKey,
      child: child,
      transitionDuration: duration,
      reverseTransitionDuration: duration,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final isOutgoing =
            secondaryAnimation.status != AnimationStatus.dismissed;
        final slideOffset = isOutgoing
            ? Tween<Offset>(
                begin: Offset.zero,
                end: Offset(-0.2 * tabSlideDirection, 0.0),
              ).animate(
                CurvedAnimation(
                  parent: secondaryAnimation,
                  curve: AppMotion.easeOut,
                ),
              )
            : Tween<Offset>(
                begin: Offset(0.2 * tabSlideDirection, 0.0),
                end: Offset.zero,
              ).animate(
                CurvedAnimation(
                  parent: animation,
                  curve: AppMotion.easeOut,
                ),
              );
        final fade = isOutgoing
            ? Tween<double>(begin: 1.0, end: 0.0).animate(secondaryAnimation)
            : Tween<double>(begin: 0.0, end: 1.0).animate(animation);
        return SlideTransition(
          position: slideOffset,
          child: FadeTransition(opacity: fade, child: child),
        );
      },
    );
  }

  return GoRouter(
    initialLocation: '/',
    navigatorKey: rootNavigatorKey,
    redirect: (context, state) {
      final appState = ref.read(appStateProvider);
      final isOnboarding = state.matchedLocation == '/' ||
          state.matchedLocation == '/onboarding';

      if (appState.hasCompletedOnboarding) {
        if (isOnboarding) return '/dashboard';
      } else {
        if (!isOnboarding) return '/';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const WelcomeScreen(),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const OnboardingScreen(),
      ),
      ShellRoute(
        navigatorKey: shellNavigatorKey,
        builder: (context, state, child) {
          return DashboardShell(child: child);
        },
        routes: [
          GoRoute(
            path: '/dashboard',
            pageBuilder: (context, state) =>
                buildTabPage(context, state, 0, const OverviewTab()),
          ),
          GoRoute(
            path: '/connect-email',
            builder: (context, state) => const ConnectEmailScreen(),
          ),
          GoRoute(
            path: '/transactions',
            pageBuilder: (context, state) =>
                buildTabPage(context, state, 1, const TransactionsScreen()),
          ),
          GoRoute(
            path: '/subscriptions',
            pageBuilder: (context, state) =>
                buildTabPage(context, state, 2, const SubscriptionsScreen()),
          ),
          GoRoute(
            path: '/insights',
            builder: (context, state) => const InsightsScreen(),
          ),
          GoRoute(
            path: '/intelligence',
            builder: (context, state) =>
                const SubscriptionIntelligenceDashboard(),
          ),
          GoRoute(
            path: '/assistant',
            pageBuilder: (context, state) =>
                buildTabPage(context, state, 3, const AssistantScreen()),
          ),
        ],
      ),
      GoRoute(
        path: '/settings',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/budgets',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const BudgetsScreen(),
      ),
      GoRoute(
        path: '/wallet-tap',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const WalletTapSetupScreen(),
      ),
    ],
  );
}

class DashboardShell extends ConsumerWidget {
  final Widget child;
  const DashboardShell({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final selectedIndex = _calculateSelectedIndex(context);

    final destinations = [
      AdaptiveNavDestination(
        label: l10n.overview,
        materialIcon: Icons.grid_view_outlined,
        materialSelectedIcon: Icons.grid_view_rounded,
        sfSymbol: 'rectangle.grid.2x2',
        sfSelectedSymbol: 'rectangle.grid.2x2.fill',
      ),
      AdaptiveNavDestination(
        label: l10n.transactions,
        materialIcon: Icons.receipt_long_outlined,
        materialSelectedIcon: Icons.receipt_long,
        sfSymbol: 'list.bullet.rectangle',
        sfSelectedSymbol: 'list.bullet.rectangle.fill',
      ),
      AdaptiveNavDestination(
        label: l10n.subs,
        materialIcon: Icons.event_repeat_outlined,
        materialSelectedIcon: Icons.event_repeat,
        sfSymbol: 'repeat.circle',
        sfSelectedSymbol: 'repeat.circle.fill',
      ),
      const AdaptiveNavDestination(
        label: 'Assistant',
        materialIcon: Icons.auto_awesome_outlined,
        materialSelectedIcon: Icons.auto_awesome,
        sfSymbol: 'sparkles',
        sfSelectedSymbol: 'sparkles',
      ),
    ];

    return AdaptiveScaffold(
      body: child,
      destinations: destinations,
      selectedIndex: selectedIndex,
      onDestinationSelected: (index) => _onItemTapped(index, context),
      androidFloatingActionButton: selectedIndex < 3
          ? FloatingActionButton(
              tooltip: 'Quick actions',
              onPressed: () => showQuickActionsMenu(context, ref),
              child: const Icon(Icons.add),
            )
          : null,
    );
  }

  static int _calculateSelectedIndex(BuildContext context) {
    final String location = GoRouterState.of(context).uri.path;
    if (location.startsWith('/dashboard')) return 0;
    if (location.startsWith('/transactions') ||
        location.startsWith('/insights')) {
      return 1;
    }
    if (location.startsWith('/subscriptions') ||
        location.startsWith('/intelligence')) {
      return 2;
    }
    if (location.startsWith('/assistant')) return 3;
    return 0;
  }

  void _onItemTapped(int index, BuildContext context) {
    switch (index) {
      case 0:
        context.go('/dashboard');
        break;
      case 1:
        context.go('/transactions');
        break;
      case 2:
        context.go('/subscriptions');
        break;
      case 3:
        context.go('/assistant');
        break;
    }
  }
}

/// Shared structured Quick Actions sheet usable from Android FAB or iOS toolbar button.
Future<void> showQuickActionsMenu(BuildContext parentContext, WidgetRef ref) {
  final l10n = AppLocalizations.of(parentContext)!;
  final theme = Theme.of(parentContext);
  final tokens = AppTokens.of(parentContext);
  final fin = FinancialColors.of(parentContext);

  return AdaptiveSheet.show<void>(
    context: parentContext,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          tokens.spaceLg,
          tokens.spaceXs,
          tokens.spaceLg,
          tokens.spaceXl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Quick Actions', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _QuickActionTile(
                    icon: Icons.add_card_outlined,
                    label: l10n.addEntry,
                    color: theme.colorScheme.primary,
                    onTap: () {
                      Navigator.pop(sheetContext);
                      AdaptiveSheet.show<void>(
                        context: parentContext,
                        builder: (_) => const AddTransactionSheet(),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _QuickActionTile(
                    icon: Icons.document_scanner_outlined,
                    label: l10n.scanReceipt,
                    color: theme.colorScheme.secondary,
                    onTap: () {
                      Navigator.pop(sheetContext);
                      Navigator.of(parentContext, rootNavigator: true).push(
                        MaterialPageRoute(
                          builder: (_) => const ReceiptScanScreen(),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _QuickActionTile(
                    icon: Icons.upload_file_outlined,
                    label: 'Import Statement',
                    color: fin.transfer,
                    onTap: () {
                      Navigator.pop(sheetContext);
                      Navigator.of(parentContext, rootNavigator: true).push(
                        MaterialPageRoute(
                          builder: (_) => const BankStatementImportScreen(),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _QuickActionTile(
                    icon: Icons.event_repeat_outlined,
                    label: l10n.addSubscription,
                    color: fin.positive,
                    onTap: () {
                      Navigator.pop(sheetContext);
                      AdaptiveSheet.show<void>(
                        context: parentContext,
                        builder: (_) => const AddSubscriptionSheet(),
                      );
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              'Plan & Capture',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            DecoratedBox(
              decoration: BoxDecoration(
                color: fin.surfaceCard,
                borderRadius: BorderRadius.circular(tokens.radiusCard),
                border: Border.all(color: fin.hairlineBorder),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: const Icon(Icons.account_balance_wallet_outlined),
                    title: const Text('Accounts, Family Debt & APR'),
                    subtitle: const Text('Balances, savings goals & payoff plan'),
                    trailing: const Icon(Icons.chevron_right, size: 18),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      Navigator.of(parentContext, rootNavigator: true).push(
                        MaterialPageRoute(
                          builder: (_) => const AccountsDebtScreen(),
                        ),
                      );
                    },
                  ),
                  const Divider(height: 1, indent: 56),
                  ListTile(
                    leading: const Icon(Icons.pie_chart_outline),
                    title: const Text('Budgets & Category Limits'),
                    subtitle: const Text('Monthly cap, rollovers & alerts'),
                    trailing: const Icon(Icons.chevron_right, size: 18),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      parentContext.push('/budgets');
                    },
                  ),
                  const Divider(height: 1, indent: 56),
                  ListTile(
                    leading: const Icon(Icons.contactless_outlined),
                    title: Text(
                      AppTheme.isCupertinoPlatform(parentContext)
                          ? 'Apple Pay Shortcut Popups'
                          : 'Google Wallet & Tap Popups',
                    ),
                    subtitle: const Text('Instant local tap confirmation'),
                    trailing: const Icon(Icons.chevron_right, size: 18),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      parentContext.push('/wallet-tap');
                    },
                  ),
                  const Divider(height: 1, indent: 56),
                  ListTile(
                    leading: const Icon(Icons.shopping_bag_outlined),
                    title: const Text('Product Lists'),
                    subtitle: const Text('Itemized receipts, prices & UPCs'),
                    trailing: const Icon(Icons.chevron_right, size: 18),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      Navigator.of(parentContext, rootNavigator: true).push(
                        MaterialPageRoute(
                          builder: (_) => const ProductsListScreen(),
                        ),
                      );
                    },
                  ),
                  const Divider(height: 1, indent: 56),
                  ListTile(
                    leading: const Icon(Icons.sync_outlined),
                    title: Text(l10n.scanEmails),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _performEmailScan(parentContext, ref);
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _QuickActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);

    return Material(
      color: fin.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radiusControl),
        side: BorderSide(color: fin.hairlineBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color.withAlpha(28),
                  borderRadius: BorderRadius.circular(tokens.radiusSm),
                ),
                child: Icon(icon, size: 19, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.labelLarge,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _performEmailScan(BuildContext context, WidgetRef ref) async {
  if (!context.mounted) return;
  final l10n = AppLocalizations.of(context)!;
  final messenger = ScaffoldMessenger.of(context);
  final errorColor = Theme.of(context).colorScheme.error;
  BuildContext? loadingDialogContext;

  try {
    AdaptiveDialog.show<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        loadingDialogContext = dialogCtx;
        return const ScanningDialog();
      },
    );

    final count = await ref.read(emailServiceProvider).scanEmails();

    if (loadingDialogContext != null && loadingDialogContext!.mounted) {
      Navigator.of(loadingDialogContext!).pop();
    }
    loadingDialogContext = null;

    if (context.mounted) {
      AdaptiveDialog.show<void>(
        context: context,
        builder: (_) => SuccessDialog(count: count),
      );
    }
  } catch (e) {
    if (loadingDialogContext != null && loadingDialogContext!.mounted) {
      Navigator.of(loadingDialogContext!).pop();
    }
    if (context.mounted) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.errorScanning(e.toString())),
          backgroundColor: errorColor,
        ),
      );
    }
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:go_router/go_router.dart';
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
            builder: (context, state) => const OverviewTab(),
          ),
          GoRoute(
            path: '/connect-email',
            builder: (context, state) => const ConnectEmailScreen(),
          ),
          GoRoute(
            path: '/transactions',
            builder: (context, state) => const TransactionsScreen(),
          ),
          GoRoute(
            path: '/subscriptions',
            builder: (context, state) => const SubscriptionsScreen(),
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
            builder: (context, state) => const AssistantScreen(),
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
    final isWideScreen = MediaQuery.of(context).size.width > 600;
    final l10n = AppLocalizations.of(context)!;
    final selectedIndex = _calculateSelectedIndex(context);

    return Scaffold(
      body: Row(
        children: [
          if (isWideScreen)
            NavigationRail(
              selectedIndex: selectedIndex,
              onDestinationSelected: (index) => _onItemTapped(index, context),
              extended: MediaQuery.of(context).size.width > 900,
              destinations: [
                NavigationRailDestination(
                    icon: const Icon(Icons.dashboard_outlined),
                    selectedIcon: const Icon(Icons.dashboard),
                    label: Text(l10n.overview)),
                NavigationRailDestination(
                    icon: const Icon(Icons.receipt_long_outlined),
                    selectedIcon: const Icon(Icons.receipt_long),
                    label: Text(l10n.transactions)),
                NavigationRailDestination(
                    icon: const Icon(Icons.subscriptions_outlined),
                    selectedIcon: const Icon(Icons.subscriptions),
                    label: Text(l10n.subs)),
                const NavigationRailDestination(
                    icon: Icon(Icons.auto_awesome_outlined),
                    selectedIcon: Icon(Icons.auto_awesome),
                    label: Text('Assistant')),
              ],
            ),
          Expanded(child: child),
        ],
      ),
      bottomNavigationBar: isWideScreen
          ? null
          : NavigationBar(
              selectedIndex: selectedIndex,
              onDestinationSelected: (index) => _onItemTapped(index, context),
              destinations: [
                NavigationDestination(
                    icon: const Icon(Icons.dashboard_outlined),
                    selectedIcon: const Icon(Icons.dashboard),
                    label: l10n.overview),
                NavigationDestination(
                    icon: const Icon(Icons.receipt_long_outlined),
                    selectedIcon: const Icon(Icons.receipt_long),
                    label: l10n.transactions),
                NavigationDestination(
                    icon: const Icon(Icons.subscriptions_outlined),
                    selectedIcon: const Icon(Icons.subscriptions),
                    label: l10n.subs),
                const NavigationDestination(
                    icon: Icon(Icons.auto_awesome_outlined),
                    selectedIcon: Icon(Icons.auto_awesome),
                    label: 'Assistant'),
              ],
            ),
      floatingActionButton: selectedIndex < 3
          ? FloatingActionButton(
              tooltip: 'Quick actions',
              onPressed: () => _showActionMenu(context, ref),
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

  void _showActionMenu(BuildContext parentContext, WidgetRef ref) {
    final l10n = AppLocalizations.of(parentContext)!;

    showModalBottomSheet(
      context: parentContext,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
              ListTile(
                leading: const Icon(Icons.receipt_long),
                title: Text(l10n.addEntry),
                onTap: () {
                  Navigator.pop(sheetContext);
                  showModalBottomSheet(
                    context: parentContext,
                    isScrollControlled: true,
                    useSafeArea: true,
                    builder: (_) => const AddTransactionSheet(),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.subscriptions),
                title: Text(l10n.addSubscription),
                onTap: () {
                  Navigator.pop(sheetContext);
                  showModalBottomSheet(
                    context: parentContext,
                    isScrollControlled: true,
                    useSafeArea: true,
                    builder: (_) => const AddSubscriptionSheet(),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.document_scanner),
                title: Text(l10n.scanReceipt),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.of(parentContext, rootNavigator: true).push(
                    MaterialPageRoute(
                        builder: (_) => const ReceiptScanScreen()),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.account_balance_outlined),
                title: const Text('Import Bank Statement'),
                subtitle: const Text('CSV, PDF, or statement screenshot'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.of(parentContext, rootNavigator: true).push(
                    MaterialPageRoute(
                        builder: (_) => const BankStatementImportScreen()),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.shopping_bag_outlined),
                title: const Text('Product Lists'),
                subtitle: const Text('Browse itemized products, prices & UPCs'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.of(parentContext, rootNavigator: true).push(
                    MaterialPageRoute(
                        builder: (_) => const ProductsListScreen()),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.account_balance_wallet_outlined),
                title: const Text('Accounts, Family Debt & APR'),
                subtitle: const Text('Balances, APR & payoff recommendations'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.of(parentContext, rootNavigator: true).push(
                    MaterialPageRoute(
                        builder: (_) => const AccountsDebtScreen()),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.pie_chart_outline),
                title: const Text('Budgets & Category Limits'),
                subtitle: const Text('Monthly cap, rollovers & category progress'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  parentContext.push('/budgets');
                },
              ),
              ListTile(
                leading: const Icon(Icons.contactless_outlined),
                title: const Text('Apple Pay / Google Wallet Popups'),
                subtitle: const Text('Instant tap-to-pay shortcut & alert setup'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  parentContext.push('/wallet-tap');
                },
              ),
              ListTile(
                leading: const Icon(Icons.sync),
                title: Text(l10n.scanEmails),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _performEmailScan(parentContext, ref);
                },
              ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _performEmailScan(BuildContext context, WidgetRef ref) async {
    if (!context.mounted) return;
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final errorColor = Theme.of(context).colorScheme.error;
    BuildContext? loadingDialogContext;

    try {
      showDialog(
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
        showDialog(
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
}

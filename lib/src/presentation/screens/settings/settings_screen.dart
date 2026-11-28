import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart'
    show llmExtractionServiceProvider;
import 'package:pennypilot/src/presentation/providers/email_provider.dart';
import 'package:pennypilot/src/presentation/providers/theme_provider.dart';
import 'package:pennypilot/src/presentation/screens/accounts/accounts_debt_screen.dart';
import 'package:pennypilot/src/presentation/screens/budgets/budgets_screen.dart';
import 'package:pennypilot/src/presentation/screens/converter/converter_screen.dart';
import 'package:pennypilot/src/presentation/screens/settings/backup_screen.dart';
import 'package:pennypilot/src/presentation/screens/settings/email_scanner_controls_screen.dart';
import 'package:pennypilot/src/presentation/screens/settings/local_llm_settings_screen.dart';
import 'package:pennypilot/src/presentation/screens/settings/manage_accounts_screen.dart';
import 'package:pennypilot/src/presentation/screens/settings/manage_categories_screen.dart';
import 'package:pennypilot/src/presentation/screens/settings/privacy_audit_screen.dart';
import 'package:pennypilot/src/presentation/screens/settings/privacy_security_screen.dart';
import 'package:pennypilot/src/presentation/screens/settings/wallet_tap_setup_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/bank_statement_import_screen.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/services/auth_service.dart';
import 'package:url_launcher/url_launcher.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final connectedEmails =
        ref.watch(authServiceProvider.notifier).connectedEmails;
    final l10n = AppLocalizations.of(context)!;
    final isIOS = AppTheme.isCupertinoPlatform(context);
    final bottomPad = 32 + MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            centerTitle: isIOS,
            title: Text(l10n.settings),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                _settingsSectionHeader(context, l10n.appearance),
                _appearanceSection(context, l10n),
                const SizedBox(height: 20),
                _settingsSectionHeader(context, l10n.accounts),
                SurfaceCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.account_balance_wallet_outlined),
                        title: const Text('Accounts, Family Debt & APR'),
                        subtitle: const Text(
                          'Local balances, income, savings goals & payoff plan',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _push(context, const AccountsDebtScreen()),
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.pie_chart_outline),
                        title: const Text('Budgets & Category Limits'),
                        subtitle: const Text(
                          'Monthly caps, rollovers & category progress',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _push(context, const BudgetsScreen()),
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.contactless_outlined),
                        title: Text(
                          isIOS
                              ? 'Apple Pay Shortcut Popups'
                              : 'Google Wallet & Tap Popups',
                        ),
                        subtitle: Text(
                          isIOS
                              ? 'iOS Shortcuts automation & Android capture'
                              : 'Android tap notifications & Apple Shortcut setup',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _push(context, const WalletTapSetupScreen()),
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.upload_file_outlined),
                        title: const Text('Import Bank Statement'),
                        subtitle: const Text('CSV, PDF, or statement screenshot'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _push(
                          context,
                          const BankStatementImportScreen(),
                        ),
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.manage_accounts_outlined),
                        title: Text(l10n.manageConnectedAccounts),
                        subtitle: Text(
                          connectedEmails.isEmpty
                              ? l10n.noAccountsConnected
                              : l10n.accountsConnected(connectedEmails.length),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _push(context, const ManageAccountsScreen()),
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.tune),
                        title: Text(l10n.emailScannerControls),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _push(
                          context,
                          const EmailScannerControlsScreen(),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                _settingsSectionHeader(context, l10n.general),
                SurfaceCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.currency_exchange),
                        title: Text(l10n.primaryCurrency),
                        subtitle: Text(
                          popularCurrencies
                              .firstWhere(
                                (c) =>
                                    c.code ==
                                    ref.watch(appStateProvider).currencyCode,
                                orElse: () => popularCurrencies.first,
                              )
                              .name,
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _showCurrencyPicker(context, ref),
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.language),
                        title: Text(l10n.language),
                        subtitle: Text(
                          _getLanguageName(
                            ref.watch(appStateProvider).languageCode,
                          ),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _showLanguagePicker(context, ref),
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.category_outlined),
                        title: Text(l10n.manageCategories),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () =>
                            _push(context, const ManageCategoriesScreen()),
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.calculate_outlined),
                        title: Text(l10n.currencyConverter),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () =>
                            _push(context, const CurrencyConverterScreen()),
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.security_outlined),
                        title: Text(l10n.privacySecurity),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () =>
                            _push(context, const PrivacySecurityScreen()),
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.verified_user_outlined),
                        title: Text(l10n.privacyAudit),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _push(context, const PrivacyAuditScreen()),
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.sync_outlined),
                        title: Text(l10n.rescanEmails),
                        onTap: () => _rescanEmails(context, l10n),
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.memory_outlined),
                        title: const Text('On-Device Local LLM'),
                        subtitle: Text(
                          ref.watch(llmExtractionServiceProvider).isInitialized
                              ? 'Active: ${ref.watch(llmExtractionServiceProvider).activeModelName}'
                              : 'Manage offline GGUF models (llama.cpp)',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () =>
                            _push(context, const LocalLlmSettingsScreen()),
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.backup_outlined),
                        title: Text(l10n.backups),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _push(context, const BackupScreen()),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                _settingsSectionHeader(context, 'About'),
                SurfaceCard(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: Text(l10n.aboutPennyPilot),
                    subtitle: const Text('v2.0 Local-First Ledger'),
                    onTap: () => launchUrl(
                      Uri.parse('https://github.com/Whacko23/PennyPilot'),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _push(BuildContext context, Widget page) {
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => page),
    );
  }

  Widget _settingsSectionHeader(BuildContext context, String title) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Text(
        title,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _appearanceSection(BuildContext context, AppLocalizations l10n) {
    final themeMode = ref.watch(themeModeProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdaptiveSegmentedControl<ThemeMode>(
          values: const [ThemeMode.light, ThemeMode.dark, ThemeMode.system],
          labels: {
            ThemeMode.light: l10n.light,
            ThemeMode.dark: l10n.dark,
            ThemeMode.system: l10n.system,
          },
          icons: const {
            ThemeMode.light: Icons.light_mode_outlined,
            ThemeMode.dark: Icons.dark_mode_outlined,
            ThemeMode.system: Icons.brightness_auto_outlined,
          },
          selected: themeMode.mode,
          onChanged: (mode) =>
              ref.read(themeModeProvider.notifier).setThemeMode(mode),
        ),
        const SizedBox(height: 10),
        SurfaceCard(
          padding: EdgeInsets.zero,
          child: AdaptiveSwitchTile(
            leading: const Icon(Icons.contrast_outlined),
            title: l10n.pitchBlackOled,
            subtitle: l10n.oledDescription,
            value: themeMode.isOledMode,
            onChanged: (bool value) =>
                ref.read(themeModeProvider.notifier).setOledMode(value),
          ),
        ),
      ],
    );
  }

  Future<void> _rescanEmails(
    BuildContext context,
    AppLocalizations l10n,
  ) async {
    try {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.scanningEmails)));
      await ref.read(emailServiceProvider).scanEmails();
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.scanComplete)));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.scanFailed(e.toString()))),
        );
      }
    }
  }

  void _showCurrencyPicker(BuildContext context, WidgetRef ref) {
    final fin = FinancialColors.of(context);
    AdaptiveSheet.show<void>(
      context: context,
      builder: (sheetCtx) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (ctx, scrollController) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text(
                AppLocalizations.of(ctx)!.selectCurrency,
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                controller: scrollController,
                itemCount: popularCurrencies.length,
                itemBuilder: (ctx, index) {
                  final currency = popularCurrencies[index];
                  final isSelected =
                      ref.watch(appStateProvider).currencyCode == currency.code;

                  return ListTile(
                    leading: CircleAvatar(
                      backgroundColor: isSelected
                          ? Theme.of(ctx).colorScheme.primaryContainer
                          : Theme.of(ctx).colorScheme.surfaceContainerHigh,
                      child: Text(
                        currency.symbol,
                        style: TextStyle(
                          color: isSelected
                              ? Theme.of(ctx).colorScheme.onPrimaryContainer
                              : Theme.of(ctx).colorScheme.onSurface,
                        ),
                      ),
                    ),
                    title: Text(currency.name),
                    subtitle: Text(currency.code),
                    trailing: isSelected
                        ? Icon(Icons.check, color: fin.positive)
                        : null,
                    onTap: () {
                      ref
                          .read(appStateProvider.notifier)
                          .setCurrency(currency.code);
                      Navigator.pop(sheetCtx);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showLanguagePicker(BuildContext context, WidgetRef ref) {
    final fin = FinancialColors.of(context);
    const languages = [
      {'code': 'en', 'name': 'English', 'native': 'English'},
      {'code': 'de', 'name': 'German', 'native': 'Deutsch'},
      {'code': 'fr', 'name': 'French', 'native': 'Français'},
      {'code': 'el', 'name': 'Greek', 'native': 'Ελληνικά'},
    ];

    AdaptiveSheet.show<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Text(
                  AppLocalizations.of(sheetCtx)!.selectLanguage,
                  style: Theme.of(sheetCtx).textTheme.titleLarge,
                ),
              ),
              ...languages.map((lang) {
                final isSelected =
                    ref.watch(appStateProvider).languageCode == lang['code'];
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: isSelected
                        ? Theme.of(sheetCtx).colorScheme.primaryContainer
                        : Theme.of(sheetCtx).colorScheme.surfaceContainerHigh,
                    child: Text(
                      lang['native']![0].toUpperCase(),
                      style: TextStyle(
                        color: isSelected
                            ? Theme.of(sheetCtx).colorScheme.onPrimaryContainer
                            : Theme.of(sheetCtx).colorScheme.onSurface,
                      ),
                    ),
                  ),
                  title: Text(lang['native']!),
                  subtitle: Text(lang['name']!),
                  trailing: isSelected
                      ? Icon(Icons.check, color: fin.positive)
                      : null,
                  onTap: () {
                    ref.read(appStateProvider.notifier).setLanguage(lang['code']);
                    Navigator.pop(sheetCtx);
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  String _getLanguageName(String? code) {
    switch (code) {
      case 'de':
        return 'Deutsch';
      case 'fr':
        return 'Français';
      case 'el':
        return 'Ελληνικά';
      default:
        return 'English';
    }
  }
}

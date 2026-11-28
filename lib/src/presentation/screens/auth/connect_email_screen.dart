import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pennypilot/src/core/theme/app_tokens.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/screens/transactions/bank_statement_import_screen.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/services/auth_service.dart';

class ConnectEmailScreen extends ConsumerStatefulWidget {
  const ConnectEmailScreen({super.key});

  @override
  ConsumerState<ConnectEmailScreen> createState() => _ConnectEmailScreenState();
}

class _ConnectEmailScreenState extends ConsumerState<ConnectEmailScreen> {
  bool _isLoading = false;

  Future<void> _handleGmailConnect() async {
    setState(() => _isLoading = true);
    try {
      final authService = ref.read(authServiceProvider.notifier);
      await authService.signInWithGoogle();

      if (mounted) {
        final emails = ref.read(authServiceProvider.notifier).connectedEmails;
        if (emails.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!.connectedTo(emails.first),
              ),
            ),
          );
          context.go('/dashboard');
        }
      }
    } catch (e) {
      debugPrint('Action fail: $e');
      if (mounted) {
        final errorMessage =
            e is PlatformException ? (e.message ?? e.toString()) : e.toString();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorMessage),
            duration: const Duration(seconds: 5),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final l10n = AppLocalizations.of(context)!;

    return AdaptiveScaffold(
      appBar: AdaptiveAppBar(
        title: l10n.connectAccounts,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(tokens.spaceLg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.linkEmailDescription,
                  style: theme.textTheme.bodyLarge,
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: tokens.spaceXl),
                AdaptiveButton(
                  label: l10n.connectGmail,
                  icon: Icons.mail_outline,
                  isLoading: _isLoading,
                  expanded: true,
                  onPressed: _isLoading ? null : _handleGmailConnect,
                ),
                SizedBox(height: tokens.spaceMd),
                AdaptiveButton(
                  label: 'Import Bank Statement (CSV / PDF / Photo)',
                  icon: Icons.description_outlined,
                  variant: AdaptiveButtonVariant.tonal,
                  expanded: true,
                  onPressed: _isLoading
                      ? null
                      : () {
                          Navigator.of(context).push(
                            AdaptiveScaffold.pageRoute(
                              context,
                              builder: (_) => const BankStatementImportScreen(),
                            ),
                          );
                        },
                ),
                SizedBox(height: tokens.spaceLg),
                SurfaceCard(
                  backgroundColor: fin.positiveContainer.withValues(alpha: 0.45),
                  borderColor: fin.positive.withValues(alpha: 0.25),
                  padding: EdgeInsets.all(tokens.spaceMd),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        color: fin.positive,
                      ),
                      SizedBox(width: tokens.spaceSm),
                      const Expanded(
                        child: Text(
                          '100% Local-First: PennyPilot never asks for bank app logins or third-party aggregator credentials.',
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: tokens.spaceXl),
                AdaptiveButton(
                  label: l10n.tryDemoMode,
                  variant: AdaptiveButtonVariant.text,
                  expanded: true,
                  onPressed: _isLoading ? null : () => context.go('/dashboard'),
                ),
                SizedBox(height: tokens.spaceMd),
                Text(
                  l10n.privacyDisclaimer,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

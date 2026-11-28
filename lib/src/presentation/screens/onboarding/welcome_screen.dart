import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/screens/onboarding/onboarding_screen.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';

class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  Future<void> _onGetStarted() async {
    final appState = ref.read(appStateProvider);

    if (!appState.hasSelectedLanguage) {
      final completed = await _showQuickSetup(context);
      if (completed != true) return;
    }

    if (mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const OnboardingScreen()),
      );
    }
  }

  Future<bool?> _showQuickSetup(BuildContext context) {
    return AdaptiveSheet.show<bool>(
      context: context,
      builder: (ctx) => _QuickSetupSheet(
        onComplete: () => Navigator.pop(ctx, true),
      ),
    );
  }

  void _showAbout(BuildContext context) {
    AdaptiveSheet.show<void>(
      context: context,
      builder: (_) => const _AboutSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(flex: 2),
              Center(
                child: SurfaceCard(
                  padding: EdgeInsets.zero,
                  child: SizedBox(
                    width: 92,
                    height: 92,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(tokens.radiusCard),
                      child: Image.asset(
                        'assets/pennypilot_logo.png',
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) => ColoredBox(
                          color: theme.colorScheme.primary,
                          child: Icon(
                            Icons.account_balance_wallet_outlined,
                            size: 44,
                            color: theme.colorScheme.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 28),
              Text(
                'PennyPilot',
                textAlign: TextAlign.center,
                style: theme.textTheme.displayLarge,
              ),
              const SizedBox(height: 10),
              Text(
                'Private, offline personal finance ledger with smart receipt capture and local debt planning.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 28),
              SurfaceCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    _FeatureLine(
                      icon: Icons.lock_outline,
                      text: '100% on-device storage • No bank app linking required',
                    ),
                    const SizedBox(height: 10),
                    _FeatureLine(
                      icon: Icons.contactless_outlined,
                      text: 'Instant purchase confirmation on Apple Pay or Google Wallet taps',
                    ),
                    const SizedBox(height: 10),
                    _FeatureLine(
                      icon: Icons.account_balance_wallet_outlined,
                      text: 'Budgets, Safe-to-Spend & APR debt payoff forecasts',
                    ),
                  ],
                ),
              ),
              const Spacer(flex: 3),
              AdaptiveButton(
                expanded: true,
                label: 'Get Started',
                icon: Icons.arrow_forward_rounded,
                onPressed: _onGetStarted,
              ),
              const SizedBox(height: 10),
              Center(
                child: AdaptiveButton(
                  variant: AdaptiveButtonVariant.text,
                  label: 'About Local-First Privacy',
                  onPressed: () => _showAbout(context),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'v2.0',
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FeatureLine extends StatelessWidget {
  final IconData icon;
  final String text;

  const _FeatureLine({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 20, color: theme.colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Text(text, style: theme.textTheme.bodyMedium),
        ),
      ],
    );
  }
}

class _AboutSheet extends StatelessWidget {
  const _AboutSheet();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Local-First Privacy', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            Text(
              'PennyPilot stores transactions, receipts, statements, accounts, and budgets locally on your phone with zero cloud telemetry and optional AES-256-GCM passphrase backups.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            AdaptiveButton(
              expanded: true,
              onPressed: () => Navigator.pop(context),
              label: 'Done',
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickSetupSheet extends ConsumerStatefulWidget {
  final VoidCallback onComplete;
  const _QuickSetupSheet({required this.onComplete});

  @override
  ConsumerState<_QuickSetupSheet> createState() => _QuickSetupSheetState();
}

class _QuickSetupSheetState extends ConsumerState<_QuickSetupSheet> {
  String _selectedLang = 'en';
  String _selectedCurrency = 'USD';

  static const _languages = [
    ('en', 'English'),
    ('de', 'Deutsch'),
    ('fr', 'Français'),
    ('el', 'Ελληνικά'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Regional Setup', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'Choose your preferred display language and home currency.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            Text('Language', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _languages
                  .map(
                    (l) => ChoiceChip(
                      label: Text('${l.$1.toUpperCase()} • ${l.$2}'),
                      selected: _selectedLang == l.$1,
                      onSelected: (_) => setState(() => _selectedLang = l.$1),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 18),
            Text('Primary Currency', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: popularCurrencies.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final cur = popularCurrencies[index];
                  return ChoiceChip(
                    label: Text('${cur.symbol} ${cur.code}'),
                    selected: _selectedCurrency == cur.code,
                    onSelected: (_) =>
                        setState(() => _selectedCurrency = cur.code),
                  );
                },
              ),
            ),
            const SizedBox(height: 24),
            AdaptiveButton(
              expanded: true,
              label: 'Continue',
              onPressed: () async {
                await ref
                    .read(appStateProvider.notifier)
                    .setLanguage(_selectedLang);
                await ref
                    .read(appStateProvider.notifier)
                    .setCurrency(_selectedCurrency);
                widget.onComplete();
              },
            ),
          ],
        ),
      ),
    );
  }
}

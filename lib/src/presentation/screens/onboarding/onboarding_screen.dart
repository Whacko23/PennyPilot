import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _completeOnboarding() async {
    await ref.read(appStateProvider.notifier).completeOnboarding();
    if (mounted) {
      context.go('/dashboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);

    final pages = [
      (
        icon: Icons.receipt_long_outlined,
        accent: theme.colorScheme.primary,
        title: l10n.onboardingTitle1,
        description: l10n.onboardingDesc1,
        highlights: const [
          'Scan receipts with on-device OCR',
          'Import PDF or CSV bank statements offline',
        ],
      ),
      (
        icon: Icons.pie_chart_outline,
        accent: fin.positive,
        title: l10n.onboardingTitle2,
        description: l10n.onboardingDesc2,
        highlights: const [
          'Daily Safe-to-Spend & category caps',
          'Avalanche vs Snowball debt payoff planner',
        ],
      ),
      (
        icon: Icons.contactless_outlined,
        accent: fin.transfer,
        title: l10n.onboardingTitle3,
        description: l10n.onboardingDesc3,
        highlights: const [
          'Apple Pay & Google Wallet tap popups',
          'AES-256-GCM passphrase JSON backups',
        ],
      ),
    ];

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (_currentPage > 0)
                    IconButton(
                      onPressed: () {
                        _pageController.previousPage(
                          duration: AppMotion.duration(context),
                          curve: AppMotion.easeOut,
                        );
                      },
                      icon: const Icon(Icons.arrow_back),
                      tooltip: 'Back',
                    )
                  else
                    const SizedBox(width: 48),
                  AdaptiveButton(
                    variant: AdaptiveButtonVariant.text,
                    onPressed: _completeOnboarding,
                    label: l10n.skip,
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                onPageChanged: (index) => setState(() => _currentPage = index),
                itemCount: pages.length,
                itemBuilder: (context, index) {
                  final page = pages[index];
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SurfaceCard(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            children: [
                              Container(
                                width: 64,
                                height: 64,
                                decoration: BoxDecoration(
                                  color: page.accent.withAlpha(28),
                                  borderRadius:
                                      BorderRadius.circular(tokens.radiusCard),
                                ),
                                child: Icon(
                                  page.icon,
                                  size: 32,
                                  color: page.accent,
                                ),
                              ),
                              const SizedBox(height: 18),
                              ...page.highlights.map(
                                (h) => Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Row(
                                    children: [
                                      Icon(Icons.check_circle_outline,
                                          size: 18, color: page.accent),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          h,
                                          style: theme.textTheme.bodyMedium,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 28),
                        Text(
                          page.title,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          page.description,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(
                      pages.length,
                      (index) => AnimatedContainer(
                        duration: AppMotion.duration(context),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        height: 6,
                        width: _currentPage == index ? 24 : 6,
                        decoration: BoxDecoration(
                          color: _currentPage == index
                              ? theme.colorScheme.primary
                              : theme.colorScheme.outlineVariant,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  AdaptiveButton(
                    expanded: true,
                    label: _currentPage == pages.length - 1
                        ? l10n.getStarted
                        : l10n.continueText,
                    icon: Icons.chevron_right_rounded,
                    onPressed: () {
                      if (_currentPage < pages.length - 1) {
                        _pageController.nextPage(
                          duration: AppMotion.duration(context),
                          curve: AppMotion.easeOut,
                        );
                      } else {
                        _completeOnboarding();
                      }
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

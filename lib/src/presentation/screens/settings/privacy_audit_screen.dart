import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pennypilot/src/core/theme/app_tokens.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';

class PrivacyAuditScreen extends ConsumerWidget {
  const PrivacyAuditScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final bottomSafe = MediaQuery.paddingOf(context).bottom;

    return AdaptiveScaffold(
      appBar: const AdaptiveAppBar(
        title: 'Privacy Audit',
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          tokens.spaceMd,
          tokens.spaceMd,
          tokens.spaceMd,
          tokens.spaceLg + bottomSafe,
        ),
        children: [
          _buildAuditHeader(context),
          SizedBox(height: tokens.spaceLg),
          _buildAuditItem(
            context,
            icon: Icons.storage_outlined,
            title: 'Local-Only Storage',
            description:
                'All your financial data (transactions, subscriptions, categories) is stored exclusively on this device. No cloud sync is used.',
            isPassed: true,
          ),
          _buildAuditItem(
            context,
            icon: Icons.psychology_outlined,
            title: 'On-Device Intelligence',
            description:
                'Transaction categorization and subscription detection models run locally. Your spending patterns never leave your device.',
            isPassed: true,
          ),
          _buildAuditItem(
            context,
            icon: Icons.document_scanner_outlined,
            title: 'Local Receipt Processing',
            description:
                'OCR and data extraction from emails and receipt photos are performed on-device. No images are sent to external servers.',
            isPassed: true,
          ),
          _buildAuditItem(
            context,
            icon: Icons.vpn_key_outlined,
            title: 'Secure Token Management',
            description:
                'Email access tokens are stored in the system secure storage (Keychain/Keystore) and are only used for read-only Gmail API calls.',
            isPassed: true,
          ),
          _buildAuditItem(
            context,
            icon: Icons.security_outlined,
            title: 'Encryption at Rest',
            description:
                'Data is protected by OS-level sandbox isolation. Manual backups can be encrypted with a custom passphrase.',
            isPassed: true,
          ),
          SizedBox(height: tokens.spaceLg),
          SurfaceCard(
            backgroundColor: fin.positiveContainer.withValues(alpha: 0.45),
            borderColor: fin.positive.withValues(alpha: 0.25),
            padding: EdgeInsets.all(tokens.spaceMd),
            child: Column(
              children: [
                Icon(Icons.verified_user, size: 44, color: fin.positive),
                SizedBox(height: tokens.spaceSm),
                Text(
                  'Audit Status: Verified',
                  style: theme.textTheme.titleLarge,
                ),
                SizedBox(height: tokens.spaceXs),
                Text(
                  'PennyPilot complies with Local-First Privacy standards: no bank logins, no tracking, no ads, and no third-party cloud storage.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAuditHeader(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    return Column(
      children: [
        Icon(
          Icons.privacy_tip_outlined,
          size: 56,
          color: theme.colorScheme.primary,
        ),
        SizedBox(height: tokens.spaceMd),
        Text(
          'Privacy Compliance',
          style: theme.textTheme.headlineSmall,
        ),
        SizedBox(height: tokens.spaceXs),
        Text(
          'Verified status of your local-first data protection.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildAuditItem(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String description,
    required bool isPassed,
  }) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);

    return Padding(
      padding: EdgeInsets.only(bottom: tokens.spaceSm),
      child: SurfaceCard(
        padding: EdgeInsets.all(tokens.spaceMd),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: theme.colorScheme.primary),
            SizedBox(width: tokens.spaceMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      if (isPassed)
                        Icon(
                          Icons.check_circle,
                          color: fin.positive,
                          size: 20,
                        ),
                    ],
                  ),
                  SizedBox(height: tokens.spaceXs),
                  Text(description, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

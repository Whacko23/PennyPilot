import 'package:flutter/material.dart';
import 'package:pennypilot/src/core/theme/app_tokens.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';

class ScanningDialog extends StatelessWidget {
  const ScanningDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);

    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radiusSheet),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: tokens.spaceXl,
          horizontal: tokens.spaceLg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.mark_email_read_outlined,
                size: 36,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
            SizedBox(height: tokens.spaceLg),
            Text(
              'Analyzing Your Inbox',
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            SizedBox(height: tokens.spaceSm),
            Text(
              'We are locally scanning for receipts and identifying transactions on-device.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            SizedBox(height: tokens.spaceLg),
            const LinearProgressIndicator(),
          ],
        ),
      ),
    );
  }
}

class SuccessDialog extends StatelessWidget {
  final int count;
  const SuccessDialog({super.key, required this.count});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);

    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radiusSheet),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: tokens.spaceXl,
          horizontal: tokens.spaceLg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: fin.positiveContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.check_circle_outline_rounded,
                size: 40,
                color: fin.positive,
              ),
            ),
            SizedBox(height: tokens.spaceLg),
            Text(
              'Scan Complete!',
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            SizedBox(height: tokens.spaceSm),
            Text(
              'We found $count new transactions for you.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            SizedBox(height: tokens.spaceXl),
            AdaptiveButton(
              label: 'Awesome',
              expanded: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/providers/privacy_provider.dart';
import 'package:pennypilot/src/presentation/screens/transactions/add_transaction_sheet.dart';
import 'package:pennypilot/src/presentation/screens/transactions/bank_statement_import_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/receipt_scan_screen.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/amount_display.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';

/// Ledger-first financial snapshot card replacing the purple AI hero gradient.
class SpendingSummaryCard extends ConsumerWidget {
  const SpendingSummaryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final transactionsAsync = ref.watch(recentTransactionsProvider);
    final appState = ref.watch(appStateProvider);
    final currencyCode = appState.currencyCode;
    final currencyService = ref.watch(currencyApiServiceProvider);
    final masked = ref.watch(isSensitiveDataMaskedProvider);
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);

    return transactionsAsync.when(
      data: (transactions) {
        double toBase(TransactionModel t) => currencyService.convertToTarget(
              t.amount,
              fromCurrency: t.currency,
              toCurrency: currencyCode,
            );

        final totalSpent = transactions
            .where((t) => t.kind == TransactionKind.expense)
            .fold<double>(0, (sum, t) => sum + toBase(t));
        final totalIncome = transactions
            .where((t) => t.kind == TransactionKind.income)
            .fold<double>(0, (sum, t) => sum + toBase(t));

        final monthName = DateFormat.MMMM().format(DateTime.now());

        return SurfaceCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '$monthName Spending',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: masked ? 'Show balances' : 'Hide balances',
                    icon: Icon(
                      masked
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 20,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    onPressed: () async {
                      final next = !masked;
                      await ref
                          .read(privacyServiceProvider)
                          .setSensitiveDataMasked(next);
                      ref.read(isSensitiveDataMaskedProvider.notifier).state =
                          next;
                    },
                  ),
                ],
              ),
              const SizedBox(height: 4),
              AmountDisplay(
                amount: totalSpent,
                currency: currencyCode,
                style: AppTheme.tabularStyle(
                  theme.textTheme.displayMedium,
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _StatPill(
                      label: 'Transactions',
                      value: '${transactions.length}',
                      color: theme.colorScheme.onSurface,
                      onTap: () => context.go('/transactions'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _StatPill(
                      label: 'Recorded Income',
                      valueWidget: AmountDisplay(
                        amount: totalIncome,
                        currency: currencyCode,
                        style: AppTheme.tabularStyle(
                          theme.textTheme.titleSmall,
                          color: fin.positive,
                        ),
                      ),
                      color: fin.positive,
                      onTap: () => context.push('/insights'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(height: 1),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _QuickChipButton(
                      icon: Icons.add,
                      label: 'Add Entry',
                      onTap: () => AdaptiveSheet.show<void>(
                        context: context,
                        builder: (_) => const AddTransactionSheet(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _QuickChipButton(
                      icon: Icons.document_scanner_outlined,
                      label: 'Scan',
                      onTap: () => Navigator.of(context, rootNavigator: true)
                          .push(MaterialPageRoute(
                        builder: (_) => const ReceiptScanScreen(),
                      )),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _QuickChipButton(
                      icon: Icons.upload_file_outlined,
                      label: 'Statement',
                      onTap: () => Navigator.of(context, rootNavigator: true)
                          .push(MaterialPageRoute(
                        builder: (_) => const BankStatementImportScreen(),
                      )),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
      loading: () => SurfaceCard(
        padding: const EdgeInsets.all(20),
        child: SizedBox(
          height: 132,
          child: Center(
            child: CircularProgressIndicator.adaptive(
              valueColor: AlwaysStoppedAnimation(theme.colorScheme.primary),
            ),
          ),
        ),
      ),
      error: (e, s) => SurfaceCard(
        padding: EdgeInsets.all(tokens.spaceLg),
        child: Text(
          'Unable to summarize monthly spending.',
          style: theme.textTheme.bodyMedium?.copyWith(color: fin.negative),
        ),
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  final String label;
  final String? value;
  final Widget? valueWidget;
  final Color color;
  final VoidCallback onTap;

  const _StatPill({
    required this.label,
    this.value,
    this.valueWidget,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);

    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(tokens.radiusControl),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(tokens.radiusControl),
            border: Border.all(color: fin.hairlineBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.labelSmall),
              const SizedBox(height: 2),
              valueWidget ??
                  Text(
                    value ?? '',
                    style: AppTheme.tabularStyle(
                      theme.textTheme.titleSmall,
                      color: color,
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickChipButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickChipButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);

    return Material(
      color: theme.colorScheme.secondaryContainer.withAlpha(110),
      borderRadius: BorderRadius.circular(tokens.radiusSm),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 16, color: theme.colorScheme.primary),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                    maxLines: 1,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

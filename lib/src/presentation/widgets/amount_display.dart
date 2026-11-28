import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/privacy_provider.dart';

/// Displays currency amounts with tabular numerals and optional balance privacy masking.
class AmountDisplay extends ConsumerWidget {
  final double amount;
  final String? currency;
  final TextStyle? style;
  final bool showCurrency;
  final bool showSign;
  final bool monospace;
  final bool privacySensitive;

  const AmountDisplay({
    super.key,
    required this.amount,
    this.currency,
    this.style,
    this.showCurrency = true,
    this.showSign = false,
    this.monospace = true,
    this.privacySensitive = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    String appCurrency = currency ?? 'USD';
    if (currency == null) {
      try {
        appCurrency = ref.watch(appStateProvider).currencyCode;
      } catch (_) {}
    }
    var masked = false;
    if (privacySensitive) {
      try {
        masked = ref.watch(isSensitiveDataMaskedProvider);
      } catch (_) {}
    }

    final symbol = showCurrency ? CurrencyInfo.getSymbol(appCurrency) : '';
    final formatter = NumberFormat.currency(
      symbol: symbol,
      decimalDigits: 2,
    );

    String formattedAmount = masked ? '$symbol••••' : formatter.format(amount.abs());

    if (!masked && showSign && amount != 0) {
      formattedAmount = '${amount > 0 ? '+' : '-'}$formattedAmount';
    }

    final baseStyle = style ??
        (monospace
            ? AppTheme.monospaceAmount(context)
            : theme.textTheme.bodyLarge);
    final finalStyle = monospace
        ? AppTheme.tabularStyle(baseStyle)
        : baseStyle;

    return Semantics(
      label: masked ? 'Amount hidden' : formattedAmount,
      child: Text(
        formattedAmount,
        style: finalStyle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// Compact amount chip using hairline card surface tokens.
class AmountChip extends StatelessWidget {
  final double amount;
  final String? currency;
  final String? label;
  final Color? backgroundColor;

  const AmountChip({
    super.key,
    required this.amount,
    this.currency,
    this.label,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: backgroundColor ?? theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(tokens.radiusSm),
        border: Border.all(color: FinancialColors.of(context).hairlineBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (label != null) ...[
            Text(
              label!,
              style: theme.textTheme.labelMedium,
            ),
            const SizedBox(width: 8),
          ],
          AmountDisplay(
            amount: amount,
            currency: currency,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
            monospace: true,
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/presentation/widgets/amount_display.dart';
import 'package:pennypilot/src/presentation/widgets/confidence_badge.dart';
import 'package:pennypilot/src/services/product_grouping_service.dart';

/// Ledger transaction row card using AppTokens and FinancialColors.
class TransactionCard extends StatefulWidget {
  final TransactionModel transaction;
  final VoidCallback? onTap;
  final bool showConfidence;
  final bool expandable;
  final bool isReconciled;
  final List<ReceiptLineItemModel> lineItems;
  final EdgeInsetsGeometry? margin;

  const TransactionCard({
    super.key,
    required this.transaction,
    this.onTap,
    this.showConfidence = true,
    this.expandable = true,
    this.isReconciled = false,
    this.lineItems = const [],
    this.margin,
  });

  @override
  State<TransactionCard> createState() => _TransactionCardState();
}

class _TransactionCardState extends State<TransactionCard>
    with SingleTickerProviderStateMixin {
  bool _isExpanded = false;
  late AnimationController _animationController;
  late Animation<double> _expandAnimation;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: AppMotion.fast,
      vsync: this,
    );
    _expandAnimation = CurvedAnimation(
      parent: _animationController,
      curve: AppMotion.easeOut,
    );
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  void _toggleExpanded() {
    setState(() {
      _isExpanded = !_isExpanded;
      if (_isExpanded) {
        _animationController.forward();
      } else {
        _animationController.reverse();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final dateFormat = DateFormat('MMM d, y');
    final isIncome = widget.transaction.kind == TransactionKind.income;
    final isTransfer = widget.transaction.kind == TransactionKind.transfer;
    final radius = BorderRadius.circular(tokens.radiusCard);

    return Container(
      margin:
          widget.margin ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      decoration: BoxDecoration(
        color: fin.surfaceCard,
        borderRadius: radius,
        border: Border.all(color: fin.hairlineBorder),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap ??
              (widget.expandable && widget.transaction.hasLineItems
                  ? _toggleExpanded
                  : null),
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _buildMerchantIcon(theme, tokens),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.transaction.merchantName,
                            style: theme.textTheme.titleSmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Wrap(
                            spacing: 6,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                dateFormat.format(widget.transaction.date),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              if (widget.isReconciled)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: fin.positiveContainer,
                                    borderRadius:
                                        BorderRadius.circular(tokens.radiusSm),
                                  ),
                                  child: Text(
                                    'Linked',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: fin.onPositiveContainer,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    _buildAmountSection(theme, fin, isIncome, isTransfer),
                  ],
                ),
                if (widget.lineItems.isNotEmpty)
                  _buildLineItemPreview(theme, tokens),
                if (widget.expandable && widget.transaction.hasLineItems)
                  _buildExpandableSection(theme, tokens, fin),
                if (widget.expandable && widget.transaction.hasLineItems)
                  _buildExpandIndicator(theme),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMerchantIcon(ThemeData theme, AppTokens tokens) {
    final isDark = theme.brightness == Brightness.dark;
    final hue = (widget.transaction.merchantName.hashCode.abs() % 360).toDouble();
    final bgColor =
        HSLColor.fromAHSL(1.0, hue, isDark ? 0.35 : 0.45, isDark ? 0.22 : 0.92)
            .toColor();
    final fgColor =
        HSLColor.fromAHSL(1.0, hue, isDark ? 0.70 : 0.65, isDark ? 0.78 : 0.28)
            .toColor();

    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(tokens.radiusControl),
      ),
      child: Icon(
        _getMerchantIcon(),
        color: fgColor,
        size: 20,
      ),
    );
  }

  Widget _buildAmountSection(
    ThemeData theme,
    FinancialColors fin,
    bool isIncome,
    bool isTransfer,
  ) {
    final signedAmount = isTransfer
        ? widget.transaction.amount
        : widget.transaction.amount * (isIncome ? 1 : -1);
    final amountColor = isTransfer
        ? fin.transfer
        : isIncome
            ? fin.positive
            : theme.colorScheme.onSurface;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        AmountDisplay(
          amount: signedAmount,
          currency: widget.transaction.currency,
          showSign: !isTransfer,
          style: AppTheme.tabularStyle(
            theme.textTheme.titleMedium,
            color: amountColor,
          ),
        ),
        if (widget.showConfidence)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: ConfidenceBadge(
              level: widget.transaction.extractionConfidence.name,
              compact: true,
            ),
          ),
      ],
    );
  }

  Widget _buildLineItemPreview(ThemeData theme, AppTokens tokens) {
    final previewItems = widget.lineItems
        .where((li) =>
            li.type == LineItemType.item &&
            ProductGroupingService.isLikelyProductDescription(li.description))
        .toList();
    if (previewItems.isEmpty) return const SizedBox.shrink();

    final summary = previewItems
        .take(3)
        .map((i) => i.description.trim())
        .join(' • ');
    final extraCount = previewItems.length - 3;

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(tokens.radiusSm),
        ),
        child: Row(
          children: [
            Icon(
              Icons.shopping_bag_outlined,
              size: 14,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                extraCount > 0
                    ? '${previewItems.length} items: $summary (+$extraCount more)'
                    : '${previewItems.length} item(s): $summary',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExpandableSection(
    ThemeData theme,
    AppTokens tokens,
    FinancialColors fin,
  ) {
    return SizeTransition(
      sizeFactor: _expandAnimation,
      child: Column(
        children: [
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(tokens.radiusControl),
              border: Border.all(color: fin.hairlineBorder),
            ),
            child: Column(
              children: [
                if (widget.lineItems.isNotEmpty) ...[
                  ...widget.lineItems
                      .where((li) =>
                          li.type == LineItemType.item &&
                          ProductGroupingService.isLikelyProductDescription(
                              li.description))
                      .map((li) => _buildBreakdownRow(
                            context,
                            li.description,
                            li.amount,
                            fin,
                          )),
                  const Divider(height: 12),
                ],
                if (widget.transaction.subtotalAmount != null)
                  _buildBreakdownRow(
                    context,
                    'Subtotal',
                    widget.transaction.subtotalAmount!,
                    fin,
                  ),
                if (widget.transaction.taxAmount != null)
                  _buildBreakdownRow(
                    context,
                    'Tax',
                    widget.transaction.taxAmount!,
                    fin,
                  ),
                if (widget.transaction.discountAmount != null)
                  _buildBreakdownRow(
                    context,
                    'Discount',
                    -widget.transaction.discountAmount!,
                    fin,
                    isDiscount: true,
                  ),
                if (widget.transaction.tipAmount != null)
                  _buildBreakdownRow(
                    context,
                    'Tip',
                    widget.transaction.tipAmount!,
                    fin,
                  ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 6),
                  child: Divider(height: 1),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Total', style: theme.textTheme.labelLarge),
                    AmountDisplay(
                      amount: widget.transaction.amount,
                      currency: widget.transaction.currency,
                      style: AppTheme.tabularStyle(theme.textTheme.titleSmall),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExpandIndicator(ThemeData theme) {
    return Center(
      child: RotationTransition(
        turns: Tween(begin: 0.0, end: 0.5).animate(_expandAnimation),
        child: Icon(
          Icons.keyboard_arrow_down_rounded,
          size: 20,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildBreakdownRow(
    BuildContext context,
    String label,
    double amount,
    FinancialColors fin, {
    bool isDiscount = false,
  }) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          AmountDisplay(
            amount: amount,
            currency: widget.transaction.currency,
            style: AppTheme.tabularStyle(
              theme.textTheme.bodyMedium,
              color: isDiscount ? fin.positive : theme.colorScheme.onSurface,
            ),
            showSign: isDiscount,
          ),
        ],
      ),
    );
  }

  IconData _getMerchantIcon() {
    if (widget.transaction.kind == TransactionKind.transfer) {
      return Icons.swap_horiz;
    }
    if (widget.transaction.kind == TransactionKind.income) {
      return Icons.south_west_rounded;
    }
    final merchant = widget.transaction.merchantName.toLowerCase();

    if (merchant.contains('amazon')) return Icons.shopping_bag_outlined;
    if (merchant.contains('netflix')) return Icons.movie_outlined;
    if (merchant.contains('spotify')) return Icons.music_note_outlined;
    if (merchant.contains('uber')) return Icons.local_taxi_outlined;
    if (merchant.contains('starbucks') ||
        merchant.contains('coffee') ||
        merchant.contains('cafe')) {
      return Icons.local_cafe_outlined;
    }
    if (merchant.contains('restaurant') ||
        merchant.contains('food') ||
        merchant.contains('chipotle')) {
      return Icons.restaurant_outlined;
    }
    if (merchant.contains('gas') || merchant.contains('fuel')) {
      return Icons.local_gas_station_outlined;
    }
    if (merchant.contains('grocery') || merchant.contains('market')) {
      return Icons.shopping_cart_outlined;
    }

    return Icons.receipt_long_outlined;
  }
}

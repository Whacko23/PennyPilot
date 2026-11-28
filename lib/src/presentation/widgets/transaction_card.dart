import 'package:flutter/material.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/presentation/widgets/amount_display.dart';
import 'package:pennypilot/src/presentation/widgets/confidence_badge.dart';
import 'package:pennypilot/src/services/product_grouping_service.dart';
import 'package:intl/intl.dart';

/// Enhanced transaction card with confidence indicators and line items
class TransactionCard extends StatefulWidget {
  final TransactionModel transaction;
  final VoidCallback? onTap;
  final bool showConfidence;
  final bool expandable;
  final bool isReconciled;
  final List<ReceiptLineItemModel> lineItems;

  const TransactionCard({
    super.key,
    required this.transaction,
    this.onTap,
    this.showConfidence = true,
    this.expandable = true,
    this.isReconciled = false,
    this.lineItems = const [],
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
      duration: const Duration(milliseconds: 200),
      vsync: this,
    );
    _expandAnimation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeInOut,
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
    final dateFormat = DateFormat('MMM d, y');
    final isIncome = widget.transaction.kind == TransactionKind.income;
    final isTransfer = widget.transaction.kind == TransactionKind.transfer;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: theme.shadowColor.withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
        border: Border.all(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.1)),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap ??
              (widget.expandable && widget.transaction.hasLineItems
                  ? _toggleExpanded
                  : null),
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _buildMerchantIcon(theme),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.transaction.merchantName,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              letterSpacing: -0.5,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Text(
                                dateFormat.format(widget.transaction.date),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant
                                      .withValues(alpha: 0.7),
                                ),
                              ),
                              if (widget.isReconciled) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: Colors.green.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    'Linked',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: Colors.green.shade800,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    _buildAmountSection(theme, isIncome, isTransfer),
                  ],
                ),
                if (widget.lineItems.isNotEmpty) _buildLineItemPreview(theme),
                if (widget.expandable && widget.transaction.hasLineItems)
                  _buildExpandableSection(theme),
                if (widget.expandable && widget.transaction.hasLineItems)
                  _buildExpandIndicator(theme),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMerchantIcon(ThemeData theme) {
    // Generate a consistent color based on merchant name
    final colorSeed = widget.transaction.merchantName.hashCode;
    final baseColor = HSLColor.fromAHSL(
      1.0,
      colorSeed % 360.0,
      0.45, // Saturation
      0.80, // Lightness (Pastel)
    ).toColor();

    final iconColor = HSLColor.fromAHSL(
      1.0,
      colorSeed % 360.0,
      0.8, // Higher saturation
      0.30, // Darker for icon
    ).toColor();

    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: baseColor.withValues(alpha: 0.2), // Semi-transparent pastel
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: baseColor.withValues(alpha: 0.4)),
      ),
      child: Icon(
        _getMerchantIcon(),
        color: iconColor,
        size: 22,
      ),
    );
  }

  Widget _buildAmountSection(
    ThemeData theme,
    bool isIncome,
    bool isTransfer,
  ) {
    final signedAmount = isTransfer
        ? widget.transaction.amount
        : widget.transaction.amount * (isIncome ? 1 : -1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        AmountDisplay(
          amount: signedAmount,
          currency: widget.transaction.currency,
          showSign: !isTransfer,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: isTransfer
                ? theme.colorScheme.primary
                : isIncome
                    ? Colors.green.shade600
                    : theme.colorScheme.onSurface,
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

  Widget _buildLineItemPreview(ThemeData theme) {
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
          borderRadius: BorderRadius.circular(10),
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

  Widget _buildExpandableSection(ThemeData theme) {
    return SizeTransition(
      sizeFactor: _expandAnimation,
      child: Column(
        children: [
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color:
                  theme.colorScheme.surfaceContainerLow.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color:
                      theme.colorScheme.outlineVariant.withValues(alpha: 0.1)),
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
                          )),
                  const Divider(height: 12),
                ],
                if (widget.transaction.subtotalAmount != null)
                  _buildBreakdownRow(
                      context, 'Subtotal', widget.transaction.subtotalAmount!),
                if (widget.transaction.taxAmount != null)
                  _buildBreakdownRow(
                      context, 'Tax', widget.transaction.taxAmount!),
                if (widget.transaction.discountAmount != null)
                  _buildBreakdownRow(
                      context, 'Discount', -widget.transaction.discountAmount!,
                      isDiscount: true),
                if (widget.transaction.tipAmount != null)
                  _buildBreakdownRow(
                      context, 'Tip', widget.transaction.tipAmount!),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8.0),
                  child: Divider(height: 1),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Total', style: theme.textTheme.labelLarge),
                    AmountDisplay(
                      amount: widget.transaction.amount,
                      currency: widget.transaction.currency,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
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
          color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
        ),
      ),
    );
  }

  Widget _buildBreakdownRow(
    BuildContext context,
    String label,
    double amount, {
    bool isDiscount = false,
  }) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          AmountDisplay(
            amount: amount,
            currency: widget.transaction.currency,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: isDiscount
                  ? theme.colorScheme.tertiary
                  : theme.colorScheme.onSurface,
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
    final merchant = widget.transaction.merchantName.toLowerCase();

    if (merchant.contains('amazon')) return Icons.shopping_bag;
    if (merchant.contains('netflix')) return Icons.movie;
    if (merchant.contains('spotify')) return Icons.music_note;
    if (merchant.contains('uber')) return Icons.local_taxi;
    if (merchant.contains('starbucks') || merchant.contains('coffee')) {
      return Icons.local_cafe;
    }
    if (merchant.contains('restaurant') || merchant.contains('food')) {
      return Icons.restaurant;
    }
    if (merchant.contains('gas') || merchant.contains('fuel')) {
      return Icons.local_gas_station;
    }
    if (merchant.contains('grocery') || merchant.contains('market')) {
      return Icons.shopping_cart;
    }

    return Icons.receipt_long;
  }
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/budget_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/providers/transaction_provider.dart';
import 'package:pennypilot/src/presentation/screens/transactions/edit_transaction_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/split_transaction_sheet.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/amount_display.dart';
import 'package:pennypilot/src/presentation/widgets/confidence_badge.dart';
import 'package:pennypilot/src/presentation/widgets/details_row.dart';
import 'package:pennypilot/src/presentation/widgets/manual_edit_badge.dart';
import 'package:pennypilot/src/presentation/widgets/scanner/line_item_editor_dialog.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/services/barcode_product_service.dart';
import 'package:pennypilot/src/services/transaction_reconciliation_service.dart';

class TransactionDetailsScreen extends ConsumerWidget {
  final TransactionModel transaction;

  const TransactionDetailsScreen({
    super.key,
    required this.transaction,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final dateFormat = DateFormat('EEEE, MMMM d, y');
    final timeFormat = DateFormat('h:mm a');

    return AdaptiveScaffold(
      appBar: AdaptiveAppBar(
        title: 'Transaction Details',
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final result = await Navigator.of(context).push<bool>(
                AdaptiveScaffold.pageRoute(
                  context,
                  builder: (context) => EditTransactionScreen(
                    transaction: transaction,
                  ),
                ),
              );

              // If edit was successful, pop back to refresh the list
              if (result == true && context.mounted) {
                Navigator.of(context).pop();
              }
            },
            tooltip: 'Edit',
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          tokens.spaceMd,
          tokens.spaceMd,
          tokens.spaceMd,
          tokens.spaceXl + bottomSafe,
        ),
        children: [
          // Merchant Section
          SurfaceCard(
            padding: EdgeInsets.all(tokens.spaceLg),
            child: Column(
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(tokens.radiusCard),
                  ),
                  child: Icon(
                    Icons.receipt_long,
                    size: 36,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                SizedBox(height: tokens.spaceMd),
                Text(
                  transaction.merchantName,
                  style: theme.textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                if (transaction.isManuallyEdited) ...[
                  SizedBox(height: tokens.spaceSm),
                  const ManualEditBadge(compact: false),
                ],
                if (transaction.rawMerchantName != null &&
                    transaction.rawMerchantName !=
                        transaction.merchantName) ...[
                  SizedBox(height: tokens.spaceSm),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(tokens.radiusSm),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.auto_fix_high,
                          size: 14,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Original: ${transaction.rawMerchantName}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                SizedBox(height: tokens.spaceMd),
                AmountDisplay(
                  amount: transaction.amount,
                  currency: transaction.currency,
                  style: AppTheme.tabularStyle(theme.textTheme.displaySmall)
                      .copyWith(fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),

          SizedBox(height: tokens.spaceMd),

          // Details Section
          SurfaceCard(
            title: 'Details',
            padding: EdgeInsets.fromLTRB(
              tokens.spaceMd,
              tokens.spaceSm,
              tokens.spaceMd,
              tokens.spaceMd,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DetailsRow(
                  icon: Icons.calendar_today,
                  label: 'Date',
                  value: dateFormat.format(transaction.date),
                ),
                DetailsRow(
                  icon: Icons.access_time,
                  label: 'Time',
                  value: timeFormat.format(transaction.date),
                ),
                DetailsRow(
                  icon: transaction.kind == TransactionKind.income
                      ? Icons.arrow_downward
                      : transaction.kind == TransactionKind.transfer
                          ? Icons.swap_horiz
                          : Icons.arrow_upward,
                  label: 'Type',
                  value: transaction.kind.name[0].toUpperCase() +
                      transaction.kind.name.substring(1),
                ),
                if (transaction.accountId != null)
                  DetailsRow(
                    icon: Icons.account_balance_wallet_outlined,
                    label: transaction.kind == TransactionKind.transfer
                        ? 'From Account'
                        : 'Account',
                    value: ref
                            .watch(accountsDebtServiceProvider)
                            .findById(transaction.accountId!)
                            ?.displayLabel ??
                        transaction.accountId!,
                  ),
                if (transaction.kind == TransactionKind.transfer &&
                    transaction.toAccountId != null)
                  DetailsRow(
                    icon: Icons.credit_card_outlined,
                    label: 'To Account',
                    value: ref
                            .watch(accountsDebtServiceProvider)
                            .findById(transaction.toAccountId!)
                            ?.displayLabel ??
                        transaction.toAccountId!,
                  ),
                if (transaction.isRecurring)
                  const DetailsRow(
                    icon: Icons.repeat,
                    label: 'Recurring',
                    value: 'Yes',
                  ),
                if (transaction.category != null)
                  DetailsRow(
                    icon: Icons.category,
                    label: 'Category',
                    value: transaction.category!,
                  ),
                DetailsRow(
                  icon: Icons.attach_money,
                  label: 'Currency',
                  value: transaction.currency,
                ),
              ],
            ),
          ),

          SizedBox(height: tokens.spaceMd),

          if (transaction.id > 0) ...[
            _ReconciliationStatusCard(transaction: transaction),
            SizedBox(height: tokens.spaceMd),
          ],

          // Breakdown Section (if available)
          if (transaction.hasLineItems) ...[
            if (transaction.id > 0)
              _ReceiptItemsCard(
                transactionId: transaction.id,
                currency: transaction.currency,
              ),
            if (transaction.id > 0) SizedBox(height: tokens.spaceMd),
            SurfaceCard(
              title: 'Breakdown',
              padding: EdgeInsets.fromLTRB(
                tokens.spaceMd,
                tokens.spaceSm,
                tokens.spaceMd,
                tokens.spaceMd,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (transaction.subtotalAmount != null)
                    _buildBreakdownRow(
                      context,
                      'Subtotal',
                      transaction.subtotalAmount!,
                      transaction.currency,
                    ),
                  if (transaction.taxAmount != null)
                    _buildBreakdownRow(
                      context,
                      'Tax',
                      transaction.taxAmount!,
                      transaction.currency,
                    ),
                  if (transaction.discountAmount != null)
                    _buildBreakdownRow(
                      context,
                      'Discount',
                      -transaction.discountAmount!,
                      transaction.currency,
                      isDiscount: true,
                    ),
                  if (transaction.tipAmount != null)
                    _buildBreakdownRow(
                      context,
                      'Tip',
                      transaction.tipAmount!,
                      transaction.currency,
                    ),
                  const Divider(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Total',
                        style: theme.textTheme.titleMedium,
                      ),
                      AmountDisplay(
                        amount: transaction.amount,
                        currency: transaction.currency,
                        style: AppTheme.tabularStyle(theme.textTheme.titleLarge)
                            .copyWith(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(height: tokens.spaceMd),
          ],

          // Extraction Info Section
          SurfaceCard(
            title: 'Extraction Information',
            padding: EdgeInsets.fromLTRB(
              tokens.spaceMd,
              tokens.spaceSm,
              tokens.spaceMd,
              tokens.spaceMd,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Confidence',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    ConfidenceBadge(
                      level: transaction.extractionConfidence.name,
                      compact: false,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Has Line Items',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    Icon(
                      transaction.hasLineItems
                          ? Icons.check_circle
                          : Icons.cancel,
                      color: transaction.hasLineItems
                          ? fin.positive
                          : theme.colorScheme.outline,
                      size: 20,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'User Verified',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    Icon(
                      transaction.userVerified
                          ? Icons.verified
                          : Icons.pending,
                      color: transaction.userVerified
                          ? fin.transfer
                          : theme.colorScheme.outline,
                      size: 20,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Source',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          transaction.origin ==
                                  TransactionOrigin.emailDetected
                              ? Icons.email_outlined
                              : transaction.origin == TransactionOrigin.manual
                                  ? Icons.edit_outlined
                                  : Icons.file_upload_outlined,
                          size: 16,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          transaction.origin ==
                                  TransactionOrigin.emailDetected
                              ? 'Email'
                              : transaction.origin == TransactionOrigin.manual
                                  ? 'Manual Entry'
                                  : 'Imported',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),

          SizedBox(height: tokens.spaceMd),

          // Notes Section
          if (transaction.notes != null) ...[
            SurfaceCard(
              title: 'Notes',
              padding: EdgeInsets.fromLTRB(
                tokens.spaceMd,
                tokens.spaceSm,
                tokens.spaceMd,
                tokens.spaceMd,
              ),
              child: Text(
                transaction.notes!,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            SizedBox(height: tokens.spaceMd),
          ],

          // Action Buttons
          Row(
            children: [
              Expanded(
                child: AdaptiveButton(
                  onPressed: () async {
                    try {
                      final updated = transaction
                        ..userVerified = !transaction.userVerified;
                      await ref
                          .read(transactionRepositoryProvider)
                          .updateTransaction(updated);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                              content: Text(updated.userVerified
                                  ? 'Marked as verified'
                                  : 'Unverified')),
                        );
                      }
                    } catch (e) {
                      debugPrint('Action fail: $e');
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Fixed-safe: $e')),
                        );
                      }
                    }
                  },
                  icon: transaction.userVerified
                      ? Icons.verified_user
                      : Icons.verified_outlined,
                  label: transaction.userVerified ? 'Unverify' : 'Verify',
                  variant: AdaptiveButtonVariant.outlined,
                  expanded: true,
                ),
              ),
              SizedBox(width: tokens.spaceMd),
              Expanded(
                child: AdaptiveButton(
                  onPressed: () async {
                    try {
                      final newNote = await AdaptiveDialog.show<String>(
                        context: context,
                        builder: (_) => _TransactionNoteDialog(
                          initialNote: transaction.notes ?? '',
                        ),
                      );

                      if (newNote != null && context.mounted) {
                        final updated = transaction
                          ..notes = newNote
                          ..isManuallyEdited = true;
                        await ref
                            .read(transactionRepositoryProvider)
                            .updateTransaction(updated);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Note saved')),
                          );
                        }
                      }
                    } catch (e) {
                      debugPrint('Action fail: $e');
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Fixed-safe: $e')),
                        );
                      }
                    }
                  },
                  icon: Icons.note_add_outlined,
                  label: 'Note',
                  expanded: true,
                ),
              ),
            ],
          ),

          SizedBox(height: tokens.spaceMd),
          AdaptiveButton(
            onPressed: () {
              AdaptiveSheet.show<void>(
                context: context,
                builder: (context) => SplitTransactionSheet(
                  transaction: transaction,
                ),
              );
            },
            icon: Icons.call_split,
            label: 'Split Bill',
            variant: AdaptiveButtonVariant.outlined,
            expanded: true,
          ),
          if (transaction.id > 0)
            _TransactionSplitsCard(
              transactionId: transaction.id,
              currency: transaction.currency,
            ),
        ],
      ),
    );
  }

  Widget _buildBreakdownRow(
    BuildContext context,
    String label,
    double amount,
    String currency, {
    bool isDiscount = false,
  }) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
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
            currency: currency,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: isDiscount
                  ? theme.colorScheme.tertiary
                  : theme.colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
            showSign: isDiscount,
          ),
        ],
      ),
    );
  }
}

class _ReconciliationStatusCard extends ConsumerStatefulWidget {
  final TransactionModel transaction;

  const _ReconciliationStatusCard({required this.transaction});

  @override
  ConsumerState<_ReconciliationStatusCard> createState() =>
      _ReconciliationStatusCardState();
}

class _ReconciliationStatusCardState
    extends ConsumerState<_ReconciliationStatusCard> {
  bool _isSearching = false;

  Future<void> _findAndLinkBankMatch() async {
    if (_isSearching) return;
    setState(() => _isSearching = true);
    try {
      final isar = ref.read(isarProvider);
      final recService = ref.read(transactionReconciliationServiceProvider);
      final tx = widget.transaction;
      final candidates = await recService.findMatchesForReceipt(
        isar: isar,
        date: tx.date,
        amount: tx.amount,
        merchantName: tx.merchantName,
        rawMerchantName: tx.rawMerchantName,
        kind: tx.kind,
        excludeTransactionId: tx.id,
      );
      final bankCandidates = candidates
          .where((c) => c.kind == TransactionMatchKind.bankTransaction)
          .toList();

      if (!mounted) return;
      if (bankCandidates.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No unlinked matching bank statement entry found within ±4 days.',
            ),
          ),
        );
        return;
      }

      final pick = bankCandidates.first;
      final confirm = await AdaptiveDialog.confirm(
        context,
        title: 'Link With Bank Entry?',
        message: 'Merge "${pick.transaction.merchantName}" '
            '(${DateFormat.yMMMd().format(pick.transaction.date)}, '
            '\$${pick.transaction.amount.toStringAsFixed(2)}) into this receipt '
            'and remove the duplicate bank row?',
        confirmLabel: 'Merge & Link',
      );

      if (!confirm || !mounted) return;

      final pickLink = pick.existingLink;
      await recService.markBankStatementLinked(
        transactionId: tx.id,
        statementSource: pickLink?.bankStatementSource ?? 'Bank Statement',
        rawDescriptor:
            pickLink?.bankRawDescriptor ?? pick.transaction.rawMerchantName ?? pick.transaction.merchantName,
        postedDate: pick.transaction.date,
        alsoHasReceipt: true,
        existingMerchant: tx.merchantName,
        existingDate: tx.date,
      );
      await isar.writeTxn(() async {
        final refreshed = await isar.transactionModels.get(tx.id);
        if (refreshed != null) {
          refreshed.userVerified = true;
          refreshed.updatedAt = DateTime.now();
          final note =
              'Linked bank entry (${pick.transaction.rawMerchantName ?? pick.transaction.merchantName})';
          refreshed.notes = (refreshed.notes == null || refreshed.notes!.isEmpty)
              ? note
              : '${refreshed.notes}\n$note';
          await isar.transactionModels.put(refreshed);
        }
        await isar.transactionModels.delete(pick.transaction.id);
      });
      await recService.removeLink(pick.transaction.id);
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Linked receipt and bank entry.')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSearching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recService = ref.watch(transactionReconciliationServiceProvider);
    final link = recService.getLink(widget.transaction.id);
    final isBank = recService.isStatementTransaction(widget.transaction, link);
    final isReceipt = recService.isReceiptTransaction(widget.transaction, link);

    if (!isBank && !isReceipt) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final fullyLinked = isBank && isReceipt;
    final imgPath = link?.receiptImagePath;
    final hasImage = imgPath != null && File(imgPath).existsSync();

    return SurfaceCard(
      padding: EdgeInsets.all(tokens.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                fullyLinked ? Icons.verified_outlined : Icons.link,
                size: 20,
                color: fullyLinked ? fin.positive : theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  fullyLinked
                      ? 'Reconciled: Receipt + Bank Statement'
                      : isReceipt
                          ? 'Itemized Receipt'
                          : 'Bank Statement Entry',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: fullyLinked ? fin.positive : null,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (isReceipt)
                Chip(
                  avatar: const Icon(Icons.receipt_long, size: 16),
                  label: Text(
                    link?.receiptDate != null
                        ? 'Receipt ${DateFormat.MMMd().format(link!.receiptDate!)}'
                        : 'Receipt Attached',
                    style: theme.textTheme.labelSmall,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              if (isBank)
                Chip(
                  avatar: const Icon(Icons.account_balance, size: 16),
                  label: Text(
                    link?.bankStatementSource ?? 'Bank Statement',
                    style: theme.textTheme.labelSmall,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          if (link?.bankRawDescriptor != null) ...[
            const SizedBox(height: 6),
            Text(
              'Bank descriptor: ${link!.bankRawDescriptor}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (hasImage) ...[
            const SizedBox(height: 12),
            InkWell(
              borderRadius: BorderRadius.circular(tokens.radiusControl),
              onTap: () {
                AdaptiveDialog.show<void>(
                  context: context,
                  builder: (ctx) => Dialog(
                    child: InteractiveViewer(
                      child: Image.file(File(imgPath)),
                    ),
                  ),
                );
              },
              child: ClipRRect(
                borderRadius: BorderRadius.circular(tokens.radiusControl),
                child: Image.file(
                  File(imgPath),
                  height: 120,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
              ),
            ),
          ],
          if (isReceipt && !isBank) ...[
            const SizedBox(height: 8),
            AdaptiveButton(
              onPressed: _isSearching ? null : _findAndLinkBankMatch,
              icon: Icons.link,
              label: 'Find & Link Matching Bank Entry',
              variant: AdaptiveButtonVariant.outlined,
              isLoading: _isSearching,
            ),
          ],
        ],
      ),
    );
  }
}

class _ReceiptItemsCard extends ConsumerWidget {
  final int transactionId;
  final String currency;

  const _ReceiptItemsCard({
    required this.transactionId,
    required this.currency,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemsAsync = ref.watch(lineItemsForTransactionProvider(transactionId));
    final barcodeService = ref.watch(barcodeProductServiceProvider);
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);

    return itemsAsync.when(
      data: (items) {
        final purchaseItems =
            items.where((i) => i.type == LineItemType.item).toList();
        if (purchaseItems.isEmpty) return const SizedBox.shrink();

        return SurfaceCard(
          padding: EdgeInsets.all(tokens.spaceMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Itemized Receipt (${purchaseItems.length})',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _addSavedItem(context, ref, items.length),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ...purchaseItems.map((item) {
                final meta = barcodeService.getLineItemMetadata(item.id);
                final needsId = meta?.needsIdentification == true ||
                    (meta?.barcode != null &&
                        meta?.resolvedBy == null &&
                        BarcodeProductService.looksAbbreviatedOrBrandOnly(
                            item.description));
                return InkWell(
                  borderRadius: BorderRadius.circular(tokens.radiusSm),
                  onTap: () => _editOrIdentifySavedItem(
                    context,
                    ref,
                    item,
                    meta,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.description,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              Wrap(
                                spacing: 8,
                                runSpacing: 2,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (meta?.barcode != null)
                                    Text(
                                      'UPC ${meta!.barcode}',
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  if (needsId)
                                    Text(
                                      'Identify Barcode',
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                        color: fin.warning,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    )
                                  else
                                    Text(
                                      'Tap to edit or scan UPC',
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        AmountDisplay(
                          amount: item.amount,
                          currency: currency,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
    );
  }

  Future<void> _addSavedItem(
    BuildContext context,
    WidgetRef ref,
    int orderIndex,
  ) async {
    final symbol = CurrencyInfo.getSymbol(currency);
    final res = await showLineItemEditorDialog(
      context: context,
      barcodeService: ref.read(barcodeProductServiceProvider),
      title: 'Add Receipt Item',
      currencySymbol: symbol,
      allowDelete: false,
    );
    if (res == null || res.deleted) return;

    final isar = ref.read(isarProvider);
    final barcodeService = ref.read(barcodeProductServiceProvider);
    final newItem = ReceiptLineItemModel()
      ..transactionId = transactionId
      ..description = res.description
      ..amount = res.amount
      ..type = LineItemType.item
      ..order = orderIndex
      ..createdAt = DateTime.now();

    late int savedId;
    await isar.writeTxn(() async {
      savedId = await isar.receiptLineItemModels.put(newItem);
      final tx = await isar.transactionModels.get(transactionId);
      if (tx != null && !tx.hasLineItems) {
        tx.hasLineItems = true;
        await isar.transactionModels.put(tx);
      }
    });

    if (res.barcode != null) {
      await barcodeService.saveLineItemMetadata(
        savedId,
        LineItemMetadata(
          barcode: res.barcode,
          rawDescription: res.description,
          needsIdentification: false,
          resolvedBy: 'user',
        ),
      );
      await barcodeService.teachProduct(
        barcode: res.barcode,
        productName: res.description,
      );
    }
    ref.invalidate(lineItemsForTransactionProvider(transactionId));
  }

  Future<void> _editOrIdentifySavedItem(
    BuildContext context,
    WidgetRef ref,
    ReceiptLineItemModel item,
    LineItemMetadata? meta,
  ) async {
    final changed = await editOrIdentifySavedLineItem(
      context: context,
      isar: ref.read(isarProvider),
      barcodeService: ref.read(barcodeProductServiceProvider),
      item: item,
      currency: currency,
    );
    if (changed) {
      ref.invalidate(lineItemsForTransactionProvider(transactionId));
    }
  }
}

class _TransactionNoteDialog extends StatefulWidget {
  final String initialNote;
  const _TransactionNoteDialog({required this.initialNote});

  @override
  State<_TransactionNoteDialog> createState() => _TransactionNoteDialogState();
}

class _TransactionNoteDialogState extends State<_TransactionNoteDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialNote);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add Note'),
      content: TextField(
        controller: _controller,
        decoration: const InputDecoration(
          hintText: 'Enter your note here...',
          border: OutlineInputBorder(),
        ),
        maxLines: 3,
        autofocus: true,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _TransactionSplitsCard extends ConsumerWidget {
  final int transactionId;
  final String currency;

  const _TransactionSplitsCard({
    required this.transactionId,
    required this.currency,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final splitsAsync = ref.watch(allSplitsProvider);
    return splitsAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (allSplits) {
        final mine = allSplits
            .where((s) => s.split.transactionId == transactionId)
            .toList();
        if (mine.isEmpty) return const SizedBox.shrink();

        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SurfaceCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Bill Splits (${mine.length})',
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                ...mine.map(
                  (entry) => CheckboxListTile.adaptive(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: entry.split.isReimbursed,
                    title: Text(entry.split.participant),
                    subtitle: Text(
                      entry.split.isReimbursed
                          ? 'Reimbursed'
                          : 'Awaiting reimbursement',
                    ),
                    secondary: AmountDisplay(
                      amount: entry.split.amount,
                      currency: currency,
                    ),
                    onChanged: (checked) async {
                      await ref
                          .read(budgetServiceProvider)
                          .markSplitReimbursed(
                            entry.split.id,
                            checked ?? false,
                          );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

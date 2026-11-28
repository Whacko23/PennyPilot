import 'dart:io';

import 'package:flutter/material.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/presentation/widgets/confidence_badge.dart';
import 'package:pennypilot/src/presentation/widgets/amount_display.dart';
import 'package:pennypilot/src/presentation/widgets/details_row.dart';
import 'package:pennypilot/src/presentation/widgets/manual_edit_badge.dart';
import 'package:pennypilot/src/presentation/widgets/scanner/line_item_editor_dialog.dart';
import 'package:pennypilot/src/presentation/screens/transactions/edit_transaction_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/split_transaction_sheet.dart';
import 'package:intl/intl.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/budget_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/providers/transaction_provider.dart';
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
    final dateFormat = DateFormat('EEEE, MMMM d, y');
    final timeFormat = DateFormat('h:mm a');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Transaction Details'),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit),
            onPressed: () async {
              final result = await Navigator.of(context).push<bool>(
                MaterialPageRoute(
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
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
        children: [
          // Merchant Section
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Icon(
                      Icons.receipt_long,
                      size: 40,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    transaction.merchantName,
                    style: theme.textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  if (transaction.isManuallyEdited) ...[
                    const SizedBox(height: 8),
                    const ManualEditBadge(compact: false),
                  ],
                  if (transaction.rawMerchantName != null &&
                      transaction.rawMerchantName !=
                          transaction.merchantName) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(8),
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
                  const SizedBox(height: 16),
                  AmountDisplay(
                    amount: transaction.amount,
                    currency: transaction.currency,
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Details Section
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Details',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 16),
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
                    DetailsRow(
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
          ),

          const SizedBox(height: 16),

          if (transaction.id > 0) ...[
            _ReconciliationStatusCard(transaction: transaction),
            const SizedBox(height: 16),
          ],

          // Breakdown Section (if available)
          if (transaction.hasLineItems) ...[
            if (transaction.id > 0)
              _ReceiptItemsCard(
                transactionId: transaction.id,
                currency: transaction.currency,
              ),
            if (transaction.id > 0) const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Breakdown',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 16),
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
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Extraction Info Section
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Extraction Information',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 16),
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
                            ? Colors.green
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
                            ? Colors.blue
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
                                ? Icons.email
                                : transaction.origin == TransactionOrigin.manual
                                    ? Icons.edit
                                    : Icons.file_upload,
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
          ),

          const SizedBox(height: 16),

          // Notes Section
          if (transaction.notes != null) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Notes',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      transaction.notes!,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Action Buttons
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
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
                  icon: Icon(transaction.userVerified
                      ? Icons.verified_user
                      : Icons.verified),
                  label: Text(transaction.userVerified ? 'Unverify' : 'Verify'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () async {
                    try {
                      final newNote = await showDialog<String>(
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
                  icon: const Icon(Icons.note_add),
                  label: const Text('Note'),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  builder: (context) => SplitTransactionSheet(
                    transaction: transaction,
                  ),
                );
              },
              icon: const Icon(Icons.call_split),
              label: const Text('Split Bill'),
            ),
          ),
          if (transaction.id > 0)
            _TransactionSplitsCard(
              transactionId: transaction.id,
              currency: transaction.currency,
            ),
          const SizedBox(height: 32),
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
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Link With Bank Entry?'),
          content: Text(
            'Merge "${pick.transaction.merchantName}" '
            '(${DateFormat.yMMMd().format(pick.transaction.date)}, '
            '\$${pick.transaction.amount.toStringAsFixed(2)}) into this receipt '
            'and remove the duplicate bank row?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Merge & Link'),
            ),
          ],
        ),
      );

      if (confirm != true || !mounted) return;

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
    final fullyLinked = isBank && isReceipt;
    final imgPath = link?.receiptImagePath;
    final hasImage = imgPath != null && File(imgPath).existsSync();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  fullyLinked ? Icons.verified_outlined : Icons.link,
                  size: 20,
                  color: fullyLinked
                      ? Colors.green.shade700
                      : theme.colorScheme.primary,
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
                      color: fullyLinked ? Colors.green.shade800 : null,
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
                borderRadius: BorderRadius.circular(10),
                onTap: () {
                  showDialog<void>(
                    context: context,
                    builder: (ctx) => Dialog(
                      child: InteractiveViewer(
                        child: Image.file(File(imgPath)),
                      ),
                    ),
                  );
                },
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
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
              OutlinedButton.icon(
                onPressed: _isSearching ? null : _findAndLinkBankMatch,
                icon: _isSearching
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.link, size: 18),
                label: const Text('Find & Link Matching Bank Entry'),
              ),
            ],
          ],
        ),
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

    return itemsAsync.when(
      data: (items) {
        final purchaseItems =
            items.where((i) => i.type == LineItemType.item).toList();
        if (purchaseItems.isEmpty) return const SizedBox.shrink();

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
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
                    borderRadius: BorderRadius.circular(8),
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
                                          color: theme
                                              .colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    if (needsId)
                                      Text(
                                        'Identify Barcode',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                          color: Colors.orange.shade800,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      )
                                    else
                                      Text(
                                        'Tap to edit or scan UPC',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                          color: theme
                                              .colorScheme.onSurfaceVariant,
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

        return Card(
          margin: const EdgeInsets.only(top: 12),
          child: Padding(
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
                  (entry) => CheckboxListTile(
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

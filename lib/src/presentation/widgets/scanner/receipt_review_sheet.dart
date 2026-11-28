import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/data/models/category_model.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/widgets/confidence_badge.dart';
import 'package:pennypilot/src/presentation/widgets/scanner/line_item_editor_dialog.dart';
import 'package:pennypilot/src/services/barcode_product_service.dart';
import 'package:pennypilot/src/services/receipt_extraction_service.dart';
import 'package:pennypilot/src/services/transaction_reconciliation_service.dart';

/// Reusable review & save widget for OCR-analyzed receipts.
class ReceiptReviewCard extends ConsumerStatefulWidget {
  final ExtractionResult result;
  final File? imageFile;
  final VoidCallback? onSaved;
  final bool isModalSheet;

  const ReceiptReviewCard({
    super.key,
    required this.result,
    this.imageFile,
    this.onSaved,
    this.isModalSheet = false,
  });

  @override
  ConsumerState<ReceiptReviewCard> createState() => _ReceiptReviewCardState();
}

class _ReceiptReviewCardState extends ConsumerState<ReceiptReviewCard> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _merchantController;
  late TextEditingController _amountController;
  late DateTime _selectedDate;
  bool _isSaving = false;
  bool _isLookingUpBarcodes = false;
  String? _detectedCategoryName;
  int? _detectedCategoryId;
  List<LineItemData> _items = [];
  List<ReconciliationCandidate> _matchCandidates = const [];
  int? _selectedMatchTxId;
  bool _linkToMatch = true;

  @override
  void initState() {
    super.initState();
    _initFromResult();
  }

  @override
  void didUpdateWidget(covariant ReceiptReviewCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.result != widget.result) {
      _merchantController.dispose();
      _amountController.dispose();
      _initFromResult();
    }
  }

  void _initFromResult() {
    _merchantController =
        TextEditingController(text: widget.result.merchantName);
    _amountController = TextEditingController(
      text: widget.result.totalAmount > 0
          ? widget.result.totalAmount.toStringAsFixed(2)
          : '',
    );
    _selectedDate = widget.result.date;
    _items = List<LineItemData>.from(widget.result.lineItems);
    _resolveCategory(widget.result.merchantName);
    _refreshMatchCandidates();
  }

  Future<void> _refreshMatchCandidates() async {
    try {
      final parsedAmount = double.tryParse(
            _amountController.text.trim().replaceAll(',', '.'),
          ) ??
          widget.result.totalAmount;
      if (parsedAmount <= 0) {
        if (mounted) {
          setState(() {
            _matchCandidates = const [];
            _selectedMatchTxId = null;
          });
        }
        return;
      }

      final reconciliation = ref.read(transactionReconciliationServiceProvider);
      final isar = ref.read(isarProvider);
      final matches = await reconciliation.findMatchesForReceipt(
        isar: isar,
        date: _selectedDate,
        amount: parsedAmount,
        merchantName: _merchantController.text.trim(),
        rawMerchantName: widget.result.rawMerchantName,
      );
      if (!mounted) return;
      setState(() {
        _matchCandidates = matches;
        if (matches.isNotEmpty) {
          final stillPresent =
              matches.any((m) => m.transaction.id == _selectedMatchTxId);
          if (!stillPresent) {
            _selectedMatchTxId = matches.first.transaction.id;
            _linkToMatch = true;
          }
        } else {
          _selectedMatchTxId = null;
        }
      });
    } catch (_) {
      // Safe fallback when Isar isn't mounted (e.g. isolated widget preview)
    }
  }

  Future<void> _lookupAllBarcodes() async {
    if (_isLookingUpBarcodes) return;
    setState(() => _isLookingUpBarcodes = true);
    try {
      final service = ref.read(barcodeProductServiceProvider);
      var resolvedCount = 0;
      for (var i = 0; i < _items.length; i++) {
        final item = _items[i];
        if (item.barcode == null) continue;
        final hit = await service.lookupBarcode(item.barcode!);
        if (hit != null) {
          _items[i] = item.copyWith(
            description: hit.productName,
            needsIdentification: false,
            resolvedBy: hit.source,
          );
          resolvedCount++;
        }
      }
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              resolvedCount > 0
                  ? 'Identified $resolvedCount item(s) from barcode lookup.'
                  : 'No additional barcode matches found. Tap any item to name or enter its barcode.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLookingUpBarcodes = false);
    }
  }

  Future<void> _identifyItemDialog(int index) async {
    final item = _items[index];
    final appCurrency = ref.read(appStateProvider).currencyCode;
    final symbol = CurrencyInfo.getSymbol(appCurrency);
    final res = await showLineItemEditorDialog(
      context: context,
      barcodeService: ref.read(barcodeProductServiceProvider),
      title: 'Edit & Identify Item',
      initialDescription: item.description,
      initialAmount: item.amount,
      initialBarcode: item.barcode,
      rawDescription: item.rawDescription,
      currencySymbol: symbol,
      allowDelete: true,
    );

    if (res == null || !mounted) return;
    if (res.deleted) {
      setState(() {
        _items.removeAt(index);
      });
      return;
    }
    setState(() {
      _items[index] = item.copyWith(
        description: res.description,
        amount: res.amount,
        barcode: res.barcode ?? item.barcode,
        needsIdentification: false,
        resolvedBy: 'user',
      );
    });
  }

  Future<void> _addLineItemDialog() async {
    final appCurrency = ref.read(appStateProvider).currencyCode;
    final symbol = CurrencyInfo.getSymbol(appCurrency);
    final res = await showLineItemEditorDialog(
      context: context,
      barcodeService: ref.read(barcodeProductServiceProvider),
      title: 'Add Receipt Item',
      currencySymbol: symbol,
      allowDelete: false,
    );
    if (res == null || res.deleted || !mounted) return;
    setState(() {
      _items.add(LineItemData(
        description: res.description,
        amount: res.amount,
        type: LineItemType.item,
        order: _items.length,
        barcode: res.barcode,
        rawDescription: res.description,
        needsIdentification: false,
        resolvedBy: 'user',
      ));
    });
  }

  Future<void> _resolveCategory(String merchantName) async {
    try {
      final categorizationService = ref.read(categorizationServiceProvider);
      final categoryId =
          await categorizationService.categorizeMerchant(merchantName);
      if (categoryId != null) {
        final isar = ref.read(isarProvider);
        final category = await isar.categoryModels.get(categoryId);
        if (mounted) {
          setState(() {
            _detectedCategoryId = categoryId;
            _detectedCategoryName = category?.name;
          });
        }
      }
    } catch (_) {
      // Optional category lookup
    }
  }

  @override
  void dispose() {
    _merchantController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
      _refreshMatchCandidates();
    }
  }

  ReconciliationCandidate? get _activeMatch {
    if (_selectedMatchTxId == null) return null;
    for (final c in _matchCandidates) {
      if (c.transaction.id == _selectedMatchTxId) return c;
    }
    return null;
  }

  Future<void> _saveTransaction() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);

    try {
      final isar = ref.read(isarProvider);
      final categorizationService = ref.read(categorizationServiceProvider);
      final reconciliationService =
          ref.read(transactionReconciliationServiceProvider);
      final barcodeService = ref.read(barcodeProductServiceProvider);
      final appCurrency = ref.read(appStateProvider).currencyCode;

      final merchantName = _merchantController.text.trim();
      final amount = double.parse(
        _amountController.text.trim().replaceAll(',', '.'),
      );

      int? categoryId = _detectedCategoryId;
      if (categoryId == null) {
        try {
          categoryId =
              await categorizationService.categorizeMerchant(merchantName);
        } catch (e) {
          debugPrint('Categorization warning: $e');
        }
      }

      final purchaseItems = _items
          .where((item) => item.type == LineItemType.item)
          .toList();
      final match = _linkToMatch ? _activeMatch : null;

      final savedLineItems = <({int id, LineItemData item})>[];
      late int savedTxId;
      var wasLinked = false;

      if (match != null) {
        final lineModels = <ReceiptLineItemModel>[];
        for (var idx = 0; idx < _items.length; idx++) {
          final item = _items[idx];
          lineModels.add(ReceiptLineItemModel()
            ..description = item.description
            ..amount = item.amount
            ..type = item.type
            ..order = idx
            ..createdAt = DateTime.now());
        }
        final res = await reconciliationService.linkScannedReceiptToExisting(
          isar: isar,
          targetTransactionId: match.transaction.id,
          merchantName: merchantName,
          rawMerchantName: widget.result.rawMerchantName,
          totalAmount: amount,
          subtotalAmount: widget.result.subtotalAmount,
          taxAmount: widget.result.taxAmount,
          tipAmount: widget.result.tipAmount,
          discountAmount: widget.result.discountAmount,
          receiptDate: _selectedDate,
          categoryId: categoryId,
          categoryName: _detectedCategoryName,
          confidence: widget.result.overallConfidence,
          lineItems: lineModels,
          receiptImageFile: widget.imageFile,
        );
        savedTxId = res.transactionId;
        for (var i = 0; i < res.savedLineItemIds.length && i < _items.length; i++) {
          savedLineItems.add((id: res.savedLineItemIds[i], item: _items[i]));
        }
        wasLinked = true;
      } else {
        final newTransaction = TransactionModel()
          ..merchantName = merchantName
          ..rawMerchantName = widget.result.rawMerchantName
          ..amount = amount
          ..subtotalAmount = widget.result.subtotalAmount
          ..taxAmount = widget.result.taxAmount
          ..tipAmount = widget.result.tipAmount
          ..discountAmount = widget.result.discountAmount
          ..date = _selectedDate
          ..createdAt = DateTime.now()
          ..updatedAt = DateTime.now()
          ..currency = appCurrency
          ..origin = TransactionOrigin.imported
          ..kind = TransactionKind.expense
          ..extractionConfidence = widget.result.overallConfidence
          ..hasLineItems = purchaseItems.isNotEmpty
          ..category = _detectedCategoryName
          ..categoryId = categoryId;

        await isar.writeTxn(() async {
          savedTxId = await isar.transactionModels.put(newTransaction);
          for (var idx = 0; idx < _items.length; idx++) {
            final item = _items[idx];
            final lineItem = ReceiptLineItemModel()
              ..transactionId = savedTxId
              ..description = item.description
              ..amount = item.amount
              ..type = item.type
              ..order = idx
              ..createdAt = DateTime.now();
            final lineItemId = await isar.receiptLineItemModels.put(lineItem);
            savedLineItems.add((id: lineItemId, item: item));
          }
        });

        final imgPath = widget.imageFile != null
            ? await reconciliationService.persistReceiptImage(
                widget.imageFile!,
                savedTxId,
              )
            : null;
        await reconciliationService.markReceiptLinked(
          transactionId: savedTxId,
          receiptMerchant: merchantName,
          receiptDate: _selectedDate,
          receiptImagePath: imgPath,
        );
      }

      for (final saved in savedLineItems) {
        final it = saved.item;
        if (it.barcode != null ||
            it.needsIdentification ||
            it.resolvedBy != null) {
          await barcodeService.saveLineItemMetadata(
            saved.id,
            LineItemMetadata(
              barcode: it.barcode,
              rawDescription: it.rawDescription ?? it.description,
              needsIdentification: it.needsIdentification,
              resolvedBy: it.resolvedBy,
            ),
          );
          if (it.resolvedBy == 'user') {
            await barcodeService.teachProduct(
              barcode: it.barcode,
              rawText: it.rawDescription,
              productName: it.description,
            );
          }
        }
      }

      ref.invalidate(lineItemsForTransactionProvider(savedTxId));

      // Refresh subscription intelligence with new transaction
      try {
        await ref
            .read(subscriptionIntelligenceServiceProvider)
            .detectSubscriptions();
      } catch (e) {
        debugPrint('Subscription detection warning: $e');
      }

      if (mounted) {
        final symbol = CurrencyInfo.getSymbol(appCurrency);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              wasLinked
                  ? 'Linked receipt items to ${match!.transaction.merchantName} ($symbol${amount.toStringAsFixed(2)})'
                  : 'Saved $merchantName ($symbol${amount.toStringAsFixed(2)})',
            ),
          ),
        );
        widget.onSaved?.call();
      }
    } catch (e) {
      debugPrint('Error saving receipt transaction: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save transaction: $e'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appCurrency = ref.watch(appStateProvider).currencyCode;
    final currencySymbol = CurrencyInfo.getSymbol(appCurrency);
    final purchaseItems = _items
        .asMap()
        .entries
        .where((e) => e.value.type == LineItemType.item)
        .toList();
    final hasAnyBarcode = purchaseItems.any((e) => e.value.barcode != null);

    return Card(
      elevation: widget.isModalSheet ? 0 : 1,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Analyzed Receipt',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  ConfidenceBadge(
                    level: widget.result.overallConfidence.name,
                    compact: false,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Chip(
                    avatar: Icon(
                      widget.result.usedLlm
                          ? Icons.memory
                          : Icons.document_scanner_outlined,
                      size: 16,
                    ),
                    label: Text(
                      widget.result.extractionEngine,
                      style: theme.textTheme.labelSmall,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  if (_detectedCategoryName != null)
                    Chip(
                      avatar: const Icon(Icons.category_outlined, size: 16),
                      label: Text(
                        _detectedCategoryName!,
                        style: theme.textTheme.labelSmall,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
              const Divider(height: 24),
              TextFormField(
                controller: _merchantController,
                onChanged: (_) => _refreshMatchCandidates(),
                decoration: const InputDecoration(
                  labelText: 'Merchant',
                  prefixIcon: Icon(Icons.storefront_outlined),
                  border: OutlineInputBorder(),
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Please enter merchant name'
                    : null,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _amountController,
                      onChanged: (_) => _refreshMatchCandidates(),
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Total Amount',
                        prefixText: '$currencySymbol ',
                        prefixIcon: const Icon(Icons.payments_outlined),
                        border: const OutlineInputBorder(),
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) {
                          return 'Enter total';
                        }
                        final parsed =
                            double.tryParse(v.trim().replaceAll(',', '.'));
                        if (parsed == null || parsed <= 0) {
                          return 'Invalid amount';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: InkWell(
                      onTap: _pickDate,
                      borderRadius: BorderRadius.circular(12),
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Date',
                          prefixIcon: Icon(Icons.calendar_today_outlined),
                          border: OutlineInputBorder(),
                        ),
                        child: Text(DateFormat.yMMMd().format(_selectedDate)),
                      ),
                    ),
                  ),
                ],
              ),
              if (widget.result.subtotalAmount != null ||
                  widget.result.taxAmount != null) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (widget.result.subtotalAmount != null)
                      Expanded(
                        child: Text(
                          'Subtotal: $currencySymbol${widget.result.subtotalAmount!.toStringAsFixed(2)}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    if (widget.result.taxAmount != null)
                      Expanded(
                        child: Text(
                          'Tax: $currencySymbol${widget.result.taxAmount!.toStringAsFixed(2)}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Itemized Receipt (${purchaseItems.length})',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (hasAnyBarcode)
                    TextButton.icon(
                      onPressed:
                          _isLookingUpBarcodes ? null : _lookupAllBarcodes,
                      icon: _isLookingUpBarcodes
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.qr_code_scanner, size: 16),
                      label: const Text('Lookup UPCs'),
                    ),
                  TextButton.icon(
                    onPressed: _addLineItemDialog,
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add'),
                  ),
                ],
              ),
              if (purchaseItems.isNotEmpty) ...[
                const SizedBox(height: 6),
                ...purchaseItems.map(
                  (entry) {
                    final idx = entry.key;
                    final item = entry.value;
                    return InkWell(
                      onTap: () => _identifyItemDialog(idx),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            vertical: 6, horizontal: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.description,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Wrap(
                                      spacing: 6,
                                      runSpacing: 2,
                                      children: [
                                        if (item.barcode != null)
                                          Text(
                                            'UPC ${item.barcode}',
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                              color: theme.colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                          ),
                                        if (item.needsIdentification)
                                          Text(
                                            'Needs ID • Tap to identify',
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                              color: Colors.orange.shade800,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          )
                                        else if (item.resolvedBy != null)
                                          Text(
                                            'Matched (${item.resolvedBy})',
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                              color: Colors.green.shade700,
                                            ),
                                          )
                                        else
                                          Text(
                                            'Tap to edit or scan UPC',
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                              color: theme.colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '$currencySymbol${item.amount.toStringAsFixed(2)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
              if (_matchCandidates.isNotEmpty) ...[
                const SizedBox(height: 16),
                _buildReconciliationBanner(theme, currencySymbol),
              ],
              if (widget.result.rawOcrText != null &&
                  widget.result.rawOcrText!.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(
                    'Raw OCR Text',
                    style: theme.textTheme.labelMedium,
                  ),
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SelectableText(
                        widget.result.rawOcrText!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  onPressed: _isSaving ? null : _saveTransaction,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(_linkToMatch && _activeMatch != null
                          ? Icons.link
                          : Icons.check),
                  label: Text(
                    _isSaving
                        ? 'Saving...'
                        : (_linkToMatch && _activeMatch != null
                            ? 'Link & Attach Receipt Items'
                            : 'Import Transaction'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildReconciliationBanner(ThemeData theme, String currencySymbol) {
    final active = _activeMatch ?? _matchCandidates.first;
    final isDup = active.kind == TransactionMatchKind.duplicateReceipt;
    final accentColor = isDup ? Colors.orange : Colors.green;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accentColor.withValues(alpha: 0.35)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
          Row(
            children: [
              Icon(
                isDup ? Icons.warning_amber_rounded : Icons.link,
                size: 18,
                color: accentColor.shade800,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isDup
                      ? 'Possible Duplicate Receipt Detected'
                      : 'Matches Existing Bank Transaction',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: accentColor.shade900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${active.transaction.merchantName} • '
            '${DateFormat.yMMMd().format(active.transaction.date)} • '
            '$currencySymbol${active.transaction.amount.toStringAsFixed(2)}\n'
            '${active.reason}',
            style: theme.textTheme.bodySmall,
          ),
          if (_matchCandidates.length > 1) ...[
            const SizedBox(height: 6),
            DropdownButtonFormField<int>(
              initialValue: _selectedMatchTxId,
              isExpanded: true,
              decoration: const InputDecoration(
                isDense: true,
                labelText: 'Matched Transaction',
                border: OutlineInputBorder(),
              ),
              items: _matchCandidates
                  .map((c) => DropdownMenuItem(
                        value: c.transaction.id,
                        child: Text(
                          '${c.transaction.merchantName} (${DateFormat.MMMd().format(c.transaction.date)})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ))
                  .toList(),
              onChanged: (val) => setState(() => _selectedMatchTxId = val),
            ),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(
              isDup
                  ? 'Update existing receipt instead of creating duplicate'
                  : 'Link & attach itemized items to this transaction',
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            value: _linkToMatch,
            onChanged: (v) => setState(() => _linkToMatch = v),
          ),
        ],
      ),
      ),
    );
  }
}

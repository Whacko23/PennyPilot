import 'package:flutter/material.dart';
import 'package:pennypilot/src/services/barcode_product_service.dart';
import 'package:pennypilot/src/services/barcode_scan_helper.dart';

class LineItemEditorResult {
  final String description;
  final double amount;
  final String? barcode;
  final bool deleted;

  const LineItemEditorResult({
    required this.description,
    required this.amount,
    this.barcode,
    this.deleted = false,
  });
}

/// Shared dialog for identifying barcodes (typing, online UPC lookup, or
/// camera barcode scan), editing item name & price, or deleting an item.
Future<LineItemEditorResult?> showLineItemEditorDialog({
  required BuildContext context,
  required BarcodeProductService barcodeService,
  required String title,
  String initialDescription = '',
  double? initialAmount,
  String? initialBarcode,
  String? rawDescription,
  String currencySymbol = '\$',
  bool allowDelete = true,
}) {
  return showDialog<LineItemEditorResult>(
    context: context,
    builder: (_) => _LineItemEditorDialog(
      barcodeService: barcodeService,
      title: title,
      initialDescription: initialDescription,
      initialAmount: initialAmount,
      initialBarcode: initialBarcode,
      rawDescription: rawDescription,
      currencySymbol: currencySymbol,
      allowDelete: allowDelete,
    ),
  );
}

class _LineItemEditorDialog extends StatefulWidget {
  final BarcodeProductService barcodeService;
  final String title;
  final String initialDescription;
  final double? initialAmount;
  final String? initialBarcode;
  final String? rawDescription;
  final String currencySymbol;
  final bool allowDelete;

  const _LineItemEditorDialog({
    required this.barcodeService,
    required this.title,
    required this.initialDescription,
    required this.initialAmount,
    required this.initialBarcode,
    required this.rawDescription,
    required this.currencySymbol,
    required this.allowDelete,
  });

  @override
  State<_LineItemEditorDialog> createState() => _LineItemEditorDialogState();
}

class _LineItemEditorDialogState extends State<_LineItemEditorDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _upcCtrl;
  String? _statusNote;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initialDescription);
    _amountCtrl = TextEditingController(
      text: widget.initialAmount != null && widget.initialAmount! > 0
          ? widget.initialAmount!.toStringAsFixed(2)
          : '',
    );
    _upcCtrl = TextEditingController(text: widget.initialBarcode ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _amountCtrl.dispose();
    _upcCtrl.dispose();
    super.dispose();
  }

  Future<void> _runLookup(String rawCode) async {
    final code = rawCode.trim();
    if (code.isEmpty) return;
    setState(() {
      _isBusy = true;
      _statusNote = 'Searching UPC database...';
    });
    final info = await widget.barcodeService.lookupBarcode(code);
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      if (info != null) {
        _nameCtrl.text = info.productName;
        _statusNote = 'Matched (${info.source}): ${info.productName}';
      } else {
        _statusNote =
            'Not found online — enter the product name below to teach PennyPilot.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.rawDescription != null &&
                widget.rawDescription!.trim().isNotEmpty &&
                widget.rawDescription != widget.initialDescription)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  'Receipt line: ${widget.rawDescription}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            TextField(
              controller: _upcCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Barcode / UPC (optional)',
                hintText: 'e.g. 049000028904',
                border: const OutlineInputBorder(),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.qr_code_scanner),
                      tooltip: 'Scan package barcode',
                      onPressed: _isBusy
                          ? null
                          : () async {
                              final scanned =
                                  await BarcodeScanHelper.pickAndScanBarcode(
                                      context);
                              if (!mounted) return;
                              if (scanned == null) {
                                setState(() {
                                  _statusNote =
                                      'No readable UPC/EAN barcode found in image.';
                                });
                                return;
                              }
                              _upcCtrl.text = scanned;
                              await _runLookup(scanned);
                            },
                    ),
                    IconButton(
                      icon: const Icon(Icons.search),
                      tooltip: 'Look up UPC',
                      onPressed:
                          _isBusy ? null : () => _runLookup(_upcCtrl.text),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Product Name',
                hintText: 'e.g. Great Value Whole Milk',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Price',
                prefixText: '${widget.currencySymbol} ',
                hintText: '0.00',
                border: const OutlineInputBorder(),
              ),
            ),
            if (_isBusy)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            if (_statusNote != null) ...[
              const SizedBox(height: 8),
              Text(
                _statusNote!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (widget.allowDelete)
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
            ),
            onPressed: () {
              Navigator.pop(
                context,
                LineItemEditorResult(
                  description: widget.initialDescription,
                  amount: widget.initialAmount ?? 0.0,
                  barcode: widget.initialBarcode,
                  deleted: true,
                ),
              );
            },
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('Remove'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final cleanName = _nameCtrl.text.trim();
            final parsedPrice = double.tryParse(
              _amountCtrl.text.trim().replaceAll(',', '.'),
            );
            if (cleanName.isEmpty ||
                parsedPrice == null ||
                parsedPrice <= 0) {
              setState(() {
                _statusNote = 'Enter both a product name and a price > 0.';
              });
              return;
            }
            final normCode =
                BarcodeProductService.normalizeBarcode(_upcCtrl.text);
            Navigator.pop(
              context,
              LineItemEditorResult(
                description: cleanName,
                amount: parsedPrice,
                barcode: normCode,
              ),
            );
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

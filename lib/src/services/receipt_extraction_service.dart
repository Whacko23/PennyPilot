import 'package:logging/logging.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/services/barcode_product_service.dart';
import 'package:pennypilot/src/services/merchant_normalization_service.dart';
import 'package:pennypilot/src/services/llm_extraction_service.dart';

class ReceiptExtractionService {
  final MerchantNormalizationService _merchantService;
  final LLMExtractionService? _llmService;
  final BarcodeProductService? _barcodeService;
  final _logger = Logger('ReceiptExtractionService');

  ReceiptExtractionService(
    this._merchantService, [
    this._llmService,
    this._barcodeService,
  ]);

  /// Extract receipt data from email content
  Future<ExtractionResult> extractReceiptData({
    required String emailBody,
    required String emailSubject,
    required String emailSender,
    String? emailId,
  }) async {
    _logger.info('Extracting receipt from email: $emailSubject');

    final result = ExtractionResult();

    // 1. Try Deterministic Extraction (Regex-based)
    final merchantExtraction =
        _extractMerchant(emailSubject, emailSender, emailBody);
    result.rawMerchantName = merchantExtraction.name;
    result.merchantConfidence = merchantExtraction.confidence;

    final amountExtraction = _extractAmounts(emailBody, emailSubject);
    result.totalAmount = amountExtraction.total;
    result.subtotalAmount = amountExtraction.subtotal;
    result.taxAmount = amountExtraction.tax;
    result.discountAmount = amountExtraction.discount;
    result.tipAmount = amountExtraction.tip;
    result.amountConfidence = amountExtraction.confidence;

    final dateExtraction = _extractDate(emailBody, emailSubject);
    result.date = dateExtraction.date;
    result.dateConfidence = dateExtraction.confidence;

    final lineItems = _extractLineItems(emailBody);
    result.lineItems = lineItems;
    result.hasLineItems = lineItems.isNotEmpty;

    // 2. If confidence is low, try LLM Extraction
    if (_llmService != null &&
        (result.merchantConfidence == ConfidenceLevel.low ||
            result.totalAmount == 0)) {
      _logger.info('Confidence low, trying LLM extraction...');
      final llmResult =
          await _llmService.extractFromText('$emailSubject\n\n$emailBody');

      if (llmResult != null) {
        _applyLLMResult(result, llmResult);
      }
    }

    // Normalize merchant name
    result.merchantName =
        await _merchantService.normalizeMerchantName(result.rawMerchantName);

    // Calculate overall confidence
    result.overallConfidence = _calculateOverallConfidence(
      result.merchantConfidence,
      result.amountConfidence,
      result.dateConfidence,
    );

    result.emailSubject = emailSubject;
    result.emailSender = emailSender;
    result.emailId = emailId;

    return result;
  }

  /// Extract receipt data from raw OCR text (from physical receipt scan)
  Future<ExtractionResult> extractReceiptFromOCRText(String ocrText) async {
    _logger.info('Extracting receipt from OCR text');

    final result = ExtractionResult();

    // 1. Try Deterministic Extraction (Regex-based)
    final lines =
        ocrText.split('\n').where((l) => l.trim().isNotEmpty).toList();
    result.rawMerchantName = _pickOcrMerchantLine(lines);
    result.merchantConfidence = result.rawMerchantName != 'Unknown Merchant'
        ? ConfidenceLevel.medium
        : ConfidenceLevel.low;

    final amountExtraction = _extractAmounts(ocrText, '');
    result.totalAmount = amountExtraction.total;
    result.subtotalAmount = amountExtraction.subtotal;
    result.taxAmount = amountExtraction.tax;
    result.discountAmount = amountExtraction.discount;
    result.tipAmount = amountExtraction.tip;
    result.amountConfidence = amountExtraction.confidence;

    final dateExtraction = _extractDate(ocrText, '');
    result.date = dateExtraction.date;
    result.dateConfidence = dateExtraction.confidence;

    var lineItems = _extractLineItems(ocrText);
    if (_barcodeService != null && lineItems.isNotEmpty) {
      lineItems = await _resolveLineItemBarcodes(lineItems);
    }
    result.lineItems = lineItems;
    result.hasLineItems = lineItems.isNotEmpty;
    result.rawOcrText = ocrText;

    // 2. If a local on-device LLM is loaded, refine fields and decode unresolved cryptic POS codes
    var llmReady = false;
    if (_llmService != null && _llmService.isInitialized) {
      try {
        llmReady = _llmService.isEnabled;
      } catch (_) {
        llmReady = true; // Compatibility with partial test mocks
      }
    }
    if (llmReady) {
      final llmService = _llmService!;
      _logger.info('Running on-device LLM extraction for OCR receipt...');
      final llmResult = await llmService.extractFromText(ocrText);
      if (llmResult != null) {
        _applyLLMResult(result, llmResult);
        result.usedLlm = true;
      }

      final unresolved = result.lineItems
          .where((i) =>
              i.type == LineItemType.item &&
              i.needsIdentification &&
              i.resolvedBy == null)
          .map((i) => i.rawDescription ?? i.description)
          .toList();
      if (unresolved.isNotEmpty) {
        final decodedNames = await llmService.decodeCrypticItems(
          merchant: result.rawMerchantName,
          rawDescriptions: unresolved,
        );
        if (decodedNames.isNotEmpty) {
          result.lineItems = result.lineItems.map((it) {
            if (it.type != LineItemType.item ||
                !it.needsIdentification ||
                it.resolvedBy != null) {
              return it;
            }
            final key = it.rawDescription ?? it.description;
            final suggestion = decodedNames[key];
            if (suggestion == null) return it;
            return it.copyWith(
              description: suggestion,
              needsIdentification: false,
              resolvedBy: 'local_llm',
            );
          }).toList();
          result.usedLlm = true;
        }
      }

      result.extractionEngine = result.usedLlm
          ? 'ML Kit OCR + ${llmService.activeModelName ?? 'On-Device LLM'}'
          : 'ML Kit OCR + Smart Parser';
    } else {
      result.extractionEngine = 'ML Kit OCR + Smart Parser';
    }

    // Normalize merchant
    result.merchantName =
        await _merchantService.normalizeMerchantName(result.rawMerchantName);

    result.overallConfidence = _calculateOverallConfidence(
      result.merchantConfidence,
      result.amountConfidence,
      result.dateConfidence,
    );

    return result;
  }

  String _pickOcrMerchantLine(List<String> lines) {
    final skipPattern = RegExp(
      r'^(?:receipt|invoice|welcome|thank you|tel|phone|fax|date|time|order|store\s*#|\d+[\d\s\-/.,:()]*$|[-=*_]+)$',
      caseSensitive: false,
    );
    for (final line in lines.take(5)) {
      final trimmed = line.trim();
      if (trimmed.length < 2) continue;
      if (skipPattern.hasMatch(trimmed)) continue;
      if (!RegExp(r'[A-Za-z]').hasMatch(trimmed)) continue;
      return trimmed;
    }
    return lines.isNotEmpty ? lines.first.trim() : 'Unknown Merchant';
  }

  void _applyLLMResult(ExtractionResult result, LLMExtractionResult llm) {
    if (llm.merchant != null && llm.merchant!.isNotEmpty) {
      result.rawMerchantName = llm.merchant!;
      result.merchantConfidence = ConfidenceLevel.medium;
    }

    if (llm.amount != null && llm.amount! > 0) {
      result.totalAmount = llm.amount!;
      result.amountConfidence = ConfidenceLevel.medium;
    }

    if (llm.date != null) {
      result.date = llm.date!;
      result.dateConfidence = ConfidenceLevel.medium;
    }

    if (llm.tax != null && llm.tax! > 0) {
      result.taxAmount = llm.tax;
    }

    // Preserve deterministic itemized UPC/barcode lines when already extracted.
    if (result.lineItems.isEmpty &&
        llm.items != null &&
        llm.items!.isNotEmpty) {
      result.lineItems = llm.items!.asMap().entries.map((entry) {
        final idx = entry.key;
        final item = entry.value;
        final desc = item['description'] as String? ?? 'Unknown Item';
        final existingMatch = idx < result.lineItems.length ? result.lineItems[idx] : null;
        return LineItemData(
          description: desc,
          amount: (item['price'] as num?)?.toDouble() ?? 0.0,
          type: LineItemType.item,
          order: idx,
          barcode: existingMatch?.barcode,
          rawDescription: existingMatch?.rawDescription ?? desc,
          needsIdentification: existingMatch?.needsIdentification ??
              BarcodeProductService.looksAbbreviatedOrBrandOnly(desc),
          resolvedBy: existingMatch?.resolvedBy,
        );
      }).toList();
      result.hasLineItems = true;
    }
  }

  Future<List<LineItemData>> _resolveLineItemBarcodes(
      List<LineItemData> items) async {
    return Future.wait(items.map((item) async {
      if (item.type != LineItemType.item) return item;

      // 1. Fast cached/learned lookup by barcode or abbreviated POS description
      final cached = _barcodeService!.lookupCached(
        barcode: item.barcode,
        rawText: item.rawDescription ?? item.description,
      );
      if (cached != null) {
        return item.copyWith(
          description: cached.productName,
          needsIdentification: false,
          resolvedBy: cached.source,
        );
      }

      // 2. Network UPC/EAN product lookup when a receipt prints the item barcode (e.g. Walmart)
      if (item.barcode != null) {
        final remote = await _barcodeService.lookupBarcode(item.barcode!);
        if (remote != null) {
          return item.copyWith(
            description: remote.productName,
            needsIdentification: false,
            resolvedBy: remote.source,
          );
        }
        return item.copyWith(needsIdentification: true);
      }

      return item.copyWith(
        needsIdentification:
            BarcodeProductService.looksAbbreviatedOrBrandOnly(item.description),
      );
    }));
  }

  /// Extract merchant name from email
  MerchantExtraction _extractMerchant(
      String subject, String sender, String body) {
    final senderLower = sender.toLowerCase();

    // 1. Check for known "Trust List" domains
    final trustList = {
      'uber.com': 'Uber',
      'lyft.com': 'Lyft',
      'amazon': 'Amazon',
      'steampowered.com': 'Steam',
      'netflix.com': 'Netflix',
      'spotify.com': 'Spotify',
      'apple.com': 'Apple',
      'microsoft.com': 'Microsoft',
      'google.com': 'Google',
      'starbucks.com': 'Starbucks',
      'doordash.com': 'DoorDash',
      'ubereats.com': 'Uber Eats',
      'grubhub.com': 'Grubhub',
      'deliveroo.com': 'Deliveroo',
      'railway.app': 'Railway',
      'digitalocean.com': 'DigitalOcean',
      'heroku.com': 'Heroku',
      'vercel.com': 'Vercel',
      'github.com': 'GitHub',
      'stripe.com': 'Stripe',
      'paypal.com': 'PayPal',
      'ebay.com': 'eBay',
      'walmart.com': 'Walmart',
      'target.com': 'Target',
      'bestbuy.com': 'Best Buy',
      'costco.com': 'Costco',
      'bolt.eu': 'Bolt',
      'wolt.com': 'Wolt',
      'foodpanda': 'Foodpanda',
      'airbnb.com': 'Airbnb',
      'booking.com': 'Booking.com',
      'expedia.com': 'Expedia',
      'delta.com': 'Delta Air Lines',
      'united.com': 'United Airlines',
      'ryanair.com': 'Ryanair',
      'easyjet.com': 'EasyJet',
      'openai.com': 'OpenAI',
      'anthropic.com': 'Anthropic',
      'midjourney.com': 'Midjourney',
      'adobe.com': 'Adobe',
      'zoom.us': 'Zoom',
      'slack.com': 'Slack',
      'atlassian.com': 'Atlassian',
      'figma.com': 'Figma',
      'canva.com': 'Canva',
    };

    for (final entry in trustList.entries) {
      if (senderLower.contains(entry.key)) {
        return MerchantExtraction(
          name: entry.value,
          confidence: ConfidenceLevel.high,
        );
      }
    }

    // 2. Try to extract from sender display name
    final nameAndEmailMatch =
        RegExp(r'^"?([^"<]+)"?\s*<([^>]+)>').firstMatch(sender);
    if (nameAndEmailMatch != null) {
      var displayName = nameAndEmailMatch.group(1)!.trim();
      // Clean up quotes
      displayName = displayName.replaceAll('"', '').replaceAll("'", '').trim();

      if (displayName.isNotEmpty &&
          !displayName.contains('@') &&
          ![
            'no-reply',
            'noreply',
            'support',
            'billing',
            'customer',
            'notifications',
            'orders'
          ].contains(displayName.toLowerCase())) {
        return MerchantExtraction(
          name: displayName,
          confidence: ConfidenceLevel.medium,
        );
      }
    }

    // 3. Try to extract from subject
    final subjectPatterns = [
      RegExp(r'receipt from (.*)', caseSensitive: false),
      RegExp(r'your (.*) order', caseSensitive: false),
      RegExp(r'thank you for shopping at (.*)', caseSensitive: false),
      RegExp(r'order confirmation - (.*)', caseSensitive: false),
      RegExp(r'invoice from (.*)', caseSensitive: false),
      RegExp(r'your (.*) invoice', caseSensitive: false),
      RegExp(r'payment to (.*)', caseSensitive: false),
      RegExp(r'^Order #\d+ at (.*)$', caseSensitive: false),
    ];

    for (var pattern in subjectPatterns) {
      final match = pattern.firstMatch(subject);
      if (match != null && match.group(1) != null) {
        var name = match.group(1)!.split('|')[0].split('-')[0].trim();
        name = name.replaceAll(RegExp(r'\s*#\d+.*$'), '').trim();

        if (name.isNotEmpty && name.length < 50) {
          return MerchantExtraction(
            name: name,
            confidence: ConfidenceLevel.high,
          );
        }
      }
    }

    // 4. Fallback to sender domain
    final domainMatch = RegExp(r'@([a-zA-Z0-9-]+)\.').firstMatch(senderLower);
    if (domainMatch != null) {
      final domain = domainMatch.group(1)!;
      if (![
        'gmail',
        'yahoo',
        'outlook',
        'hotmail',
        'icloud',
        'me',
        'live',
        'msn',
        'protonmail',
        'zoho'
      ].contains(domain)) {
        return MerchantExtraction(
          name: _capitalize(domain),
          confidence: ConfidenceLevel.medium,
        );
      }
    }

    return MerchantExtraction(
      name: 'Unknown Merchant',
      confidence: ConfidenceLevel.low,
    );
  }

  /// Extract amounts from email or receipt OCR text
  AmountExtraction _extractAmounts(String body, String subject) {
    final extraction = AmountExtraction();

    // 1. Check explicit total labels first (avoiding "subtotal" and "change")
    final labeledTotalPatterns = [
      RegExp(
          r'\bgrand\s+total:?\s*(?:\$|€|£|USD|EUR|GBP)?\s*([0-9,]+\.[0-9]{2}|[0-9.]+,[0-9]{2})',
          caseSensitive: false),
      RegExp(
          r'\border\s+total:?\s*(?:\$|€|£|USD|EUR|GBP)?\s*([0-9,]+\.[0-9]{2}|[0-9.]+,[0-9]{2})',
          caseSensitive: false),
      RegExp(
          r'\b(?:amount|balance)\s+due:?\s*(?:\$|€|£|USD|EUR|GBP)?\s*([0-9,]+\.[0-9]{2}|[0-9.]+,[0-9]{2})',
          caseSensitive: false),
      RegExp(
          r'\btotal\s+(?:due|paid|amount|to\s+pay):?\s*(?:\$|€|£|USD|EUR|GBP)?\s*([0-9,]+\.[0-9]{2}|[0-9.]+,[0-9]{2})',
          caseSensitive: false),
      RegExp(
          r'\bsummary\s+total:?\s*(?:\$|€|£|USD|EUR|GBP)?\s*([0-9,]+\.[0-9]{2}|[0-9.]+,[0-9]{2})',
          caseSensitive: false),
      RegExp(
          r'(?<!sub[\s-]?)\btotal:?\s*(?:\$|€|£|USD|EUR|GBP)?\s*([0-9,]+\.[0-9]{2}|[0-9.]+,[0-9]{2})',
          caseSensitive: false),
      RegExp(
          r'\b(?:charged|amount|summe|gesamt):?\s*(?:\$|€|£|USD|EUR|GBP)?\s*([0-9,]+\.[0-9]{2}|[0-9.]+,[0-9]{2})',
          caseSensitive: false),
    ];

    double bestTotal = 0.0;

    // Check subject first as it's often high signal
    final subjectAmount =
        RegExp(r'(?:\$|€|£)\s*([0-9,]+\.[0-9]{2})').firstMatch(subject);
    if (subjectAmount != null) {
      bestTotal = _parseAmount(subjectAmount.group(1)!);
      extraction.confidence = ConfidenceLevel.medium;
    }

    for (final pattern in labeledTotalPatterns) {
      final matches = pattern.allMatches(body);
      if (matches.isNotEmpty) {
        final lastMatch = matches.last;
        final val = _parseAmount(lastMatch.group(1)!);
        if (val > 0) {
          extraction.total = val;
          extraction.confidence = ConfidenceLevel.high;
          break;
        }
      }
    }

    if (extraction.total == 0 && bestTotal > 0) {
      extraction.total = bestTotal;
    }

    // 2. Fallback: look for currency amounts ignoring cash/change/discount lines
    if (extraction.total == 0) {
      final filteredLines = body
          .split('\n')
          .where((l) => !RegExp(
                r'\b(?:change|cash|tender(?:ed)?|saved|savings|discount|subtotal|sub-total)\b',
                caseSensitive: false,
              ).hasMatch(l))
          .join('\n');
      final allAmounts = RegExp(
              r'(?:\$|€|£)\s*([0-9,]+\.[0-9]{2})|([0-9,]+\.[0-9]{2})\s*(?:\$|€|£|USD|EUR|GBP)')
          .allMatches(filteredLines);
      if (allAmounts.isNotEmpty) {
        double maxAmount = 0;
        for (final m in allAmounts) {
          final amtStr = m.group(1) ?? m.group(2);
          if (amtStr != null) {
            final amt = _parseAmount(amtStr);
            if (amt > maxAmount) maxAmount = amt;
          }
        }

        if (maxAmount > 0) {
          extraction.total = maxAmount;
          extraction.confidence = ConfidenceLevel.medium;
        }
      }
    }

    // Look for subtotal/tax/discount/tip
    extraction.subtotal =
        _extractValueNear(body, ['subtotal', 'sub-total', 'items total']);
    extraction.tax =
        _extractValueNear(body, ['tax', 'vat', 'gst', 'sales tax']);
    extraction.discount = _extractValueNear(
        body, ['discount', 'promo', 'savings', 'coupon', 'off']);
    extraction.tip = _extractValueNear(body, ['tip', 'gratuity']);

    return extraction;
  }

  double? _extractValueNear(String body, List<String> keywords) {
    final amountPattern = RegExp(r'(-?[0-9,]+[.,][0-9]{2})\b');
    for (final kw in keywords) {
      final kwPattern = RegExp('\\b$kw\\b', caseSensitive: false);
      for (final line in body.split('\n')) {
        if (!kwPattern.hasMatch(line)) continue;
        final matches = amountPattern.allMatches(line).toList();
        if (matches.isNotEmpty) {
          return _parseAmount(matches.last.group(1)!);
        }
      }
    }
    return null;
  }

  /// Extract date from email
  DateExtraction _extractDate(String body, String subject) {
    // Try to find dates in both subject and body, subject often has the actual "Order Date"
    final searchArea = '$subject\n$body';

    final datePatterns = [
      RegExp(r'(\d{1,2})[./-](\d{1,2})[./-](\d{2,4})'), // MM/DD/YYYY or DD/MM/YYYY or DD.MM.YYYY
      RegExp(r'(\d{4})-(\d{2})-(\d{2})'), // YYYY-MM-DD
      RegExp(r'(\w{3,9})\s+(\d{1,2}),?\s+(\d{4})'), // Month DD, YYYY
      RegExp(r'(\d{1,2})\s+(\w{3,9})\s+(\d{4})'), // DD Month YYYY
      RegExp(r'(\d{1,2})-(\w{3,9})-(\d{4})'), // DD-Mon-YYYY
    ];

    for (var pattern in datePatterns) {
      final matches = pattern.allMatches(searchArea);
      for (var match in matches) {
        try {
          final date = _parseDate(match.group(0)!);
          if (date != null) {
            // Basic sanity check: date shouldn't be in the far future
            if (date.isBefore(DateTime.now().add(const Duration(days: 1)))) {
              return DateExtraction(
                date: date,
                confidence: ConfidenceLevel.high,
              );
            }
          }
        } catch (e) {
          _logger.fine('Failed to parse date: ${match.group(0)}');
        }
      }
    }

    // Fallback to current date
    return DateExtraction(
      date: DateTime.now(),
      confidence: ConfidenceLevel.low,
    );
  }

  /// Extract line items from email body or OCR text (handles Walmart barcodes & retail flags)
  List<LineItemData> _extractLineItems(String body) {
    final items = <LineItemData>[];
    final lineItemPattern = RegExp(
      r'^(.+?)[ \t]+\$?([0-9,]+\.[0-9]{2})(?:\s+[FTNXORftnxor])?\s*$',
    );
    final numericOnly = RegExp(r'^[\$€£0-9.,\-\s:/#]+$');
    final summaryLine = RegExp(
      r'\b(subtotal|sub-total|tax|vat|gst|total|cash|change|balance|thank\s+you|visa|mastercard|amex|debit\s+tend|credit\s+tend|items\s+sold|st#|op#|te#|tr#|tc#|ref\s*#|auth|aid|appr|account\s*#)\b',
      caseSensitive: false,
    );
    final trailingBarcodeFlagPattern = RegExp(
      r'\s+(\d{8,14})(?:\s+[A-Za-z])?\s*$',
    );

    var order = 0;
    for (final rawLine in body.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final match = lineItemPattern.firstMatch(line);
      if (match == null) continue;

      var description = match.group(1)?.trim() ?? '';
      final amountStr = match.group(2);
      if (description.isEmpty ||
          description.length >= 100 ||
          amountStr == null ||
          numericOnly.hasMatch(description) ||
          summaryLine.hasMatch(description)) {
        continue;
      }

      String? extractedBarcode;
      final bcMatch = trailingBarcodeFlagPattern.firstMatch(description);
      if (bcMatch != null) {
        extractedBarcode = BarcodeProductService.normalizeBarcode(bcMatch.group(1));
        if (extractedBarcode != null) {
          description = description.substring(0, bcMatch.start).trim();
        }
      } else {
        // Also remove single trailing tax indicator (e.g. "GREAT VALUE MILK F")
        description = description.replaceFirst(RegExp(r'\s+[FTNXOR]$'), '').trim();
      }

      if (description.isEmpty || numericOnly.hasMatch(description)) {
        if (extractedBarcode != null) {
          description = 'Item #$extractedBarcode';
        } else {
          continue;
        }
      }

      final amount = _parseAmount(amountStr);
      if (amount <= 0) continue;

      final type = _inferLineItemType(description);
      final looksCryptic = type == LineItemType.item &&
          BarcodeProductService.looksAbbreviatedOrBrandOnly(description);

      items.add(LineItemData(
        description: description,
        amount: amount,
        type: type,
        order: order++,
        barcode: extractedBarcode,
        rawDescription: description,
        needsIdentification: looksCryptic || extractedBarcode != null,
      ));
    }

    return items;
  }

  /// Infer line item type from description
  LineItemType _inferLineItemType(String description) {
    final lower = description.toLowerCase();

    if (lower.contains('tax')) return LineItemType.tax;
    if (lower.contains('discount') || lower.contains('coupon')) {
      return LineItemType.discount;
    }
    if (lower.contains('tip') || lower.contains('gratuity')) {
      return LineItemType.tip;
    }
    if (lower.contains('fee') || lower.contains('delivery')) {
      return LineItemType.fee;
    }
    if (lower.contains('subtotal')) return LineItemType.subtotal;
    if (lower.contains('total')) return LineItemType.total;

    return LineItemType.item;
  }

  /// Parse amount string to double
  double _parseAmount(String amount) => parseFlexibleAmount(amount);

  /// Parse currency-formatted amount string into a double.
  static double parseFlexibleAmount(String amount) {
    var normalized = amount.trim().replaceAll(RegExp(r'[\$€£\s]'), '');
    if (normalized.contains(',') && !normalized.contains('.')) {
      // European decimal comma e.g. 18,33
      normalized = normalized.replaceAll(',', '.');
    } else {
      normalized = normalized.replaceAll(',', '');
    }
    return double.tryParse(normalized) ?? 0.0;
  }

  /// Parse date string to DateTime
  DateTime? _parseDate(String dateStr) => parseFlexibleDate(dateStr);

  /// Parse dates across ISO, YYYY/MM/DD, MM/DD/YYYY, DD.MM.YYYY, MM/DD, and Month DD YYYY.
  static DateTime? parseFlexibleDate(String dateStr, {int? fallbackYear}) {
    try {
      final cleaned = dateStr.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (cleaned.isEmpty) return null;

      // 1. Try ISO format YYYY-MM-DD or YYYY/MM/DD
      final isoMatch =
          RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})').firstMatch(cleaned);
      if (isoMatch != null) {
        final y = int.parse(isoMatch.group(1)!);
        final m = int.parse(isoMatch.group(2)!);
        final d = int.parse(isoMatch.group(3)!);
        if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
          return DateTime(y, m, d);
        }
      }

      // 2. Try MM/DD/YYYY or DD/MM/YYYY or DD.MM.YYYY
      final slashMatch = RegExp(r'(\d{1,2})[./-](\d{1,2})[./-](\d{2,4})')
          .firstMatch(cleaned);
      if (slashMatch != null) {
        final first = int.parse(slashMatch.group(1)!);
        final second = int.parse(slashMatch.group(2)!);
        var year = int.parse(slashMatch.group(3)!);
        if (year < 100) year += 2000;

        int month;
        int day;
        if (second > 12 && first <= 12) {
          // MM/DD/YYYY (e.g. 11/25/2026)
          month = first;
          day = second;
        } else if (first > 12 && second <= 12) {
          // DD/MM/YYYY (e.g. 25/11/2026)
          day = first;
          month = second;
        } else {
          // Ambiguous (both <= 12): default to MM/DD when '/', DD/MM when '.'
          if (cleaned.contains('.')) {
            day = first;
            month = second;
          } else {
            month = first;
            day = second;
          }
        }

        if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
          return DateTime(year, month, day);
        }
      }

      // 3. Try "Month DD, YYYY" or "DD Month YYYY"
      const months = {
        'jan': 1,
        'feb': 2,
        'mar': 3,
        'apr': 4,
        'may': 5,
        'jun': 6,
        'jul': 7,
        'aug': 8,
        'sep': 9,
        'oct': 10,
        'nov': 11,
        'dec': 12,
        'january': 1,
        'february': 2,
        'march': 3,
        'april': 4,
        'june': 6,
        'july': 7,
        'august': 8,
        'september': 9,
        'october': 10,
        'november': 11,
        'december': 12,
      };

      final monthNameMatch = RegExp(
              r'(\w{3,9})\s+(\d{1,2}),?\s+(\d{4})|(\d{1,2})\s+(\w{3,9})\s+(\d{4})')
          .firstMatch(cleaned);
      if (monthNameMatch != null) {
        String? mName = monthNameMatch.group(1) ?? monthNameMatch.group(5);
        String? dStr = monthNameMatch.group(2) ?? monthNameMatch.group(4);
        String? yStr = monthNameMatch.group(3) ?? monthNameMatch.group(6);

        if (mName != null && dStr != null && yStr != null) {
          final mVal = months[mName.toLowerCase()];
          if (mVal != null) {
            return DateTime(int.parse(yStr), mVal, int.parse(dStr));
          }
        }
      }

      // 4. Short statement dates without year ("MM/DD" or "MMM DD") using fallbackYear
      if (fallbackYear != null) {
        final shortSlash = RegExp(r'^(\d{1,2})[./-](\d{1,2})$').firstMatch(cleaned);
        if (shortSlash != null) {
          final first = int.parse(shortSlash.group(1)!);
          final second = int.parse(shortSlash.group(2)!);
          final month = cleaned.contains('.') ? second : first;
          final day = cleaned.contains('.') ? first : second;
          if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
            return DateTime(fallbackYear, month, day);
          }
        }
        final shortMonth =
            RegExp(r'^(\w{3,9})\s+(\d{1,2})$').firstMatch(cleaned);
        if (shortMonth != null) {
          final mVal = months[shortMonth.group(1)!.toLowerCase()];
          final day = int.tryParse(shortMonth.group(2)!);
          if (mVal != null && day != null && day >= 1 && day <= 31) {
            return DateTime(fallbackYear, mVal, day);
          }
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  /// Capitalize first letter
  String _capitalize(String text) {
    if (text.isEmpty) return text;
    return text[0].toUpperCase() + text.substring(1);
  }

  /// Calculate overall confidence
  ConfidenceLevel _calculateOverallConfidence(
    ConfidenceLevel merchant,
    ConfidenceLevel amount,
    ConfidenceLevel date,
  ) {
    final scores = [
      _confidenceToScore(merchant),
      _confidenceToScore(amount),
      _confidenceToScore(date),
    ];

    final average = scores.reduce((a, b) => a + b) / scores.length;

    if (average >= 90) return ConfidenceLevel.high;
    if (average >= 60) return ConfidenceLevel.medium;
    return ConfidenceLevel.low;
  }

  int _confidenceToScore(ConfidenceLevel level) {
    switch (level) {
      case ConfidenceLevel.high:
        return 95;
      case ConfidenceLevel.medium:
        return 75;
      case ConfidenceLevel.low:
        return 50;
    }
  }
}

// Data classes for extraction results

class ExtractionResult {
  String merchantName = '';
  String rawMerchantName = '';
  double totalAmount = 0.0;
  double? subtotalAmount;
  double? taxAmount;
  double? discountAmount;
  double? tipAmount;
  DateTime date = DateTime.now();
  List<LineItemData> lineItems = [];
  bool hasLineItems = false;

  ConfidenceLevel merchantConfidence = ConfidenceLevel.low;
  ConfidenceLevel amountConfidence = ConfidenceLevel.low;
  ConfidenceLevel dateConfidence = ConfidenceLevel.low;
  ConfidenceLevel overallConfidence = ConfidenceLevel.low;

  String? emailSubject;
  String? emailSender;
  String? emailId;
  String? rawOcrText;
  bool usedLlm = false;
  String extractionEngine = 'Smart Parser';
}

class MerchantExtraction {
  final String name;
  final ConfidenceLevel confidence;

  MerchantExtraction({
    required this.name,
    required this.confidence,
  });
}

class AmountExtraction {
  double total = 0.0;
  double? subtotal;
  double? tax;
  double? discount;
  double? tip;
  ConfidenceLevel confidence = ConfidenceLevel.low;
}

class DateExtraction {
  final DateTime date;
  final ConfidenceLevel confidence;

  DateExtraction({
    required this.date,
    required this.confidence,
  });
}

class LineItemData {
  final String description;
  final double amount;
  final LineItemType type;
  final int order;
  final String? barcode;
  final String? rawDescription;
  final bool needsIdentification;
  final String? resolvedBy;

  LineItemData({
    required this.description,
    required this.amount,
    required this.type,
    required this.order,
    this.barcode,
    this.rawDescription,
    this.needsIdentification = false,
    this.resolvedBy,
  });

  LineItemData copyWith({
    String? description,
    double? amount,
    LineItemType? type,
    int? order,
    String? barcode,
    String? rawDescription,
    bool? needsIdentification,
    String? resolvedBy,
  }) {
    return LineItemData(
      description: description ?? this.description,
      amount: amount ?? this.amount,
      type: type ?? this.type,
      order: order ?? this.order,
      barcode: barcode ?? this.barcode,
      rawDescription: rawDescription ?? this.rawDescription,
      needsIdentification: needsIdentification ?? this.needsIdentification,
      resolvedBy: resolvedBy ?? this.resolvedBy,
    );
  }
}

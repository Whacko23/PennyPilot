import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:isar/isar.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Product information resolved from a UPC/EAN/Walmart barcode.
class BarcodeProductInfo {
  final String barcode;
  final String productName;
  final String? brand;
  final String? category;
  final String source; // 'user', 'openfoodfacts', 'upcitemdb'

  const BarcodeProductInfo({
    required this.barcode,
    required this.productName,
    this.brand,
    this.category,
    required this.source,
  });

  Map<String, dynamic> toJson() => {
        'barcode': barcode,
        'productName': productName,
        'brand': brand,
        'category': category,
        'source': source,
      };

  factory BarcodeProductInfo.fromJson(Map<String, dynamic> json) {
    return BarcodeProductInfo(
      barcode: json['barcode']?.toString() ?? '',
      productName: json['productName']?.toString() ?? '',
      brand: json['brand']?.toString(),
      category: json['category']?.toString(),
      source: json['source']?.toString() ?? 'user',
    );
  }
}

/// Persistent per-line-item metadata linking barcodes & raw abbreviations cleanly
/// without altering Isar schema collections.
class LineItemMetadata {
  final String? barcode;
  final String? rawDescription;
  final bool needsIdentification;
  final String? resolvedBy;

  const LineItemMetadata({
    this.barcode,
    this.rawDescription,
    this.needsIdentification = false,
    this.resolvedBy,
  });

  Map<String, dynamic> toJson() => {
        'barcode': barcode,
        'rawDescription': rawDescription,
        'needsIdentification': needsIdentification,
        'resolvedBy': resolvedBy,
      };

  factory LineItemMetadata.fromJson(Map<String, dynamic> json) {
    return LineItemMetadata(
      barcode: json['barcode']?.toString(),
      rawDescription: json['rawDescription']?.toString(),
      needsIdentification: json['needsIdentification'] == true,
      resolvedBy: json['resolvedBy']?.toString(),
    );
  }
}

/// Represents a saved receipt item that still has a cryptic brand name or barcode.
class UnidentifiedReceiptItem {
  final ReceiptLineItemModel lineItem;
  final TransactionModel? transaction;
  final String? barcode;
  final String? rawDescription;

  const UnidentifiedReceiptItem({
    required this.lineItem,
    this.transaction,
    this.barcode,
    this.rawDescription,
  });
}

/// Resolves Walmart & retail UPC/EAN barcodes against local learned memory and
/// free public product databases (Open Food Facts + UPCitemdb), and lets the user
/// or bot teach & update unidentified receipt items.
class BarcodeProductService {
  static const String _prefBarcodesKey = 'barcode_product_catalog_v1';
  static const String _prefAliasesKey = 'receipt_item_aliases_v1';
  static const String _prefLineMetaKey = 'receipt_line_item_meta_v1';

  final SharedPreferences? _prefs;
  final http.Client _httpClient;

  BarcodeProductService([this._prefs, http.Client? httpClient])
      : _httpClient = httpClient ?? http.Client();

  /// Extracts digits-only barcode string if valid 8-14 digit code.
  static String? normalizeBarcode(String? raw) {
    if (raw == null) return null;
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 8 || digits.length > 14) return null;
    return digits;
  }

  /// Generates candidate UPC/EAN variants (e.g. Walmart 12-digit vs 13-digit leading zero).
  static List<String> barcodeVariants(String normalized) {
    final variants = <String>{normalized};
    if (normalized.length == 13 && normalized.startsWith('0')) {
      variants.add(normalized.substring(1));
    }
    if (normalized.length == 12 && normalized.startsWith('0')) {
      variants.add(normalized.substring(1));
      variants.add('0$normalized');
    } else if (normalized.length == 12) {
      variants.add('0$normalized');
    } else if (normalized.length == 11) {
      variants.add('0$normalized');
      variants.add('00$normalized');
    }
    return variants.toList();
  }

  Map<String, BarcodeProductInfo> _readCatalog() {
    final raw = _prefs?.getString(_prefBarcodesKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map(
        (k, v) => MapEntry(
          k,
          BarcodeProductInfo.fromJson(Map<String, dynamic>.from(v as Map)),
        ),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeCatalog(Map<String, BarcodeProductInfo> catalog) async {
    final encoded = jsonEncode(catalog.map((k, v) => MapEntry(k, v.toJson())));
    await _prefs?.setString(_prefBarcodesKey, encoded);
  }

  Map<String, String> _readAliases() {
    final raw = _prefs?.getString(_prefAliasesKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((k, v) => MapEntry(k, v.toString()));
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeAliases(Map<String, String> aliases) async {
    await _prefs?.setString(_prefAliasesKey, jsonEncode(aliases));
  }

  Map<String, LineItemMetadata> _readAllLineMeta() {
    final raw = _prefs?.getString(_prefLineMetaKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map(
        (k, v) => MapEntry(
          k,
          LineItemMetadata.fromJson(Map<String, dynamic>.from(v as Map)),
        ),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeAllLineMeta(Map<String, LineItemMetadata> map) async {
    final encoded = jsonEncode(map.map((k, v) => MapEntry(k, v.toJson())));
    await _prefs?.setString(_prefLineMetaKey, encoded);
  }

  /// Stores barcode/raw/identification metadata for a saved Isar [ReceiptLineItemModel].
  Future<void> saveLineItemMetadata(
    int lineItemId,
    LineItemMetadata meta,
  ) async {
    final all = _readAllLineMeta();
    all[lineItemId.toString()] = meta;
    await _writeAllLineMeta(all);
  }

  /// Reads stored metadata for a saved Isar [ReceiptLineItemModel].
  LineItemMetadata? getLineItemMetadata(int lineItemId) {
    return _readAllLineMeta()[lineItemId.toString()];
  }

  /// Removes stored metadata for a deleted saved [ReceiptLineItemModel].
  Future<void> removeLineItemMetadata(int lineItemId) async {
    final all = _readAllLineMeta();
    if (all.remove(lineItemId.toString()) != null) {
      await _writeAllLineMeta(all);
    }
  }

  /// Clears learned barcode product mappings, aliases, and per-line metadata.
  Future<void> clearAll() async {
    await _prefs?.remove(_prefBarcodesKey);
    await _prefs?.remove(_prefAliasesKey);
    await _prefs?.remove(_prefLineMetaKey);
  }

  /// Checks learned local product cache and receipt aliases synchronously.
  BarcodeProductInfo? lookupCached({String? barcode, String? rawText}) {
    final catalog = _readCatalog();
    final norm = normalizeBarcode(barcode);
    if (norm != null) {
      for (final variant in barcodeVariants(norm)) {
        final hit = catalog[variant];
        if (hit != null) return hit;
      }
    }

    if (rawText != null && rawText.trim().isNotEmpty) {
      final aliases = _readAliases();
      final key = rawText.trim().toUpperCase();
      final match = aliases[key];
      if (match != null && match.isNotEmpty) {
        return BarcodeProductInfo(
          barcode: norm ?? '',
          productName: match,
          source: 'user',
        );
      }
    }
    return null;
  }

  /// Looks up a barcode in local learned cache first, then Open Food Facts & UPCitemdb.
  Future<BarcodeProductInfo?> lookupBarcode(
    String rawBarcode, {
    bool allowNetwork = true,
  }) async {
    final norm = normalizeBarcode(rawBarcode);
    if (norm == null) return null;

    final cached = lookupCached(barcode: norm);
    if (cached != null) return cached;

    if (!allowNetwork) return null;

    final variants = barcodeVariants(norm);

    for (final code in variants) {
      final offHit = await _queryOpenFoodFacts(code);
      if (offHit != null) {
        await _cacheProduct(offHit);
        return offHit;
      }
    }

    for (final code in variants) {
      final upcHit = await _queryUpcItemDb(code);
      if (upcHit != null) {
        await _cacheProduct(upcHit);
        return upcHit;
      }
    }

    return null;
  }

  Future<BarcodeProductInfo?> _queryOpenFoodFacts(String code) async {
    for (final host in const [
      'world.openfoodfacts.org',
      'world.openbeautyfacts.org',
    ]) {
      try {
        final uri = Uri.https(host, '/api/v2/product/$code.json');
        final res =
            await _httpClient.get(uri).timeout(const Duration(seconds: 5));
        if (res.statusCode != 200) continue;
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        if (data['status'] != 1) continue;
        final product = data['product'];
        if (product is! Map) continue;
        final rawName = product['product_name']?.toString().trim() ??
            product['generic_name']?.toString().trim() ??
            '';
        if (rawName.isEmpty) continue;
        final brand = product['brands']?.toString().trim();
        final fullName = (brand != null &&
                brand.isNotEmpty &&
                !rawName.toLowerCase().contains(brand.toLowerCase()))
            ? '$brand $rawName'
            : rawName;
        return BarcodeProductInfo(
          barcode: code,
          productName: fullName,
          brand: brand,
          category: product['categories']?.toString().split(',').first.trim(),
          source: 'openfoodfacts',
        );
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  Future<BarcodeProductInfo?> _queryUpcItemDb(String code) async {
    try {
      final uri = Uri.https('api.upcitemdb.com', '/prod/trial/lookup', {'upc': code});
      final res = await _httpClient.get(uri).timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final items = data['items'];
      if (items is! List || items.isEmpty) return null;
      final first = items.first;
      if (first is! Map) return null;
      final title = first['title']?.toString().trim() ?? '';
      if (title.isEmpty) return null;
      return BarcodeProductInfo(
        barcode: code,
        productName: title,
        brand: first['brand']?.toString().trim(),
        category: first['category']?.toString().trim(),
        source: 'upcitemdb',
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _cacheProduct(BarcodeProductInfo info) async {
    final catalog = _readCatalog();
    for (final v in barcodeVariants(info.barcode)) {
      catalog[v] = BarcodeProductInfo(
        barcode: v,
        productName: info.productName,
        brand: info.brand,
        category: info.category,
        source: info.source,
      );
    }
    await _writeCatalog(catalog);
  }

  /// Teaches the app/bot what a barcode or abbreviated receipt line item actually is,
  /// persisting the knowledge and updating matching saved receipt items in Isar.
  Future<int> teachProduct({
    String? barcode,
    String? rawText,
    required String productName,
    String? category,
    int? targetLineItemId,
    Isar? isar,
  }) async {
    final cleanName = productName.trim();
    if (cleanName.isEmpty) return 0;

    final normCode = normalizeBarcode(barcode);
    if (normCode != null) {
      await _cacheProduct(BarcodeProductInfo(
        barcode: normCode,
        productName: cleanName,
        category: category,
        source: 'user',
      ));
    }

    if (rawText != null && rawText.trim().isNotEmpty) {
      final aliases = _readAliases();
      aliases[rawText.trim().toUpperCase()] = cleanName;
      await _writeAliases(aliases);
    }

    if (isar == null) return 0;

    final allMeta = _readAllLineMeta();
    final items = await isar.receiptLineItemModels.where().findAll();
    final normVariants =
        normCode != null ? barcodeVariants(normCode).toSet() : <String>{};
    final rawUpper = rawText?.trim().toUpperCase();

    var updatedCount = 0;
    await isar.writeTxn(() async {
      for (final item in items) {
        final meta = allMeta[item.id.toString()];
        final metaCode = normalizeBarcode(meta?.barcode);
        final matchesId = targetLineItemId != null && item.id == targetLineItemId;
        final matchesCode =
            metaCode != null && normVariants.contains(metaCode);
        final matchesRaw = rawUpper != null &&
            rawUpper.isNotEmpty &&
            ((meta?.rawDescription?.toUpperCase().contains(rawUpper) ?? false) ||
                item.description.toUpperCase().contains(rawUpper));

        if (matchesId || matchesCode || matchesRaw) {
          item.description = cleanName;
          await isar.receiptLineItemModels.put(item);
          allMeta[item.id.toString()] = LineItemMetadata(
            barcode: meta?.barcode ?? normCode,
            rawDescription: meta?.rawDescription ?? rawText ?? item.description,
            needsIdentification: false,
            resolvedBy: 'user',
          );
          updatedCount++;
        }
      }
    });

    await _writeAllLineMeta(allMeta);
    return updatedCount;
  }

  /// Returns saved receipt line items whose barcode or brand code has not yet been identified.
  Future<List<UnidentifiedReceiptItem>> getUnidentifiedItems(Isar isar) async {
    final allMeta = _readAllLineMeta();
    final lineItems =
        await isar.receiptLineItemModels.where().sortByCreatedAtDesc().findAll();
    final results = <UnidentifiedReceiptItem>[];

    for (final item in lineItems) {
      if (item.type != LineItemType.item) continue;
      final meta = allMeta[item.id.toString()];
      final flagged = meta?.needsIdentification == true ||
          (meta?.barcode != null &&
              meta?.resolvedBy == null &&
              looksAbbreviatedOrBrandOnly(item.description));
      if (!flagged) continue;

      final tx = await isar.transactionModels.get(item.transactionId);
      results.add(UnidentifiedReceiptItem(
        lineItem: item,
        transaction: tx,
        barcode: meta?.barcode,
        rawDescription: meta?.rawDescription ?? item.description,
      ));
    }

    // Newest receipt first, keeping natural top-to-bottom item order within each receipt.
    results.sort((a, b) {
      final txCmp = b.lineItem.transactionId.compareTo(a.lineItem.transactionId);
      if (txCmp != 0) return txCmp;
      return a.lineItem.order.compareTo(b.lineItem.order);
    });
    return results;
  }

  /// Heuristic for cryptic retail abbreviations / brand-only codes such as Walmart POS tags.
  static bool looksAbbreviatedOrBrandOnly(String description) {
    final clean = description.trim();
    if (clean.isEmpty) return true;
    final upper = clean.toUpperCase();
    // Numeric SKU / unknown markers
    if (RegExp(r'^(UNKNOWN|ITEM|SKU|UPC|#?\d{6,})').hasMatch(upper)) {
      return true;
    }
    // Common cryptic POS shorthand tokens or all-caps short truncated brand words
    if (RegExp(r'\b(GV|EQ|MM|KS|ONN|MS|BH|TT|WM|GEN|BRND)\b').hasMatch(upper)) {
      return true;
    }
    // All-uppercase multi-word truncated strings with very short vowels/words (e.g. "EQ BTY CLNSR", "GV CHDR CHZ")
    if (clean == upper && clean.length >= 4) {
      final words = upper.split(RegExp(r'\s+'));
      final shortOrTruncated =
          words.where((w) => w.length <= 4 || !RegExp(r'[AEIOU]').hasMatch(w)).length;
      if (shortOrTruncated >= 2 || (words.length <= 2 && clean.length <= 14)) {
        return true;
      }
    }
    return false;
  }
}

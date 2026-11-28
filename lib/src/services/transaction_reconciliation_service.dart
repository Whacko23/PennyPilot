import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:isar/isar.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persistent reconciliation state linking a transaction with its receipt
/// photo/itemization and/or bank statement record without changing Isar schema.
class ReconciliationLink {
  final int transactionId;
  final bool hasBankStatementLink;
  final String? bankStatementSource;
  final String? bankRawDescriptor;
  final DateTime? bankPostedDate;
  final bool hasReceiptLink;
  final String? receiptImagePath;
  final String? receiptMerchant;
  final DateTime? receiptDate;
  final DateTime updatedAt;

  const ReconciliationLink({
    required this.transactionId,
    this.hasBankStatementLink = false,
    this.bankStatementSource,
    this.bankRawDescriptor,
    this.bankPostedDate,
    this.hasReceiptLink = false,
    this.receiptImagePath,
    this.receiptMerchant,
    this.receiptDate,
    required this.updatedAt,
  });

  bool get isFullyReconciled => hasBankStatementLink && hasReceiptLink;

  ReconciliationLink copyWith({
    bool? hasBankStatementLink,
    String? bankStatementSource,
    String? bankRawDescriptor,
    DateTime? bankPostedDate,
    bool? hasReceiptLink,
    String? receiptImagePath,
    bool clearImagePath = false,
    String? receiptMerchant,
    DateTime? receiptDate,
    DateTime? updatedAt,
  }) {
    return ReconciliationLink(
      transactionId: transactionId,
      hasBankStatementLink: hasBankStatementLink ?? this.hasBankStatementLink,
      bankStatementSource: bankStatementSource ?? this.bankStatementSource,
      bankRawDescriptor: bankRawDescriptor ?? this.bankRawDescriptor,
      bankPostedDate: bankPostedDate ?? this.bankPostedDate,
      hasReceiptLink: hasReceiptLink ?? this.hasReceiptLink,
      receiptImagePath:
          clearImagePath ? null : (receiptImagePath ?? this.receiptImagePath),
      receiptMerchant: receiptMerchant ?? this.receiptMerchant,
      receiptDate: receiptDate ?? this.receiptDate,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'transactionId': transactionId,
        'hasBankStatementLink': hasBankStatementLink,
        'bankStatementSource': bankStatementSource,
        'bankRawDescriptor': bankRawDescriptor,
        'bankPostedDate': bankPostedDate?.toIso8601String(),
        'hasReceiptLink': hasReceiptLink,
        'receiptImagePath': receiptImagePath,
        'receiptMerchant': receiptMerchant,
        'receiptDate': receiptDate?.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory ReconciliationLink.fromJson(Map<String, dynamic> json) {
    return ReconciliationLink(
      transactionId: (json['transactionId'] as num?)?.toInt() ?? 0,
      hasBankStatementLink: json['hasBankStatementLink'] == true,
      bankStatementSource: json['bankStatementSource']?.toString(),
      bankRawDescriptor: json['bankRawDescriptor']?.toString(),
      bankPostedDate: json['bankPostedDate'] != null
          ? DateTime.tryParse(json['bankPostedDate'].toString())
          : null,
      hasReceiptLink: json['hasReceiptLink'] == true,
      receiptImagePath: json['receiptImagePath']?.toString(),
      receiptMerchant: json['receiptMerchant']?.toString(),
      receiptDate: json['receiptDate'] != null
          ? DateTime.tryParse(json['receiptDate'].toString())
          : null,
      updatedAt: json['updatedAt'] != null
          ? (DateTime.tryParse(json['updatedAt'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}

enum TransactionMatchKind {
  bankTransaction,
  itemizedReceipt,
  duplicateReceipt,
  sameStatementRow,
  generalMatch,
}

class ReconciliationCandidate {
  final TransactionModel transaction;
  final TransactionMatchKind kind;
  final double score;
  final int dayDifference;
  final String reason;
  final ReconciliationLink? existingLink;

  const ReconciliationCandidate({
    required this.transaction,
    required this.kind,
    required this.score,
    required this.dayDifference,
    required this.reason,
    this.existingLink,
  });
}

/// Matches and links bank statement entries with scanned receipts so identical
/// purchases (e.g. a $13.53 Walmart bank charge and a $13.53 Walmart receipt)
/// merge into one reconciled record rather than creating duplicate expenses.
class TransactionReconciliationService {
  static const String _prefLinksKey = 'tx_reconciliation_links_v1';

  static const Map<String, List<String>> _retailAliases = {
    'walmart': ['walmart', 'wm', 'wal-mart', 'wmt', 'wal mart', 'supercenter'],
    'target': ['target', 'tgt'],
    'starbucks': ['starbucks', 'sbux'],
    'amazon': ['amazon', 'amzn', 'mktp'],
    'costco': ['costco', 'whse'],
    'wholefoods': ['whole foods', 'wfm', 'wholefoods'],
    'samsclub': ['sams club', 'samsclub', "sam's club"],
    'walgreens': ['walgreens', 'wag'],
    'cvs': ['cvs', 'pharmacy'],
    'homedepot': ['home depot', 'homedepot', 'hd'],
    'lowes': ['lowes', "lowe's"],
    'bestbuy': ['best buy', 'bestbuy', 'bby'],
    'mcdonalds': ['mcdonalds', "mcdonald's", 'mcd'],
    'chipotle': ['chipotle'],
    'kroger': ['kroger'],
    'aldi': ['aldi'],
    'publix': ['publix'],
    'heb': ['heb', 'h-e-b'],
    'netflix': ['netflix'],
    'spotify': ['spotify'],
  };

  static const Set<String> _noiseTokens = {
    'pos',
    'debit',
    'deb',
    'credit',
    'purchase',
    'checkcard',
    'ach',
    'card',
    'recurring',
    'payment',
    'store',
    'supercenter',
    'neighborhood',
    'market',
    'inc',
    'llc',
    'corp',
    'ltd',
    'co',
    'com',
    'www',
    'the',
    'and',
    'usa',
  };

  final SharedPreferences? _prefs;

  TransactionReconciliationService([this._prefs]);

  Map<String, ReconciliationLink> _readAllLinks() {
    final raw = _prefs?.getString(_prefLinksKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map(
        (k, v) => MapEntry(
          k,
          ReconciliationLink.fromJson(Map<String, dynamic>.from(v as Map)),
        ),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeAllLinks(Map<String, ReconciliationLink> map) async {
    final encoded = jsonEncode(map.map((k, v) => MapEntry(k, v.toJson())));
    await _prefs?.setString(_prefLinksKey, encoded);
  }

  ReconciliationLink? getLink(int transactionId) {
    if (transactionId <= 0) return null;
    return _readAllLinks()[transactionId.toString()];
  }

  Map<int, ReconciliationLink> getAllLinksByTxId() {
    final raw = _readAllLinks();
    final result = <int, ReconciliationLink>{};
    for (final entry in raw.entries) {
      final id = int.tryParse(entry.key);
      if (id != null) {
        result[id] = entry.value;
      }
    }
    return result;
  }

  Future<void> saveLink(ReconciliationLink link) async {
    if (link.transactionId <= 0) return;
    final all = _readAllLinks();
    all[link.transactionId.toString()] = link;
    await _writeAllLinks(all);
  }

  Future<void> removeLink(int transactionId) async {
    final all = _readAllLinks();
    if (all.remove(transactionId.toString()) != null) {
      await _writeAllLinks(all);
    }
  }

  Future<Directory> _resolveReceiptsDirectory(
    Directory? receiptsDirOverride,
  ) async {
    if (receiptsDirOverride != null) {
      if (!await receiptsDirOverride.exists()) {
        await receiptsDirOverride.create(recursive: true);
      }
      return receiptsDirOverride;
    }
    final supportDir = await getApplicationSupportDirectory();
    final receiptsDir = Directory(p.join(supportDir.path, 'receipts'));
    if (!await receiptsDir.exists()) {
      await receiptsDir.create(recursive: true);
    }
    return receiptsDir;
  }

  String _normalizeImageExt(String? rawExt) {
    final trimmed = (rawExt ?? '').trim().toLowerCase();
    if (trimmed.isEmpty) return '.jpg';
    final dotted = trimmed.startsWith('.') ? trimmed : '.$trimmed';
    // Allow safe image extensions only; fallback to .jpg otherwise.
    if (RegExp(r'^\.[a-z0-9]{2,5}$').hasMatch(dotted)) {
      return dotted;
    }
    return '.jpg';
  }

  /// Copies a scanned receipt photo into app support storage and returns the path.
  Future<String?> persistReceiptImage(
    File sourceFile,
    int transactionId, {
    Directory? receiptsDirOverride,
  }) async {
    try {
      if (!await sourceFile.exists()) return null;
      final receiptsDir = await _resolveReceiptsDirectory(receiptsDirOverride);
      final ext = _normalizeImageExt(p.extension(sourceFile.path));
      final destPath = p.join(receiptsDir.path, 'receipt_$transactionId$ext');
      if (sourceFile.path != destPath) {
        await sourceFile.copy(destPath);
      }
      return destPath;
    } catch (_) {
      return null;
    }
  }

  /// Writes raw receipt photo bytes (e.g., from a restored backup) into local
  /// app support storage and returns the new path.
  Future<String?> persistReceiptImageBytes(
    Uint8List bytes,
    int transactionId, {
    String ext = '.jpg',
    Directory? receiptsDirOverride,
  }) async {
    try {
      if (bytes.isEmpty) return null;
      final receiptsDir = await _resolveReceiptsDirectory(receiptsDirOverride);
      final cleanExt = _normalizeImageExt(ext);
      final destPath =
          p.join(receiptsDir.path, 'receipt_$transactionId$cleanExt');
      await File(destPath).writeAsBytes(bytes, flush: true);
      return destPath;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearAll() async {
    final links = _readAllLinks();
    for (final link in links.values) {
      final imgPath = link.receiptImagePath;
      if (imgPath != null && imgPath.isNotEmpty) {
        try {
          final f = File(imgPath);
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
    }
    await _prefs?.remove(_prefLinksKey);
  }

  bool isStatementTransaction(TransactionModel tx, [ReconciliationLink? link]) {
    if (link?.hasBankStatementLink == true) return true;
    final notes = tx.notes ?? '';
    return notes.startsWith('Imported from ');
  }

  bool isReceiptTransaction(TransactionModel tx, [ReconciliationLink? link]) {
    if (link?.hasReceiptLink == true) return true;
    return tx.hasLineItems || (tx.subtotalAmount != null) || (tx.taxAmount != null);
  }

  /// Finds existing transactions (bank charges, itemized receipts, or manual entries)
  /// that match a newly scanned receipt by exact amount (±$0.01), date window, and merchant.
  Future<List<ReconciliationCandidate>> findMatchesForReceipt({
    required Isar isar,
    required DateTime date,
    required double amount,
    required String merchantName,
    String? rawMerchantName,
    TransactionKind kind = TransactionKind.expense,
    int? excludeTransactionId,
  }) async {
    if (amount <= 0) return const [];
    final links = _readAllLinks();
    final minDate =
        DateTime(date.year, date.month, date.day).subtract(const Duration(days: 5));
    final maxDate =
        DateTime(date.year, date.month, date.day).add(const Duration(days: 5, hours: 23, minutes: 59));

    final nearby = await isar.transactionModels
        .filter()
        .kindEqualTo(kind)
        .dateBetween(minDate, maxDate)
        .findAll();

    final candidates = <ReconciliationCandidate>[];
    for (final tx in nearby) {
      if (excludeTransactionId != null && tx.id == excludeTransactionId) {
        continue;
      }
      if ((tx.amount - amount).abs() > 0.015) continue;

      final link = links[tx.id.toString()];
      final dayDiff = _calendarDayDifference(date, tx.date);
      final sim = merchantSimilarity(
        merchantName,
        rawMerchantName ?? '',
        tx.merchantName,
        tx.rawMerchantName ?? '',
      );

      final hasNonWholeCents = ((amount * 100).round() % 100) != 0;
      final merchantCompatible = sim >= 0.35;
      if (!merchantCompatible && !(dayDiff <= 2 && hasNonWholeCents)) {
        continue;
      }
      if (dayDiff > 4) continue;

      final fromBank = isStatementTransaction(tx, link);
      final fromReceipt = isReceiptTransaction(tx, link);

      TransactionMatchKind matchKind;
      String reason;
      if (fromReceipt && !fromBank) {
        matchKind = TransactionMatchKind.duplicateReceipt;
        reason = 'Already saved as itemized receipt ($dayDiff d apart)';
      } else if (fromBank && !fromReceipt) {
        matchKind = TransactionMatchKind.bankTransaction;
        reason = dayDiff == 0
            ? 'Same-day bank transaction (\$${tx.amount.toStringAsFixed(2)})'
            : 'Bank charge posted ${dayDiff}d apart (\$${tx.amount.toStringAsFixed(2)})';
      } else if (fromReceipt && fromBank) {
        matchKind = TransactionMatchKind.duplicateReceipt;
        reason = 'Already reconciled with receipt & bank statement';
      } else {
        matchKind = TransactionMatchKind.generalMatch;
        reason = dayDiff == 0
            ? 'Same amount & date (\$${tx.amount.toStringAsFixed(2)})'
            : 'Same amount within ${dayDiff}d (\$${tx.amount.toStringAsFixed(2)})';
      }

      final baseScore = fromBank && !fromReceipt ? 0.45 : 0.35;
      final score = (baseScore +
              sim * 0.40 +
              ((4 - dayDiff).clamp(0, 4) / 4.0) * 0.15)
          .clamp(0.0, 1.0);

      candidates.add(ReconciliationCandidate(
        transaction: tx,
        kind: matchKind,
        score: score,
        dayDifference: dayDiff,
        reason: reason,
        existingLink: link,
      ));
    }

    candidates.sort((a, b) {
      // Prioritize unlinked bank charges over already-itemized duplicates.
      final aBankPriority = a.kind == TransactionMatchKind.bankTransaction ? 1 : 0;
      final bBankPriority = b.kind == TransactionMatchKind.bankTransaction ? 1 : 0;
      if (aBankPriority != bBankPriority) {
        return bBankPriority.compareTo(aBankPriority);
      }
      return b.score.compareTo(a.score);
    });
    return candidates;
  }

  /// Finds an existing Isar transaction matching an incoming bank statement row:
  /// - Re-importing the same bank row -> [TransactionMatchKind.sameStatementRow]
  /// - Matching an already-scanned receipt -> [TransactionMatchKind.itemizedReceipt]
  ReconciliationCandidate? findMatchForStatementRow({
    required List<TransactionModel> existingTransactions,
    required Map<int, ReconciliationLink> linksByTxId,
    required Set<int> alreadyClaimedTxIds,
    required DateTime date,
    required double amount,
    required String merchantName,
    required String rawDescription,
    required TransactionKind kind,
  }) {
    ReconciliationCandidate? best;
    final hasNonWholeCents = ((amount * 100).round() % 100) != 0;

    for (final tx in existingTransactions) {
      if (tx.kind != kind) continue;
      if ((tx.amount - amount).abs() > 0.015) continue;

      final dayDiff = _calendarDayDifference(date, tx.date);
      if (dayDiff > 4) continue;

      final link = linksByTxId[tx.id];
      final sim = merchantSimilarity(
        merchantName,
        rawDescription,
        tx.merchantName,
        tx.rawMerchantName ?? '',
      );
      final fromBank = isStatementTransaction(tx, link);
      final fromReceipt = isReceiptTransaction(tx, link);
      final postedDiff = link?.bankPostedDate != null
          ? _calendarDayDifference(date, link!.bankPostedDate!)
          : dayDiff;

      // Re-importing the same statement row (matches transaction date or linked bankPostedDate)
      if (fromBank && (dayDiff == 0 || postedDiff == 0) && sim >= 0.45) {
        final cand = ReconciliationCandidate(
          transaction: tx,
          kind: TransactionMatchKind.sameStatementRow,
          score: 0.99,
          dayDifference: dayDiff,
          reason: 'Already imported from statement',
          existingLink: link,
        );
        if (best == null || cand.score > best.score) best = cand;
        continue;
      }

      if (alreadyClaimedTxIds.contains(tx.id)) continue;

      final merchantCompatible = sim >= 0.35;
      if (!merchantCompatible && !(dayDiff <= 2 && hasNonWholeCents)) {
        continue;
      }

      if (fromReceipt && link?.hasBankStatementLink != true) {
        final score =
            (0.45 + sim * 0.40 + ((4 - dayDiff).clamp(0, 4) / 4.0) * 0.15)
                .clamp(0.0, 1.0);
        final cand = ReconciliationCandidate(
          transaction: tx,
          kind: TransactionMatchKind.itemizedReceipt,
          score: score,
          dayDifference: dayDiff,
          reason: dayDiff == 0
              ? 'Matches saved ${tx.merchantName} receipt'
              : 'Matches ${tx.merchantName} receipt (${dayDiff}d apart)',
          existingLink: link,
        );
        if (best == null || cand.score > best.score) best = cand;
      } else if (!fromBank && dayDiff == 0 && sim >= 0.5) {
        final cand = ReconciliationCandidate(
          transaction: tx,
          kind: TransactionMatchKind.generalMatch,
          score: (0.40 + sim * 0.5).clamp(0.0, 1.0),
          dayDifference: dayDiff,
          reason: 'Matches existing ${tx.merchantName} entry',
          existingLink: link,
        );
        if (best == null || cand.score > best.score) best = cand;
      }
    }

    return best;
  }

  /// Links an existing bank statement / un-itemized transaction with newly scanned receipt details.
  Future<void> markReceiptLinked({
    required int transactionId,
    required String receiptMerchant,
    required DateTime receiptDate,
    String? receiptImagePath,
    String? fallbackBankSource,
    String? fallbackBankRaw,
    DateTime? fallbackBankDate,
  }) async {
    final existing = getLink(transactionId);
    final updated = (existing ??
            ReconciliationLink(
              transactionId: transactionId,
              hasBankStatementLink: fallbackBankSource != null,
              bankStatementSource: fallbackBankSource,
              bankRawDescriptor: fallbackBankRaw,
              bankPostedDate: fallbackBankDate,
              updatedAt: DateTime.now(),
            ))
        .copyWith(
      hasReceiptLink: true,
      receiptMerchant: receiptMerchant,
      receiptDate: receiptDate,
      receiptImagePath: receiptImagePath,
      updatedAt: DateTime.now(),
    );
    await saveLink(updated);
  }

  /// Links an existing transaction (such as an itemized receipt) with a bank statement record.
  Future<void> markBankStatementLinked({
    required int transactionId,
    required String statementSource,
    required String rawDescriptor,
    required DateTime postedDate,
    bool alsoHasReceipt = false,
    String? existingMerchant,
    DateTime? existingDate,
  }) async {
    final existing = getLink(transactionId);
    final updated = (existing ??
            ReconciliationLink(
              transactionId: transactionId,
              hasReceiptLink: alsoHasReceipt,
              receiptMerchant: alsoHasReceipt ? existingMerchant : null,
              receiptDate: alsoHasReceipt ? existingDate : null,
              updatedAt: DateTime.now(),
            ))
        .copyWith(
      hasBankStatementLink: true,
      bankStatementSource: statementSource,
      bankRawDescriptor: rawDescriptor,
      bankPostedDate: postedDate,
      updatedAt: DateTime.now(),
    );
    await saveLink(updated);
  }

  /// Merges newly scanned receipt breakdown + line items onto an existing matched
  /// bank transaction (or updates a matched duplicate receipt) without creating
  /// a duplicate expenditure row in Isar. Returns the linked transaction ID.
  Future<({int transactionId, List<int> savedLineItemIds})>
      linkScannedReceiptToExisting({
    required Isar isar,
    required int targetTransactionId,
    required String merchantName,
    String? rawMerchantName,
    required double totalAmount,
    double? subtotalAmount,
    double? taxAmount,
    double? tipAmount,
    double? discountAmount,
    required DateTime receiptDate,
    int? categoryId,
    String? categoryName,
    ConfidenceLevel confidence = ConfidenceLevel.medium,
    required List<ReceiptLineItemModel> lineItems,
    File? receiptImageFile,
  }) async {
    final existing = await isar.transactionModels.get(targetTransactionId);
    if (existing == null) {
      throw StateError('Target transaction $targetTransactionId not found.');
    }

    final existingLink = getLink(targetTransactionId);
    final wasBank = isStatementTransaction(existing, existingLink);
    final savedLineItemIds = <int>[];

    await isar.writeTxn(() async {
      // Upgrade cryptic/POS bank descriptors when linking a cleaner receipt name.
      final curLower = existing.merchantName.trim().toLowerCase();
      if (existing.merchantName.trim().isEmpty ||
          curLower == 'unknown merchant' ||
          existing.merchantName.toUpperCase() == existing.merchantName ||
          (curLower.startsWith('wm ') &&
              merchantName.toLowerCase().contains('walmart'))) {
        existing.merchantName = merchantName;
      }
      existing.rawMerchantName ??= rawMerchantName;
      existing.subtotalAmount = subtotalAmount ?? existing.subtotalAmount;
      existing.taxAmount = taxAmount ?? existing.taxAmount;
      existing.tipAmount = tipAmount ?? existing.tipAmount;
      existing.discountAmount = discountAmount ?? existing.discountAmount;
      existing.categoryId ??= categoryId;
      if ((existing.category == null || existing.category!.isEmpty) &&
          categoryName != null) {
        existing.category = categoryName;
      }
      final purchaseItems =
          lineItems.where((i) => i.type == LineItemType.item).toList();
      if (purchaseItems.isNotEmpty) {
        existing.hasLineItems = true;
      }
      if (existing.extractionConfidence.index > confidence.index) {
        existing.extractionConfidence = confidence;
      }
      existing.updatedAt = DateTime.now();

      final linkNote =
          'Linked receipt ($merchantName • \$${totalAmount.toStringAsFixed(2)})';
      if (existing.notes == null || existing.notes!.trim().isEmpty) {
        existing.notes = linkNote;
      } else if (!existing.notes!.contains('Linked receipt')) {
        existing.notes = '${existing.notes}\n$linkNote';
      }

      await isar.transactionModels.put(existing);

      // Replace previous line items if updating, keeping latest itemized scan authoritative.
      await isar.receiptLineItemModels
          .filter()
          .transactionIdEqualTo(targetTransactionId)
          .deleteAll();

      for (final li in lineItems) {
        li.transactionId = targetTransactionId;
        final liId = await isar.receiptLineItemModels.put(li);
        savedLineItemIds.add(liId);
      }
    });

    final savedImgPath = receiptImageFile != null
        ? await persistReceiptImage(receiptImageFile, targetTransactionId)
        : existingLink?.receiptImagePath;

    await markReceiptLinked(
      transactionId: targetTransactionId,
      receiptMerchant: merchantName,
      receiptDate: receiptDate,
      receiptImagePath: savedImgPath,
      fallbackBankSource: wasBank
          ? (existingLink?.bankStatementSource ?? existing.notes)
          : null,
      fallbackBankRaw: wasBank
          ? (existingLink?.bankRawDescriptor ?? existing.rawMerchantName)
          : null,
      fallbackBankDate: wasBank ? existing.date : null,
    );

    return (
      transactionId: targetTransactionId,
      savedLineItemIds: savedLineItemIds,
    );
  }

  static int _calendarDayDifference(DateTime a, DateTime b) {
    final da = DateTime(a.year, a.month, a.day);
    final db = DateTime(b.year, b.month, b.day);
    return da.difference(db).inDays.abs();
  }

  /// Computes normalized merchant similarity (0.0 .. 1.0), recognizing bank POS shorthand.
  static double merchantSimilarity(
    String aName,
    String aRaw,
    String bName,
    String bRaw,
  ) {
    final combinedA = '$aName $aRaw'.trim();
    final combinedB = '$bName $bRaw'.trim();
    final canonicalA = _canonicalRetailKey(combinedA);
    final canonicalB = _canonicalRetailKey(combinedB);
    if (canonicalA != null && canonicalA == canonicalB) {
      return 1.0;
    }

    final cleanA = _stripForSimilarity(aName);
    final cleanB = _stripForSimilarity(bName);
    if (cleanA.isNotEmpty && cleanB.isNotEmpty) {
      if (cleanA == cleanB) return 1.0;
      if (cleanA.contains(cleanB) || cleanB.contains(cleanA)) {
        return 0.85;
      }
    }

    final tokensA = _meaningfulTokens(combinedA);
    final tokensB = _meaningfulTokens(combinedB);
    if (tokensA.isEmpty || tokensB.isEmpty) return 0.0;

    final overlap = tokensA.intersection(tokensB).length;
    if (overlap == 0) return 0.0;
    final union = tokensA.union(tokensB).length;
    return ((overlap / union) + 0.35 * (overlap >= 1 ? 1 : 0)).clamp(0.0, 0.95);
  }

  static String? _canonicalRetailKey(String text) {
    final lower = text.toLowerCase();
    for (final entry in _retailAliases.entries) {
      for (final alias in entry.value) {
        if (RegExp(r'\b' + RegExp.escape(alias) + r'\b').hasMatch(lower)) {
          return entry.key;
        }
      }
    }
    return null;
  }

  static String _stripForSimilarity(String s) {
    return s
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static Set<String> _meaningfulTokens(String s) {
    final words = s
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z\s]'), ' ')
        .split(RegExp(r'\s+'));
    return words
        .where((w) => w.length >= 2 && !_noiseTokens.contains(w))
        .toSet();
  }
}

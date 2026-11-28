import 'dart:convert';
import 'dart:io';

import 'package:csv/csv.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:intl/intl.dart';
import 'package:isar/isar.dart';
import 'package:path/path.dart' as p;
import 'package:pennypilot/src/data/models/category_model.dart';
import 'package:pennypilot/src/data/models/subscription_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/services/accounts_debt_service.dart';
import 'package:pennypilot/src/services/categorization_service.dart';
import 'package:pennypilot/src/services/merchant_normalization_service.dart';
import 'package:pennypilot/src/services/ocr_layout_helper.dart';
import 'package:pennypilot/src/services/receipt_extraction_service.dart';
import 'package:pennypilot/src/services/subscription_intelligence_service.dart';
import 'package:pennypilot/src/services/transaction_reconciliation_service.dart';

enum BankEntryMatchType {
  none,
  linksToReceipt,
  duplicateStatementRow,
}

/// Parsed transaction row from a bank statement prior to persistence.
class BankStatementEntry {
  final DateTime date;
  final String rawDescription;
  final String merchantName;
  final double amount;
  TransactionKind kind;
  final int? categoryId;
  final String categoryName;
  final String currency;
  bool isSubscription;
  SubscriptionFrequency? subscriptionFrequency;
  final bool isDuplicate;
  final int? matchedTransactionId;
  final BankEntryMatchType matchType;
  final String? matchReason;
  bool selected;

  BankStatementEntry({
    required this.date,
    required this.rawDescription,
    required this.merchantName,
    required this.amount,
    required this.kind,
    this.categoryId,
    required this.categoryName,
    this.currency = 'USD',
    this.isSubscription = false,
    this.subscriptionFrequency,
    this.isDuplicate = false,
    this.matchedTransactionId,
    this.matchType = BankEntryMatchType.none,
    this.matchReason,
    bool? selected,
  }) : selected = selected ?? !isDuplicate;
}

/// Subscription detected from recurring statement rows or known subscription billing descriptors.
class DetectedStatementSubscription {
  final String serviceName;
  final double chargeAmount;
  final double monthlyEquivalent;
  final SubscriptionFrequency frequency;
  final int occurrences;
  final DateTime lastChargedDate;
  final DateTime nextRenewalDate;
  final int? categoryId;
  final String categoryName;
  final String currency;
  final SubscriptionDetectionSource detectionSource;
  bool selected;

  DetectedStatementSubscription({
    required this.serviceName,
    required this.chargeAmount,
    required this.monthlyEquivalent,
    required this.frequency,
    required this.occurrences,
    required this.lastChargedDate,
    required this.nextRenewalDate,
    this.categoryId,
    required this.categoryName,
    this.currency = 'USD',
    required this.detectionSource,
    this.selected = true,
  });
}

/// Per-month expenditure, income, subscription, and category aggregation.
class MonthlyExpenditureSummary {
  final DateTime month;
  final double expenditure;
  final double income;
  final double subscriptionExpenditure;
  final int transactionCount;
  final Map<String, double> categoryBreakdown;

  const MonthlyExpenditureSummary({
    required this.month,
    required this.expenditure,
    required this.income,
    required this.subscriptionExpenditure,
    required this.transactionCount,
    required this.categoryBreakdown,
  });

  String get label => DateFormat.yMMM().format(month);
  double get netCashFlow => income - expenditure;
}

/// Optional account balance, APR, and minimum payment extracted from statement headers.
class BankStatementMetadata {
  final double? endingBalance;
  final double? aprPercent;
  final double? minimumPayment;
  final double? creditLimit;
  final String? accountLabel;
  final FinancialAccountType? suggestedAccountType;

  const BankStatementMetadata({
    this.endingBalance,
    this.aprPercent,
    this.minimumPayment,
    this.creditLimit,
    this.accountLabel,
    this.suggestedAccountType,
  });

  bool get hasAnyData =>
      endingBalance != null ||
      aprPercent != null ||
      minimumPayment != null ||
      creditLimit != null ||
      (accountLabel != null && accountLabel!.isNotEmpty);
}

/// Full parsed statement analysis including monthly expenditure and detected subscriptions.
class BankStatementParseResult {
  final String sourceName;
  final String sourceFormat;
  final List<BankStatementEntry> entries;
  final List<DetectedStatementSubscription> detectedSubscriptions;
  final List<MonthlyExpenditureSummary> monthlySummaries;
  final double totalExpenditure;
  final double totalIncome;
  final double totalMonthlySubscriptions;
  final int duplicateCount;
  final List<String> warnings;
  final BankStatementMetadata? statementMetadata;

  const BankStatementParseResult({
    required this.sourceName,
    required this.sourceFormat,
    required this.entries,
    required this.detectedSubscriptions,
    required this.monthlySummaries,
    required this.totalExpenditure,
    required this.totalIncome,
    required this.totalMonthlySubscriptions,
    required this.duplicateCount,
    this.warnings = const [],
    this.statementMetadata,
  });
}

/// Summary returned after committing a parsed bank statement to Isar.
class BankStatementImportCommitResult {
  final int importedTransactions;
  final int linkedTransactions;
  final int skippedDuplicates;
  final int savedSubscriptions;
  final double totalExpenditure;
  final double monthlySubscriptionTotal;

  const BankStatementImportCommitResult({
    required this.importedTransactions,
    this.linkedTransactions = 0,
    required this.skippedDuplicates,
    required this.savedSubscriptions,
    required this.totalExpenditure,
    required this.monthlySubscriptionTotal,
  });
}

/// Parses CSV, TXT, PDF, and image bank statements, computes monthly expenditure
/// and recurring monthly subscriptions, and imports records into Isar.
class BankStatementService {
  static const MethodChannel _pdfChannel =
      MethodChannel('pennypilot/pdf_renderer');

  static const List<String> _knownSubscriptionKeywords = [
    'netflix',
    'spotify',
    'apple.com/bill',
    'icloud',
    'apple music',
    'apple one',
    'youtube premium',
    'youtube tv',
    'amazon prime',
    'prime video',
    'disney+',
    'disney plus',
    'hulu',
    'hbo',
    'max.com',
    'paramount+',
    'peacock',
    'chatgpt',
    'openai',
    'anthropic',
    'claude.ai',
    'google one',
    'google storage',
    'microsoft 365',
    'xbox',
    'playstation',
    'nintendo',
    'adobe',
    'dropbox',
    'github',
    'notion',
    'figma',
    'canva',
    'patreon',
    'substack',
    'audible',
    'kindle unlimited',
    'planet fitness',
    'equinox',
    'orangetheory',
    'peloton',
    'at&t',
    'verizon',
    't-mobile',
    'comcast',
    'xfinity',
    'mint mobile',
    'duolingo',
  ];

  static final RegExp _statementHeaderSkipPattern = RegExp(
    r'\b(beginning\s+balance|ending\s+balance|opening\s+balance|closing\s+balance|previous\s+balance|statement\s+balance|available\s+balance|total\s+deposits|total\s+withdrawals|total\s+credits|total\s+debits|page\s+\d+\s+of\s+\d+|account\s+number|statement\s+period)\b',
    caseSensitive: false,
  );

  final Isar _isar;
  final MerchantNormalizationService _merchantService;
  final CategorizationService _categorizationService;
  final SubscriptionIntelligenceService _subscriptionService;
  final TransactionReconciliationService _reconciliationService;

  BankStatementService(
    this._isar,
    this._merchantService,
    this._categorizationService,
    this._subscriptionService, [
    TransactionReconciliationService? reconciliationService,
  ]) : _reconciliationService =
            reconciliationService ?? TransactionReconciliationService();

  /// Import and analyze a bank statement from `.csv`, `.tsv`, `.txt`, `.pdf`, or image files.
  Future<BankStatementParseResult> importFile(
    File file, {
    String defaultCurrency = 'USD',
  }) async {
    final ext = p.extension(file.path).toLowerCase();
    final name = p.basename(file.path);

    if (ext == '.csv' || ext == '.tsv' || ext == '.txt') {
      final bytes = await file.readAsBytes();
      final text = _decodeText(bytes);
      if (ext == '.csv' || ext == '.tsv' || _looksDelimited(text)) {
        return parseCsvText(
          text,
          sourceName: name,
          defaultCurrency: defaultCurrency,
        );
      }
      return parseStatementText(
        text,
        sourceName: name,
        sourceFormat: 'Text Bank Statement',
        defaultCurrency: defaultCurrency,
      );
    }

    if (ext == '.pdf') {
      final ocrText = await _extractTextFromPdf(file.path);
      return parseStatementText(
        ocrText,
        sourceName: name,
        sourceFormat: 'PDF Bank Statement (OCR)',
        defaultCurrency: defaultCurrency,
      );
    }

    if (ext == '.png' ||
        ext == '.jpg' ||
        ext == '.jpeg' ||
        ext == '.webp' ||
        ext == '.bmp') {
      final recognizer = TextRecognizer();
      try {
        final recognized =
            await recognizer.processImage(InputImage.fromFilePath(file.path));
        return await parseStatementText(
          _reconstructTableText(recognized),
          sourceName: name,
          sourceFormat: 'Image Bank Statement (OCR)',
          defaultCurrency: defaultCurrency,
        );
      } finally {
        await recognizer.close();
      }
    }

    throw UnsupportedError(
      'Unsupported file format "$ext". Please select a CSV, TXT, PDF, or screenshot image.',
    );
  }

  /// Parse a CSV/TSV/semicolon-delimited bank or credit-card statement.
  Future<BankStatementParseResult> parseCsvText(
    String csvContent, {
    String sourceName = 'statement.csv',
    String defaultCurrency = 'USD',
    bool? positiveAmountsAreExpenses,
  }) async {
    final normalizedContent = csvContent
        .replaceFirst('\ufeff', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .trim();

    if (normalizedContent.isEmpty) {
      return _emptyResult(
        sourceName: sourceName,
        sourceFormat: 'CSV Statement',
        warning: 'The selected CSV file is empty.',
      );
    }

    final lines = normalizedContent
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .toList();
    final delimiter = _detectDelimiter(lines);
    final rows = CsvToListConverter(
      fieldDelimiter: delimiter,
      eol: '\n',
      shouldParseNumbers: false,
    ).convert(normalizedContent);

    final metadata = _extractStatementMetadata(normalizedContent, sourceName);

    final headerInfo = _locateHeaderRow(rows);
    if (headerInfo == null) {
      return parseStatementText(
        normalizedContent,
        sourceName: sourceName,
        sourceFormat: 'Statement Text',
        defaultCurrency: defaultCurrency,
        extractedMetadata: metadata,
      );
    }

    final headerIdx = headerInfo.rowIndex;
    final colMap = headerInfo.columns;
    final dataRows = rows.skip(headerIdx + 1).toList();

    // First pass gathers parsed signed values so we can infer whether positive values mean expenses (e.g. CC CSVs).
    final rawCandidates = <_CsvRowCandidate>[];
    var sawNegativeAmount = false;
    var sawPositiveAmount = false;

    for (final row in dataRows) {
      if (row.isEmpty || row.every((c) => c.toString().trim().isEmpty)) {
        continue;
      }

      final dateCell = _cell(row, colMap.dateIdx);
      final parsedDate = ReceiptExtractionService.parseFlexibleDate(dateCell);
      if (parsedDate == null) continue;

      final desc = _pickDescription(row, colMap);
      if (desc.isEmpty || _statementHeaderSkipPattern.hasMatch(desc)) continue;

      final currency = colMap.currencyIdx != null &&
              _cell(row, colMap.currencyIdx).isNotEmpty
          ? _cell(row, colMap.currencyIdx).toUpperCase()
          : defaultCurrency;

      if (colMap.debitIdx != null || colMap.creditIdx != null) {
        final debitVal = _parseSignedBankAmount(_cell(row, colMap.debitIdx));
        final creditVal = _parseSignedBankAmount(_cell(row, colMap.creditIdx));
        if (debitVal != null && debitVal.abs() > 0) {
          rawCandidates.add(_CsvRowCandidate(
            date: parsedDate,
            description: desc,
            signedAmount: -debitVal.abs(),
            explicitKind: TransactionKind.expense,
            currency: currency,
            categoryHint: _cell(row, colMap.categoryIdx),
          ));
          continue;
        }
        if (creditVal != null && creditVal.abs() > 0) {
          rawCandidates.add(_CsvRowCandidate(
            date: parsedDate,
            description: desc,
            signedAmount: creditVal.abs(),
            explicitKind: TransactionKind.income,
            currency: currency,
            categoryHint: _cell(row, colMap.categoryIdx),
          ));
          continue;
        }
      }

      if (colMap.amountIdx != null) {
        final amountCell = _cell(row, colMap.amountIdx);
        final signed = _parseSignedBankAmount(amountCell);
        if (signed == null || signed == 0) continue;

        final typeHint = _cell(row, colMap.typeIdx).toLowerCase();
        TransactionKind? explicitKind;
        if (typeHint.contains('debit') ||
            typeHint.contains('expense') ||
            typeHint.contains('sale') ||
            typeHint.contains('purchase') ||
            typeHint.contains('withdrawal') ||
            amountCell.toUpperCase().contains('DR')) {
          explicitKind = TransactionKind.expense;
        } else if (typeHint.contains('credit') ||
            typeHint.contains('income') ||
            typeHint.contains('deposit') ||
            typeHint.contains('refund') ||
            amountCell.toUpperCase().contains('CR')) {
          explicitKind = TransactionKind.income;
        }

        if (explicitKind == null) {
          if (signed < 0) sawNegativeAmount = true;
          if (signed > 0) sawPositiveAmount = true;
        }

        rawCandidates.add(_CsvRowCandidate(
          date: parsedDate,
          description: desc,
          signedAmount: signed,
          explicitKind: explicitKind,
          currency: currency,
          categoryHint: _cell(row, colMap.categoryIdx),
        ));
      }
    }

    // If a single-amount CSV only contains positive values (typical for Amex/Credit Card/PennyPilot exports),
    // treat positive rows as expenses unless the caller explicitly says otherwise.
    final treatPositiveAsExpense =
        positiveAmountsAreExpenses ?? (!sawNegativeAmount && sawPositiveAmount);

    final stagedEntries = <_StagedEntry>[];
    for (final c in rawCandidates) {
      TransactionKind kind;
      if (c.explicitKind != null) {
        kind = c.explicitKind!;
      } else if (c.signedAmount < 0) {
        kind = TransactionKind.expense;
      } else {
        kind = treatPositiveAsExpense
            ? TransactionKind.expense
            : TransactionKind.income;
      }

      stagedEntries.add(_StagedEntry(
        date: c.date,
        rawDescription: c.description,
        amount: c.signedAmount.abs(),
        kind: kind,
        currency: c.currency,
        categoryHint: c.categoryHint,
      ));
    }

    return _buildAnalysisResult(
      stagedEntries,
      sourceName: sourceName,
      sourceFormat: 'CSV Statement',
      statementMetadata: metadata,
    );
  }

  /// Parse plain or OCR-extracted text from a PDF or image bank statement.
  Future<BankStatementParseResult> parseStatementText(
    String rawText, {
    String sourceName = 'Statement',
    String sourceFormat = 'Statement Text',
    String defaultCurrency = 'USD',
    bool positiveAmountsAreExpenses = true,
    BankStatementMetadata? extractedMetadata,
  }) async {
    final normalized = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final metadata =
        extractedMetadata ?? _extractStatementMetadata(normalized, sourceName);
    final lines = normalized
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final yearMatch = RegExp(r'\b(20\d{2})\b').firstMatch(normalized);
    final fallbackYear = yearMatch != null
        ? int.tryParse(yearMatch.group(1)!) ?? DateTime.now().year
        : DateTime.now().year;

    final leadingDateRegex = RegExp(
      r'^(\d{4}[-/]\d{1,2}[-/]\d{1,2}|\d{1,2}[./-]\d{1,2}(?:[./-]\d{2,4})?|[A-Za-z]{3,9}\s+\d{1,2}(?:,?\s+\d{4})?)\s+(.+)$',
      caseSensitive: false,
    );
    // Matches either `<txAmount>` or `<txAmount>  <runningBalance>` at the end of a statement line.
    final trailingAmountsRegex = RegExp(
      r'\s+([(\-+]*\s*[\$€£]?\s*(?:\d{1,3}(?:,\d{3})+|\d+)(?:[.,]\d{2})\)?(?:\s*(?:CR|DR))?)(?:\s+([(\-+]*\s*[\$€£]?\s*(?:\d{1,3}(?:,\d{3})+|\d+)(?:[.,]\d{2})\)?(?:\s*(?:CR|DR))?))?$',
      caseSensitive: false,
    );

    final staged = <_StagedEntry>[];
    for (final line in lines) {
      if (_statementHeaderSkipPattern.hasMatch(line)) continue;
      final dm = leadingDateRegex.firstMatch(line);
      if (dm == null) continue;

      final dateStr = dm.group(1)!.trim();
      final remainder = dm.group(2)!.trim();
      final am = trailingAmountsRegex.firstMatch(remainder);
      if (am == null) continue;

      final desc = remainder.substring(0, am.start).trim();
      final amountStr = am.group(1)!.trim();
      if (desc.isEmpty) continue;

      if (_statementHeaderSkipPattern.hasMatch(desc)) continue;
      final parsedDate = ReceiptExtractionService.parseFlexibleDate(
        dateStr,
        fallbackYear: fallbackYear,
      );
      if (parsedDate == null) continue;

      final signed = _parseSignedBankAmount(amountStr);
      if (signed == null || signed == 0) continue;

      final upperAmt = amountStr.toUpperCase();
      final upperDesc = desc.toUpperCase();
      TransactionKind kind;
      if (upperAmt.contains('CR') ||
          upperDesc.contains('DIRECT DEPOSIT') ||
          upperDesc.contains('PAYROLL') ||
          upperDesc.contains('SALARY') ||
          (signed > 0 && !amountStr.contains('(') && !positiveAmountsAreExpenses)) {
        kind = TransactionKind.income;
      } else if (signed < 0 || amountStr.contains('(') || upperAmt.contains('DR')) {
        kind = TransactionKind.expense;
      } else {
        kind = positiveAmountsAreExpenses
            ? TransactionKind.expense
            : TransactionKind.income;
      }

      staged.add(_StagedEntry(
        date: parsedDate,
        rawDescription: desc,
        amount: signed.abs(),
        kind: kind,
        currency: defaultCurrency,
      ));
    }

    return _buildAnalysisResult(
      staged,
      sourceName: sourceName,
      sourceFormat: sourceFormat,
      statementMetadata: metadata,
    );
  }

  /// Recompute monthly expenditure & subscriptions after user edits or toggles in the preview UI.
  Future<BankStatementParseResult> recomputePreview(
    BankStatementParseResult current,
  ) async {
    final existingTx = await _isar.transactionModels.where().findAll();
    final categories = await _isar.categoryModels.where().findAll();
    final catMap = {for (final c in categories) c.id: c.name};

    return _finalizeResult(
      entries: current.entries,
      existingTransactions: existingTx,
      categoryNamesById: catMap,
      sourceName: current.sourceName,
      sourceFormat: current.sourceFormat,
      warnings: current.warnings,
      statementMetadata: current.statementMetadata,
    );
  }

  /// Persist selected transactions and detected monthly subscriptions into Isar.
  Future<BankStatementImportCommitResult> commitImport(
    BankStatementParseResult parsed,
  ) async {
    final selectedEntries = parsed.entries.where((e) => e.selected).toList();
    final skippedDuplicates =
        parsed.entries.where((e) => !e.selected && e.isDuplicate).length;
    final selectedSubs =
        parsed.detectedSubscriptions.where((s) => s.selected).toList();

    final subscriptionIdsByMerchant = <String, int>{};

    var insertedCount = 0;
    var linkedCount = 0;
    final linkedRecords = <({int txId, BankStatementEntry entry, bool hadReceipt, String merchant, DateTime date})>[];

    await _isar.writeTxn(() async {
      // 1. Upsert detected monthly/recurring subscriptions first so transactions link cleanly.
      for (final sub in selectedSubs) {
        final existingSub = await _isar.subscriptionModels
            .filter()
            .serviceNameEqualTo(sub.serviceName, caseSensitive: false)
            .findFirst();

        final model = existingSub ??
            SubscriptionModel(
              serviceName: sub.serviceName,
              amount: sub.chargeAmount,
              nextRenewalDate: sub.nextRenewalDate,
              firstSeenDate: sub.lastChargedDate,
              createdAt: DateTime.now(),
            );

        model.amount = sub.chargeAmount;
        model.frequency = sub.frequency;
        model.lifecycleState = SubscriptionLifecycleState.active;
        model.lastChargedDate = sub.lastChargedDate;
        model.nextRenewalDate = sub.nextRenewalDate;
        model.chargeCount =
            existingSub != null ? existingSub.chargeCount + sub.occurrences : sub.occurrences;
        model.categoryId ??= sub.categoryId;
        model.currency = sub.currency;
        model.detectionSource = sub.detectionSource;
        model.userConfirmed = true;
        model.updatedAt = DateTime.now();

        final subId = await _isar.subscriptionModels.put(model);
        subscriptionIdsByMerchant[sub.serviceName.toLowerCase()] = subId;
      }

      // 2. Link matched statement rows to existing receipts, or insert new statement transactions.
      for (final entry in selectedEntries) {
        final subId =
            subscriptionIdsByMerchant[entry.merchantName.toLowerCase()];

        if (entry.matchedTransactionId != null &&
            entry.matchType == BankEntryMatchType.linksToReceipt) {
          final existing =
              await _isar.transactionModels.get(entry.matchedTransactionId!);
          if (existing != null) {
            if (entry.isSubscription || subId != null) {
              existing.isSubscription = true;
              existing.isRecurring = true;
              existing.subscriptionId ??= subId;
            }
            existing.userVerified = true;
            existing.categoryId ??= entry.categoryId;
            existing.updatedAt = DateTime.now();
            final linkNote =
                'Linked bank statement (${parsed.sourceName}: ${entry.rawDescription})';
            if (existing.notes == null || existing.notes!.trim().isEmpty) {
              existing.notes = linkNote;
            } else if (!existing.notes!.contains(parsed.sourceName)) {
              existing.notes = '${existing.notes}\n$linkNote';
            }
            await _isar.transactionModels.put(existing);
            linkedRecords.add((
              txId: existing.id,
              entry: entry,
              hadReceipt: existing.hasLineItems || existing.subtotalAmount != null,
              merchant: existing.merchantName,
              date: existing.date,
            ));
            linkedCount++;
            continue;
          }
        }

        final tx = TransactionModel()
          ..merchantName = entry.merchantName
          ..rawMerchantName = entry.rawDescription
          ..amount = entry.amount
          ..date = entry.date
          ..categoryId = entry.categoryId
          ..kind = entry.kind
          ..origin = TransactionOrigin.imported
          ..isSubscription = entry.isSubscription || subId != null
          ..isRecurring = entry.isSubscription || subId != null
          ..subscriptionId = subId
          ..extractionConfidence = ConfidenceLevel.high
          ..currency = entry.currency
          ..notes = 'Imported from ${parsed.sourceName}'
          ..userVerified = true
          ..createdAt = DateTime.now();

        final insertedId = await _isar.transactionModels.put(tx);
        linkedRecords.add((
          txId: insertedId,
          entry: entry,
          hadReceipt: false,
          merchant: entry.merchantName,
          date: entry.date,
        ));
        insertedCount++;
      }
    });

    for (final rec in linkedRecords) {
      await _reconciliationService.markBankStatementLinked(
        transactionId: rec.txId,
        statementSource: parsed.sourceName,
        rawDescriptor: rec.entry.rawDescription,
        postedDate: rec.entry.date,
        alsoHasReceipt: rec.hadReceipt,
        existingMerchant: rec.merchant,
        existingDate: rec.date,
      );
    }

    // Run intelligence detector so multi-month patterns & price changes stay up to date.
    await _subscriptionService.detectSubscriptions();

    return BankStatementImportCommitResult(
      importedTransactions: insertedCount,
      linkedTransactions: linkedCount,
      skippedDuplicates: skippedDuplicates,
      savedSubscriptions: selectedSubs.length,
      totalExpenditure: parsed.totalExpenditure,
      monthlySubscriptionTotal: parsed.totalMonthlySubscriptions,
    );
  }

  Future<BankStatementParseResult> _buildAnalysisResult(
    List<_StagedEntry> stagedEntries, {
    required String sourceName,
    required String sourceFormat,
    BankStatementMetadata? statementMetadata,
  }) async {
    if (stagedEntries.isEmpty) {
      return _emptyResult(
        sourceName: sourceName,
        sourceFormat: sourceFormat,
        warning:
            'No transaction rows with a date and amount could be recognized in $sourceName.',
        statementMetadata: statementMetadata,
      );
    }

    await _merchantService.initializeDefaultRules();
    await _categorizationService.initializeDefaultCategories();

    final categories = await _isar.categoryModels.where().findAll();
    final catNamesById = {for (final c in categories) c.id: c.name};
    final catIdsByName = {
      for (final c in categories) c.name.toLowerCase(): c.id,
    };

    final existingTx = await _isar.transactionModels.where().findAll();
    final existingKeys = existingTx.map(_txFingerprint).toSet();
    final existingLinks = _reconciliationService.getAllLinksByTxId();
    final claimedTxIds = <int>{};

    final entries = <BankStatementEntry>[];
    for (final s in stagedEntries) {
      final cleanedDesc = _cleanBankDescriptor(s.rawDescription);
      var merchant = await _merchantService.normalizeMerchantName(cleanedDesc);
      if (merchant.trim().isEmpty) {
        merchant = s.rawDescription;
      }

      int? catId;
      if (s.categoryHint != null && s.categoryHint!.isNotEmpty) {
        catId = catIdsByName[s.categoryHint!.toLowerCase()];
        catId ??= await _categorizationService.categorizeMerchant(s.categoryHint!);
      }
      catId ??= await _categorizationService.categorizeMerchant(merchant);
      catId ??= await _categorizationService.categorizeMerchant(s.rawDescription);

      final catName = catId != null ? (catNamesById[catId] ?? 'Other') : 'Other';
      final key = _makeFingerprint(s.date, s.amount, merchant);
      final exactDup = existingKeys.contains(key);

      final match = _reconciliationService.findMatchForStatementRow(
        existingTransactions: existingTx,
        linksByTxId: existingLinks,
        alreadyClaimedTxIds: claimedTxIds,
        date: s.date,
        amount: s.amount,
        merchantName: merchant,
        rawDescription: s.rawDescription,
        kind: s.kind,
      );

      var isDup = false;
      var matchType = BankEntryMatchType.none;
      int? matchedTxId;
      String? matchReason;

      if (match != null) {
        if (match.kind == TransactionMatchKind.itemizedReceipt ||
            match.kind == TransactionMatchKind.generalMatch) {
          claimedTxIds.add(match.transaction.id);
          matchedTxId = match.transaction.id;
          matchType = BankEntryMatchType.linksToReceipt;
          matchReason = match.reason;
        } else if (match.kind == TransactionMatchKind.sameStatementRow) {
          isDup = true;
          matchType = BankEntryMatchType.duplicateStatementRow;
          matchReason = match.reason;
        }
      } else if (exactDup) {
        isDup = true;
        matchType = BankEntryMatchType.duplicateStatementRow;
        matchReason = 'Already imported';
      }

      entries.add(BankStatementEntry(
        date: s.date,
        rawDescription: s.rawDescription,
        merchantName: merchant,
        amount: s.amount,
        kind: s.kind,
        categoryId: catId,
        categoryName: catName,
        currency: s.currency,
        isDuplicate: isDup,
        matchedTransactionId: matchedTxId,
        matchType: matchType,
        matchReason: matchReason,
        selected: !isDup,
      ));
    }

    // Sort newest first
    entries.sort((a, b) => b.date.compareTo(a.date));

    return _finalizeResult(
      entries: entries,
      existingTransactions: existingTx,
      categoryNamesById: catNamesById,
      sourceName: sourceName,
      sourceFormat: sourceFormat,
      warnings: const [],
      statementMetadata: statementMetadata,
    );
  }

  BankStatementParseResult _finalizeResult({
    required List<BankStatementEntry> entries,
    required List<TransactionModel> existingTransactions,
    required Map<int, String> categoryNamesById,
    required String sourceName,
    required String sourceFormat,
    required List<String> warnings,
    BankStatementMetadata? statementMetadata,
  }) {
    // Reset flags before recomputation
    for (final e in entries) {
      e.isSubscription = false;
      e.subscriptionFrequency = null;
    }

    final selectedEntries = entries.where((e) => e.selected).toList();
    final detectedSubs = _detectStatementSubscriptions(
      selectedEntries,
      existingTransactions,
      categoryNamesById,
    );

    final subLookup = {
      for (final s in detectedSubs) s.serviceName.toLowerCase(): s,
    };

    for (final e in entries) {
      if (e.kind == TransactionKind.expense) {
        final match = subLookup[e.merchantName.toLowerCase()];
        if (match != null) {
          e.isSubscription = true;
          e.subscriptionFrequency = match.frequency;
        }
      }
    }

    // Aggregate per-month expenditure, income, subscription spend & categories
    final monthBuckets = <DateTime, List<BankStatementEntry>>{};
    for (final e in selectedEntries) {
      final bucket = DateTime(e.date.year, e.date.month, 1);
      monthBuckets.putIfAbsent(bucket, () => []).add(e);
    }

    final sortedMonths = monthBuckets.keys.toList()..sort((a, b) => b.compareTo(a));
    final monthlySummaries = <MonthlyExpenditureSummary>[];

    var totalExpenditure = 0.0;
    var totalIncome = 0.0;

    for (final m in sortedMonths) {
      final list = monthBuckets[m]!;
      var exp = 0.0;
      var inc = 0.0;
      var subExp = 0.0;
      final cats = <String, double>{};

      for (final item in list) {
        if (item.kind == TransactionKind.expense) {
          exp += item.amount;
          if (item.isSubscription) {
            subExp += item.amount;
          }
          cats[item.categoryName] = (cats[item.categoryName] ?? 0) + item.amount;
        } else {
          inc += item.amount;
        }
      }

      totalExpenditure += exp;
      totalIncome += inc;

      monthlySummaries.add(MonthlyExpenditureSummary(
        month: m,
        expenditure: exp,
        income: inc,
        subscriptionExpenditure: subExp,
        transactionCount: list.length,
        categoryBreakdown: cats,
      ));
    }

    final totalMonthlySubscriptions = detectedSubs
        .where((s) => s.selected)
        .fold<double>(0.0, (sum, s) => sum + s.monthlyEquivalent);

    final dupCount = entries.where((e) => e.isDuplicate).length;

    return BankStatementParseResult(
      sourceName: sourceName,
      sourceFormat: sourceFormat,
      entries: entries,
      detectedSubscriptions: detectedSubs,
      monthlySummaries: monthlySummaries,
      totalExpenditure: totalExpenditure,
      totalIncome: totalIncome,
      totalMonthlySubscriptions: totalMonthlySubscriptions,
      duplicateCount: dupCount,
      warnings: warnings,
      statementMetadata: statementMetadata,
    );
  }

  List<DetectedStatementSubscription> _detectStatementSubscriptions(
    List<BankStatementEntry> selectedEntries,
    List<TransactionModel> existingTransactions,
    Map<int, String> categoryNamesById,
  ) {
    final groupedExpenses = <String, List<_SubChargePoint>>{};

    for (final e in selectedEntries) {
      if (e.kind != TransactionKind.expense) continue;
      final key = e.merchantName.toLowerCase();
      groupedExpenses.putIfAbsent(key, () => []).add(_SubChargePoint(
            merchantName: e.merchantName,
            rawDescription: e.rawDescription,
            date: e.date,
            amount: e.amount,
            categoryId: e.categoryId,
            categoryName: e.categoryName,
            currency: e.currency,
            fromStatement: true,
          ));
    }

    // Include historical Isar expenses for merchants appearing in this statement so cross-month
    // imports automatically reveal recurring subscriptions.
    for (final t in existingTransactions) {
      if (t.kind != TransactionKind.expense) continue;
      final key = t.merchantName.toLowerCase();
      if (!groupedExpenses.containsKey(key)) continue;

      final alreadyPresent = groupedExpenses[key]!.any((p) =>
          p.date.year == t.date.year &&
          p.date.month == t.date.month &&
          p.date.day == t.date.day &&
          (p.amount - t.amount).abs() < 0.01);
      if (!alreadyPresent) {
        groupedExpenses[key]!.add(_SubChargePoint(
              merchantName: t.merchantName,
              rawDescription: t.rawMerchantName ?? t.merchantName,
              date: t.date,
              amount: t.amount,
              categoryId: t.categoryId,
              categoryName: t.categoryId != null
                  ? (categoryNamesById[t.categoryId!] ?? 'Other')
                  : 'Other',
              currency: t.currency,
              fromStatement: false,
            ));
      }
    }

    final results = <DetectedStatementSubscription>[];
    for (final group in groupedExpenses.values) {
      group.sort((a, b) => a.date.compareTo(b.date));
      final latest = group.last;

      SubscriptionFrequency? detectedFreq;
      SubscriptionDetectionSource? source;

      if (group.length >= 2) {
        final gaps = <int>[];
        for (var i = 1; i < group.length; i++) {
          final gap = group[i].date.difference(group[i - 1].date).inDays;
          if (gap > 0) gaps.add(gap);
        }
        if (gaps.isNotEmpty) {
          final avgGap = gaps.reduce((a, b) => a + b) / gaps.length;
          final freq = _inferSubscriptionFrequency(avgGap);
          if (freq != SubscriptionFrequency.unknown) {
            detectedFreq = freq;
            source = SubscriptionDetectionSource.pattern;
          }
        }
      }

      if (detectedFreq == null && _isKnownSubscriptionMerchant(latest)) {
        detectedFreq = SubscriptionFrequency.monthly;
        source = SubscriptionDetectionSource.keyword;
      }

      if (detectedFreq == null || source == null) continue;

      final monthlyEq = _toMonthlyAmount(latest.amount, detectedFreq);
      final renewalDays = _frequencyToDays(detectedFreq);
      final statementOccurrences =
          group.where((g) => g.fromStatement).length;

      results.add(DetectedStatementSubscription(
        serviceName: latest.merchantName,
        chargeAmount: latest.amount,
        monthlyEquivalent: monthlyEq,
        frequency: detectedFreq,
        occurrences: statementOccurrences > 0 ? statementOccurrences : group.length,
        lastChargedDate: latest.date,
        nextRenewalDate: latest.date.add(Duration(days: renewalDays)),
        categoryId: latest.categoryId,
        categoryName: latest.categoryName,
        currency: latest.currency,
        detectionSource: source,
      ));
    }

    results.sort((a, b) => b.monthlyEquivalent.compareTo(a.monthlyEquivalent));
    return results;
  }

  bool _isKnownSubscriptionMerchant(_SubChargePoint charge) {
    final lowerName = charge.merchantName.toLowerCase();
    final lowerRaw = charge.rawDescription.toLowerCase();
    if (_knownSubscriptionKeywords.any(
        (kw) => lowerName.contains(kw) || lowerRaw.contains(kw))) {
      return true;
    }
    return lowerRaw.contains('subscription') ||
        lowerRaw.contains('subscr') ||
        lowerRaw.contains('recurring') ||
        lowerRaw.contains('membership');
  }

  SubscriptionFrequency _inferSubscriptionFrequency(double avgDays) {
    if (avgDays >= 6 && avgDays <= 9) return SubscriptionFrequency.weekly;
    if (avgDays >= 12 && avgDays <= 16) return SubscriptionFrequency.biweekly;
    if (avgDays >= 25 && avgDays <= 35) return SubscriptionFrequency.monthly;
    if (avgDays >= 85 && avgDays <= 96) return SubscriptionFrequency.quarterly;
    if (avgDays >= 175 && avgDays <= 190) {
      return SubscriptionFrequency.semiannual;
    }
    if (avgDays >= 355 && avgDays <= 375) return SubscriptionFrequency.yearly;
    return SubscriptionFrequency.unknown;
  }

  double _toMonthlyAmount(double amount, SubscriptionFrequency frequency) =>
      SubscriptionIntelligenceService.convertToMonthly(amount, frequency);

  int _frequencyToDays(SubscriptionFrequency frequency) {
    switch (frequency) {
      case SubscriptionFrequency.weekly:
        return 7;
      case SubscriptionFrequency.biweekly:
        return 14;
      case SubscriptionFrequency.monthly:
        return 30;
      case SubscriptionFrequency.quarterly:
        return 90;
      case SubscriptionFrequency.semiannual:
        return 182;
      case SubscriptionFrequency.yearly:
        return 365;
      case SubscriptionFrequency.unknown:
        return 30;
    }
  }

  String _cleanBankDescriptor(String raw) {
    var s = raw.trim();
    // Strip common POS/ACH/card bank statement prefixes and trailing transaction codes
    s = s.replaceAll(
      RegExp(
        r'^(?:POS\s+(?:DEBIT|PURCHASE)\s+|DEBIT\s+CARD\s+PURCHASE\s+|CHECKCARD\s+\d+\s+|ACH\s+(?:DEBIT|CREDIT)\s+|RECURRING\s+PAYMENT\s+)',
        caseSensitive: false,
      ),
      '',
    );
    s = s.replaceAll(RegExp(r'\s+#\d+.*$'), '');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  Future<String> _extractTextFromPdf(String pdfPath) async {
    final pagePaths = await _pdfChannel.invokeListMethod<String>(
      'renderPdfPages',
      {'path': pdfPath, 'maxPages': 10},
    );

    if (pagePaths == null || pagePaths.isEmpty) {
      throw StateError('No pages found in PDF statement.');
    }

    final recognizer = TextRecognizer();
    final buffer = StringBuffer();
    try {
      for (final imgPath in pagePaths) {
        final recognized =
            await recognizer.processImage(InputImage.fromFilePath(imgPath));
        final tableText = _reconstructTableText(recognized);
        if (tableText.trim().isNotEmpty) {
          buffer.writeln(tableText);
        }
        try {
          await File(imgPath).delete();
        } catch (_) {}
      }
    } finally {
      await recognizer.close();
    }
    return buffer.toString();
  }

  /// Rebuild visually separated table columns into single horizontal text rows using line bounding boxes.
  String _reconstructTableText(RecognizedText recognized) =>
      OcrLayoutHelper.reconstructRows(recognized);

  String _decodeText(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return latin1.decode(bytes);
    }
  }

  bool _looksDelimited(String text) {
    final sample = text.split('\n').take(5).join('\n');
    final commas = ','.allMatches(sample).length;
    final semis = ';'.allMatches(sample).length;
    final tabs = '\t'.allMatches(sample).length;
    return commas >= 2 || semis >= 2 || tabs >= 2;
  }

  String _detectDelimiter(List<String> lines) {
    final sample = lines.take(5).join('\n');
    final counts = {
      ',': ','.allMatches(sample).length,
      ';': ';'.allMatches(sample).length,
      '\t': '\t'.allMatches(sample).length,
    };
    final best = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
    return best.value > 0 ? best.key : ',';
  }

  _CsvHeaderMatch? _locateHeaderRow(List<List<dynamic>> rows) {
    final maxScan = rows.length < 15 ? rows.length : 15;
    for (var i = 0; i < maxScan; i++) {
      final row = rows[i].map((e) => e.toString().trim().toLowerCase()).toList();
      if (row.length < 2) continue;

      int? dateIdx;
      int? descIdx;
      int? merchantIdx;
      int? amountIdx;
      int? debitIdx;
      int? creditIdx;
      int? typeIdx;
      int? categoryIdx;
      int? currencyIdx;

      for (var c = 0; c < row.length; c++) {
        final h = row[c];
        if (dateIdx == null &&
            (h == 'date' ||
                h.contains('transaction date') ||
                h.contains('post date') ||
                h.contains('posting date') ||
                h.contains('trans date') ||
                h.contains('booking date'))) {
          dateIdx = c;
        } else if (merchantIdx == null &&
            (h == 'merchant' || h == 'merchant name' || h == 'payee')) {
          merchantIdx = c;
        } else if (descIdx == null &&
            (h == 'description' ||
                h == 'name' ||
                h == 'details' ||
                h == 'memo' ||
                h == 'narrative' ||
                h.contains('description'))) {
          descIdx = c;
        } else if (debitIdx == null &&
            (h == 'debit' ||
                h == 'withdrawal' ||
                h == 'outflow' ||
                h.contains('debit'))) {
          debitIdx = c;
        } else if (creditIdx == null &&
            (h == 'credit' ||
                h == 'deposit' ||
                h == 'inflow' ||
                h.contains('credit'))) {
          creditIdx = c;
        } else if (amountIdx == null &&
            (h == 'amount' ||
                h == 'value' ||
                h == 'total' ||
                h.contains('amount'))) {
          amountIdx = c;
        } else if (typeIdx == null && (h == 'type' || h == 'transaction type')) {
          typeIdx = c;
        } else if (categoryIdx == null && h == 'category') {
          categoryIdx = c;
        } else if (currencyIdx == null && h == 'currency') {
          currencyIdx = c;
        }
      }

      if (dateIdx != null &&
          (descIdx != null || merchantIdx != null) &&
          (amountIdx != null || debitIdx != null || creditIdx != null)) {
        return _CsvHeaderMatch(
          rowIndex: i,
          columns: _CsvColumnMap(
            dateIdx: dateIdx,
            descIdx: descIdx,
            merchantIdx: merchantIdx,
            amountIdx: amountIdx,
            debitIdx: debitIdx,
            creditIdx: creditIdx,
            typeIdx: typeIdx,
            categoryIdx: categoryIdx,
            currencyIdx: currencyIdx,
          ),
        );
      }
    }
    return null;
  }

  String _pickDescription(List<dynamic> row, _CsvColumnMap colMap) {
    final merchant = _cell(row, colMap.merchantIdx);
    if (merchant.isNotEmpty) return merchant;
    return _cell(row, colMap.descIdx);
  }

  String _cell(List<dynamic> row, int? idx) {
    if (idx == null || idx < 0 || idx >= row.length) return '';
    return row[idx].toString().trim();
  }

  double? _parseSignedBankAmount(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    var isNegative = false;
    var clean = trimmed;

    if (clean.startsWith('(') && clean.endsWith(')')) {
      isNegative = true;
      clean = clean.substring(1, clean.length - 1).trim();
    }
    if (clean.startsWith('-')) {
      isNegative = true;
      clean = clean.substring(1).trim();
    } else if (clean.startsWith('+')) {
      clean = clean.substring(1).trim();
    }

    clean = clean.replaceAll(RegExp(r'\s*(CR|DR)\s*$', caseSensitive: false), '');
    final parsed = ReceiptExtractionService.parseFlexibleAmount(clean);
    if (parsed == 0 && !RegExp(r'\d').hasMatch(clean)) return null;
    return isNegative ? -parsed : parsed;
  }

  String _txFingerprint(TransactionModel t) =>
      _makeFingerprint(t.date, t.amount, t.merchantName);

  String _makeFingerprint(DateTime date, double amount, String merchant) {
    final day =
        '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    return '$day|${amount.toStringAsFixed(2)}|${merchant.trim().toLowerCase()}';
  }

  BankStatementParseResult _emptyResult({
    required String sourceName,
    required String sourceFormat,
    required String warning,
    BankStatementMetadata? statementMetadata,
  }) {
    return BankStatementParseResult(
      sourceName: sourceName,
      sourceFormat: sourceFormat,
      entries: const [],
      detectedSubscriptions: const [],
      monthlySummaries: const [],
      totalExpenditure: 0.0,
      totalIncome: 0.0,
      totalMonthlySubscriptions: 0.0,
      duplicateCount: 0,
      warnings: [warning],
      statementMetadata: statementMetadata,
    );
  }

  BankStatementMetadata? _extractStatementMetadata(
    String text,
    String sourceName,
  ) {
    final lines = text
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    double? endingBalance;
    double? aprPercent;
    double? minPayment;
    double? creditLimit;
    String? accountLabel;

    final balRegex = RegExp(
      r'(?:ending|closing|new|current|statement|available)\s+balance\s*[:\-]?\s*([(\-+]?\s*[\$€£]?\s*(?:\d{1,3}(?:,\d{3})+|\d+)(?:[.,]\d{2})?\)?)',
      caseSensitive: false,
    );
    final aprRegex = RegExp(
      r'(?:purchase\s+apr|variable\s+apr|annual\s+percentage\s+rate|apr|interest\s+rate)\b[^\d\n]{0,24}(\d{1,2}(?:\.\d{1,2})?)\s*%',
      caseSensitive: false,
    );
    final minPayRegex = RegExp(
      r'(?:minimum\s+(?:payment|amount)\s*(?:due)?|min\.?\s*pay(?:ment)?)\s*[:\-]?\s*[\$€£]?\s*((?:\d{1,3}(?:,\d{3})+|\d+)(?:[.,]\d{2})?)',
      caseSensitive: false,
    );
    final limitRegex = RegExp(
      r'(?:credit\s+limit|total\s+credit\s+line)\s*[:\-]?\s*[\$€£]?\s*((?:\d{1,3}(?:,\d{3})+|\d+)(?:[.,]\d{2})?)',
      caseSensitive: false,
    );
    final acctSummaryRegex = RegExp(
      r'(?:account\s+(?:summary|name|number)|card)\s*[:\-]?\s*([A-Za-z0-9 *\-_/]{3,40})',
      caseSensitive: false,
    );

    for (final line in lines) {
      if (endingBalance == null) {
        final bm = balRegex.firstMatch(line);
        if (bm != null) {
          final parsed = _parseSignedBankAmount(bm.group(1)!);
          if (parsed != null) endingBalance = parsed.abs();
        }
      }
      if (aprPercent == null) {
        final am = aprRegex.firstMatch(line);
        if (am != null) {
          final val = double.tryParse(am.group(1)!);
          if (val != null && val >= 0 && val <= 99.99) {
            aprPercent = val;
          }
        }
      }
      if (minPayment == null) {
        final mm = minPayRegex.firstMatch(line);
        if (mm != null) {
          final parsed = ReceiptExtractionService.parseFlexibleAmount(mm.group(1)!);
          if (parsed > 0) minPayment = parsed;
        }
      }
      if (creditLimit == null) {
        final lm = limitRegex.firstMatch(line);
        if (lm != null) {
          final parsed = ReceiptExtractionService.parseFlexibleAmount(lm.group(1)!);
          if (parsed > 0) creditLimit = parsed;
        }
      }
      if (accountLabel == null) {
        final acm = acctSummaryRegex.firstMatch(line);
        if (acm != null) {
          accountLabel = acm.group(1)!.trim();
        }
      }
    }

    final combinedHint = '${accountLabel ?? ''} $sourceName ${lines.take(8).join(' ')}'
        .toLowerCase();
    FinancialAccountType? suggestedType;
    if (aprPercent != null ||
        creditLimit != null ||
        minPayment != null ||
        combinedHint.contains('credit') ||
        combinedHint.contains('visa') ||
        combinedHint.contains('mastercard') ||
        combinedHint.contains('amex') ||
        combinedHint.contains('discover') ||
        combinedHint.contains('sapphire') ||
        combinedHint.contains('card')) {
      suggestedType = FinancialAccountType.creditCard;
    } else if (combinedHint.contains('savings')) {
      suggestedType = FinancialAccountType.savings;
    } else if (combinedHint.contains('checking') || endingBalance != null) {
      suggestedType = FinancialAccountType.checking;
    } else if (combinedHint.contains('loan')) {
      suggestedType = FinancialAccountType.personalLoan;
    }

    final meta = BankStatementMetadata(
      endingBalance: endingBalance,
      aprPercent: aprPercent,
      minimumPayment: minPayment,
      creditLimit: creditLimit,
      accountLabel: accountLabel,
      suggestedAccountType: suggestedType,
    );
    return meta.hasAnyData ? meta : null;
  }
}

class _CsvColumnMap {
  final int dateIdx;
  final int? descIdx;
  final int? merchantIdx;
  final int? amountIdx;
  final int? debitIdx;
  final int? creditIdx;
  final int? typeIdx;
  final int? categoryIdx;
  final int? currencyIdx;

  const _CsvColumnMap({
    required this.dateIdx,
    this.descIdx,
    this.merchantIdx,
    this.amountIdx,
    this.debitIdx,
    this.creditIdx,
    this.typeIdx,
    this.categoryIdx,
    this.currencyIdx,
  });
}

class _CsvHeaderMatch {
  final int rowIndex;
  final _CsvColumnMap columns;

  const _CsvHeaderMatch({required this.rowIndex, required this.columns});
}

class _CsvRowCandidate {
  final DateTime date;
  final String description;
  final double signedAmount;
  final TransactionKind? explicitKind;
  final String currency;
  final String? categoryHint;

  const _CsvRowCandidate({
    required this.date,
    required this.description,
    required this.signedAmount,
    this.explicitKind,
    required this.currency,
    this.categoryHint,
  });
}

class _StagedEntry {
  final DateTime date;
  final String rawDescription;
  final double amount;
  final TransactionKind kind;
  final String currency;
  final String? categoryHint;

  const _StagedEntry({
    required this.date,
    required this.rawDescription,
    required this.amount,
    required this.kind,
    required this.currency,
    this.categoryHint,
  });
}

class _SubChargePoint {
  final String merchantName;
  final String rawDescription;
  final DateTime date;
  final double amount;
  final int? categoryId;
  final String categoryName;
  final String currency;
  final bool fromStatement;

  const _SubChargePoint({
    required this.merchantName,
    required this.rawDescription,
    required this.date,
    required this.amount,
    this.categoryId,
    required this.categoryName,
    required this.currency,
    required this.fromStatement,
  });
}

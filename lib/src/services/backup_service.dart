import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:cryptography/cryptography.dart';
import 'package:isar/isar.dart';
import 'package:pennypilot/src/data/database/app_database.dart';
import 'package:pennypilot/src/data/models/budget_model.dart';
import 'package:pennypilot/src/data/models/email_sender_preference_model.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/data/models/extraction_metadata_model.dart';
import 'package:pennypilot/src/data/models/subscription_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/services/accounts_debt_service.dart';
import 'package:pennypilot/src/services/barcode_product_service.dart';
import 'package:pennypilot/src/services/transaction_reconciliation_service.dart';
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';
import 'package:csv/csv.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class BackupRestoreResult {
  final int transactionsRestored;
  final int lineItemsRestored;
  final int subscriptionsRestored;
  final int budgetsRestored;
  final int accountsRestored;
  final int incomeEntriesRestored;

  const BackupRestoreResult({
    required this.transactionsRestored,
    required this.lineItemsRestored,
    required this.subscriptionsRestored,
    required this.budgetsRestored,
    required this.accountsRestored,
    this.incomeEntriesRestored = 0,
  });
}

class BackupService {
  final AppDatabase? _db;
  final Isar _isar;
  final BarcodeProductService? _barcodeService;
  final TransactionReconciliationService? _reconciliationService;
  final SharedPreferences? _prefs;
  final AccountsDebtService? _accountsDebtService;
  final _logger = Logger('BackupService');

  BackupService(
    this._db,
    this._isar, [
    this._barcodeService,
    this._reconciliationService,
    this._prefs,
    this._accountsDebtService,
  ]);

  Future<void> exportToCsv() async {
    try {
      final transactions = await _isar.transactionModels.where().findAll();
      final allLineItems = await _isar.receiptLineItemModels.where().findAll();
      final itemsByTx = <int, List<ReceiptLineItemModel>>{};
      for (final li in allLineItems) {
        if (li.type == LineItemType.item) {
          itemsByTx.putIfAbsent(li.transactionId, () => []).add(li);
        }
      }

      final List<List<dynamic>> rows = [
        [
          'Date',
          'Merchant',
          'Amount',
          'Currency',
          'Category ID',
          'Is Subscription',
          'Itemized Receipt Items',
        ]
      ];

      for (final t in transactions) {
        final lineSummary = (itemsByTx[t.id] ?? const [])
            .map((li) {
              final bc = _barcodeService?.getLineItemMetadata(li.id)?.barcode;
              final upcTag = bc != null ? ' [UPC $bc]' : '';
              return '${li.description} (\$${li.amount.toStringAsFixed(2)})$upcTag';
            })
            .join('; ');
        rows.add([
          t.date.toIso8601String(),
          t.merchantName,
          t.amount,
          t.currency,
          t.categoryId ?? '',
          t.isSubscription ? 'Yes' : 'No',
          lineSummary,
        ]);
      }

      final csvData = const ListToCsvConverter().convert(rows);
      final tempDir = await getTemporaryDirectory();
      final csvFile = File('${tempDir.path}/pennypilot_transactions.csv');
      await csvFile.writeAsString(csvData);

      await Share.shareXFiles([XFile(csvFile.path)],
          text: 'PennyPilot Transactions CSV');
    } catch (e) {
      _logger.severe('CSV Export failed', e);
      rethrow;
    }
  }

  /// Exports transactions, itemized line items, subscriptions, budgets,
  /// learned barcode catalog, reconciliation links, and financial accounts as portable JSON.
  Future<File> exportFullBackupJson({
    bool share = true,
    Directory? outputDir,
  }) async {
    final transactions = await _isar.transactionModels.where().findAll();
    final lineItems = await _isar.receiptLineItemModels.where().findAll();
    final subs = await _isar.subscriptionModels.where().findAll();
    final budgets = await _isar.budgetModels.where().findAll();
    final splits = await _isar.spendingSplitModels.where().findAll();

    final itemsByTx = <int, List<Map<String, dynamic>>>{};
    for (final li in lineItems) {
      final meta = _barcodeService?.getLineItemMetadata(li.id);
      itemsByTx.putIfAbsent(li.transactionId, () => []).add({
        'id': li.id,
        'description': li.description,
        'amount': li.amount,
        'type': li.type.name,
        'order': li.order,
        if (meta != null) 'metadata': meta.toJson(),
      });
    }

    final payload = {
      'exportedAt': DateTime.now().toIso8601String(),
      'version': 4,
      'transactions': transactions.map((t) {
        final link = _reconciliationService?.getLink(t.id);
        return {
          'id': t.id,
          'merchantName': t.merchantName,
          'rawMerchantName': t.rawMerchantName,
          'amount': t.amount,
          'subtotalAmount': t.subtotalAmount,
          'taxAmount': t.taxAmount,
          'discountAmount': t.discountAmount,
          'tipAmount': t.tipAmount,
          'date': t.date.toIso8601String(),
          'currency': t.currency,
          'kind': t.kind.name,
          'origin': t.origin.name,
          'categoryId': t.categoryId,
          'category': t.category,
          'accountId': t.accountId,
          'toAccountId': t.toAccountId,
          'isSubscription': t.isSubscription,
          'isRecurring': t.isRecurring,
          'hasLineItems': t.hasLineItems,
          'hasSplits': t.hasSplits,
          'userVerified': t.userVerified,
          'notes': t.notes,
          'lineItems': itemsByTx[t.id] ?? const [],
          if (link != null) 'reconciliation': link.toJson(),
        };
      }).toList(),
      'subscriptions': subs
          .map((s) => {
                'serviceName': s.serviceName,
                'amount': s.amount,
                'frequency': s.frequency.name,
                'lifecycleState': s.lifecycleState.name,
                'nextRenewalDate': s.nextRenewalDate.toIso8601String(),
                'firstSeenDate': s.firstSeenDate.toIso8601String(),
                'currency': s.currency,
                if (s.notes != null) 'notes': s.notes,
              })
          .toList(),
      'budgets': budgets
          .map((b) => {
                'categoryId': b.categoryId,
                'limitAmount': b.limitAmount,
                'currency': b.currency,
                'period': b.period.name,
                'rollover': b.rollover,
                'carryOverAmount': b.carryOverAmount,
              })
          .toList(),
      'spendingSplits': splits
          .map((sp) => {
                'transactionId': sp.transactionId,
                'amount': sp.amount,
                'participant': sp.participant,
                'isReimbursed': sp.isReimbursed,
                if (sp.notes != null) 'notes': sp.notes,
                'createdAt': sp.createdAt.toIso8601String(),
              })
          .toList(),
      if (_accountsDebtService != null)
        'financialAccounts': _accountsDebtService.exportJsonList(),
      if (_accountsDebtService != null)
        'financialIncomeGains': _accountsDebtService.exportIncomeJsonList(),
      if (_accountsDebtService != null)
        'financialSavingsGoals':
            _accountsDebtService.exportSavingsGoalsJsonList(),
      if (_accountsDebtService != null)
        'monthlyLivingExpenses': _accountsDebtService.monthlyLivingExpenses,
      if (_prefs != null)
        'learnedBarcodeCatalog': _prefs.getString('barcode_product_catalog_v1'),
      if (_prefs != null)
        'receiptAliases': _prefs.getString('receipt_item_aliases_v1'),
    };

    final tempDir = outputDir ?? await getTemporaryDirectory();
    final jsonFile = File('${tempDir.path}/pennypilot_full_backup.json');
    await jsonFile
        .writeAsString(const JsonEncoder.withIndent('  ').convert(payload));

    if (share) {
      await Share.shareXFiles([XFile(jsonFile.path)],
          text: 'PennyPilot Full Backup JSON');
    }
    return jsonFile;
  }

  /// Checks whether [raw] is a passphrase-encrypted PennyPilot backup envelope.
  static bool isEncryptedBackupContent(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map &&
          decoded['format'] == 'pennypilot-encrypted-v1';
    } catch (_) {
      return false;
    }
  }

  /// Exports a passphrase-encrypted AES-256-GCM backup file.
  Future<File> exportEncryptedBackupJson({
    required String passphrase,
    bool share = true,
    Directory? outputDir,
  }) async {
    final cleanPass = passphrase.trim();
    if (cleanPass.length < 4) {
      throw ArgumentError('Passphrase must be at least 4 characters.');
    }
    final tempDir = outputDir ?? await getTemporaryDirectory();
    final plainFile = await exportFullBackupJson(
      share: false,
      outputDir: tempDir,
    );
    final plainText = await plainFile.readAsString();

    final rng = math.Random.secure();
    final salt = List<int>.generate(16, (_) => rng.nextInt(256));
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 100000,
      bits: 256,
    );
    final key = await pbkdf2.deriveKeyFromPassword(
      password: cleanPass,
      nonce: salt,
    );
    final aesGcm = AesGcm.with256bits();
    final secretBox = await aesGcm.encrypt(
      utf8.encode(plainText),
      secretKey: key,
    );

    final envelope = {
      'format': 'pennypilot-encrypted-v1',
      'kdf': 'pbkdf2-sha256',
      'iterations': 100000,
      'salt': base64Encode(salt),
      'nonce': base64Encode(secretBox.nonce),
      'mac': base64Encode(secretBox.mac.bytes),
      'ciphertext': base64Encode(secretBox.cipherText),
      'exportedAt': DateTime.now().toIso8601String(),
    };

    final outFile = File('${tempDir.path}/pennypilot_encrypted_backup.json');
    await outFile.writeAsString(jsonEncode(envelope));
    if (await plainFile.exists()) {
      try {
        await plainFile.delete();
      } catch (_) {}
    }

    if (share) {
      await Share.shareXFiles(
        [XFile(outFile.path)],
        text: 'PennyPilot Encrypted Backup',
      );
    }
    return outFile;
  }

  /// Restores a portable JSON backup (plain v2/v3/v4 or encrypted v1) into
  /// local Isar & SharedPreferences.
  Future<BackupRestoreResult> restoreFullBackupJson(
    File file, {
    bool clearExisting = false,
    String? passphrase,
  }) async {
    final raw = await file.readAsString();
    var decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('Invalid PennyPilot JSON backup file.');
    }
    var payload = Map<String, dynamic>.from(decoded);
    if (payload['format'] == 'pennypilot-encrypted-v1') {
      final pass = passphrase?.trim() ?? '';
      if (pass.isEmpty) {
        throw const FormatException(
          'This backup is encrypted. Please enter the backup passphrase.',
        );
      }
      final salt = base64Decode(payload['salt']?.toString() ?? '');
      final nonce = base64Decode(payload['nonce']?.toString() ?? '');
      final macBytes = base64Decode(payload['mac']?.toString() ?? '');
      final cipherBytes = base64Decode(payload['ciphertext']?.toString() ?? '');
      final iterations = (payload['iterations'] as num?)?.toInt() ?? 100000;
      final pbkdf2 = Pbkdf2(
        macAlgorithm: Hmac.sha256(),
        iterations: iterations,
        bits: 256,
      );
      final key = await pbkdf2.deriveKeyFromPassword(
        password: pass,
        nonce: salt,
      );
      final aesGcm = AesGcm.with256bits();
      final clearBytes = await aesGcm.decrypt(
        SecretBox(cipherBytes, nonce: nonce, mac: Mac(macBytes)),
        secretKey: key,
      );
      final inner = jsonDecode(utf8.decode(clearBytes));
      if (inner is! Map) {
        throw const FormatException('Corrupt encrypted backup payload.');
      }
      payload = Map<String, dynamic>.from(inner);
    }

    if (clearExisting) {
      await nuclearWipe();
    }

    var txRestored = 0;
    var itemsRestored = 0;
    var subsRestored = 0;
    var budgetsRestored = 0;
    var accountsRestored = 0;

    final pendingLineMeta = <({int id, LineItemMetadata meta})>[];
    final pendingLinks = <({int txId, ReconciliationLink link})>[];
    final oldToNewTxId = <int, int>{};

    final rawTxs = (payload['transactions'] as List?) ?? const [];
    final rawSubs = (payload['subscriptions'] as List?) ?? const [];
    final rawBudgets = (payload['budgets'] as List?) ?? const [];
    final rawSplits = (payload['spendingSplits'] as List?) ?? const [];

    await _isar.writeTxn(() async {
      for (final rawTx in rawTxs) {
        if (rawTx is! Map) continue;
        final map = Map<String, dynamic>.from(rawTx);
        final rawItems = (map['lineItems'] as List?) ?? const [];

        final tx = TransactionModel()
          ..merchantName = map['merchantName']?.toString() ?? 'Unknown'
          ..rawMerchantName = map['rawMerchantName']?.toString()
          ..amount = (map['amount'] as num?)?.toDouble() ?? 0.0
          ..subtotalAmount = (map['subtotalAmount'] as num?)?.toDouble()
          ..taxAmount = (map['taxAmount'] as num?)?.toDouble()
          ..discountAmount = (map['discountAmount'] as num?)?.toDouble()
          ..tipAmount = (map['tipAmount'] as num?)?.toDouble()
          ..date = DateTime.tryParse(map['date']?.toString() ?? '') ??
              DateTime.now()
          ..currency = map['currency']?.toString() ?? 'USD'
          ..kind = _parseTransactionKind(map['kind']?.toString())
          ..origin = _parseTransactionOrigin(map['origin']?.toString())
          ..categoryId = (map['categoryId'] as num?)?.toInt()
          ..category = map['category']?.toString()
          ..accountId = map['accountId']?.toString()
          ..toAccountId = map['toAccountId']?.toString()
          ..isSubscription = map['isSubscription'] == true
          ..isRecurring = map['isRecurring'] == true
          ..hasLineItems =
              map['hasLineItems'] == true || rawItems.isNotEmpty
          ..hasSplits = map['hasSplits'] == true
          ..userVerified = map['userVerified'] == true
          ..notes = map['notes']?.toString()
          ..createdAt = DateTime.now();

        final txId = await _isar.transactionModels.put(tx);
        final oldId = (map['id'] as num?)?.toInt();
        if (oldId != null) oldToNewTxId[oldId] = txId;
        txRestored++;

        for (var i = 0; i < rawItems.length; i++) {
          final rawLi = rawItems[i];
          if (rawLi is! Map) continue;
          final liMap = Map<String, dynamic>.from(rawLi);
          final li = ReceiptLineItemModel()
            ..transactionId = txId
            ..description = liMap['description']?.toString() ?? 'Item'
            ..amount = (liMap['amount'] as num?)?.toDouble() ?? 0.0
            ..type = _parseLineItemType(liMap['type']?.toString())
            ..order = (liMap['order'] as num?)?.toInt() ?? i
            ..createdAt = DateTime.now();
          final liId = await _isar.receiptLineItemModels.put(li);
          itemsRestored++;

          if (liMap['metadata'] is Map) {
            pendingLineMeta.add((
              id: liId,
              meta: LineItemMetadata.fromJson(
                  Map<String, dynamic>.from(liMap['metadata'] as Map)),
            ));
          }
        }

        if (map['reconciliation'] is Map) {
          final recJson =
              Map<String, dynamic>.from(map['reconciliation'] as Map);
          recJson['transactionId'] = txId;
          pendingLinks.add((
            txId: txId,
            link: ReconciliationLink.fromJson(recJson),
          ));
        }
      }

      for (final rawSub in rawSubs) {
        if (rawSub is! Map) continue;
        final sMap = Map<String, dynamic>.from(rawSub);
        final name = sMap['serviceName']?.toString().trim() ?? '';
        if (name.isEmpty) continue;
        final existing = await _isar.subscriptionModels
            .filter()
            .serviceNameEqualTo(name, caseSensitive: false)
            .findFirst();
        final model = existing ??
            SubscriptionModel(
              serviceName: name,
              amount: (sMap['amount'] as num?)?.toDouble() ?? 0.0,
              nextRenewalDate: DateTime.tryParse(
                      sMap['nextRenewalDate']?.toString() ?? '') ??
                  DateTime.now().add(const Duration(days: 30)),
              firstSeenDate:
                  DateTime.tryParse(sMap['firstSeenDate']?.toString() ?? '') ??
                      DateTime.now(),
              createdAt: DateTime.now(),
            );
        model.amount = (sMap['amount'] as num?)?.toDouble() ?? model.amount;
        model.frequency = _parseSubFreq(sMap['frequency']?.toString());
        model.lifecycleState =
            _parseSubState(sMap['lifecycleState']?.toString());
        model.currency = sMap['currency']?.toString() ?? model.currency;
        model.notes = sMap['notes']?.toString() ?? model.notes;
        await _isar.subscriptionModels.put(model);
        subsRestored++;
      }

      for (final rawBudget in rawBudgets) {
        if (rawBudget is! Map) continue;
        final bMap = Map<String, dynamic>.from(rawBudget);
        final catId = (bMap['categoryId'] as num?)?.toInt();
        final existing = await _isar.budgetModels
            .filter()
            .categoryIdEqualTo(catId)
            .findFirst();
        final model = existing ??
            (BudgetModel()
              ..categoryId = catId
              ..createdAt = DateTime.now());
        model.limitAmount = (bMap['limitAmount'] as num?)?.toDouble() ?? 0.0;
        model.currency = bMap['currency']?.toString() ?? model.currency;
        model.period = _parseBudgetPeriod(bMap['period']?.toString());
        model.rollover = bMap['rollover'] == true;
        model.carryOverAmount =
            (bMap['carryOverAmount'] as num?)?.toDouble() ?? 0.0;
        model.isActive = true;
        model.updatedAt = DateTime.now();
        await _isar.budgetModels.put(model);
        budgetsRestored++;
      }

      for (final rawSplit in rawSplits) {
        if (rawSplit is! Map) continue;
        final sMap = Map<String, dynamic>.from(rawSplit);
        final origTxId = (sMap['transactionId'] as num?)?.toInt();
        final newTxId = origTxId != null ? (oldToNewTxId[origTxId] ?? origTxId) : null;
        if (newTxId == null) continue;
        final split = SpendingSplitModel()
          ..transactionId = newTxId
          ..amount = (sMap['amount'] as num?)?.toDouble() ?? 0.0
          ..participant = sMap['participant']?.toString() ?? 'Shared'
          ..isReimbursed = sMap['isReimbursed'] == true
          ..notes = sMap['notes']?.toString()
          ..createdAt = DateTime.tryParse(sMap['createdAt']?.toString() ?? '') ??
              DateTime.now();
        await _isar.spendingSplitModels.put(split);
      }
    });

    for (final item in pendingLineMeta) {
      await _barcodeService?.saveLineItemMetadata(item.id, item.meta);
    }
    for (final rec in pendingLinks) {
      await _reconciliationService?.saveLink(rec.link);
    }

    if (_prefs != null) {
      final catalogRaw = payload['learnedBarcodeCatalog']?.toString();
      if (catalogRaw != null && catalogRaw.isNotEmpty) {
        await _prefs.setString('barcode_product_catalog_v1', catalogRaw);
      }
      final aliasesRaw = payload['receiptAliases']?.toString();
      if (aliasesRaw != null && aliasesRaw.isNotEmpty) {
        await _prefs.setString('receipt_item_aliases_v1', aliasesRaw);
      }
    }

    final rawAccounts = (payload['financialAccounts'] as List?) ?? const [];
    if (_accountsDebtService != null && rawAccounts.isNotEmpty) {
      accountsRestored = await _accountsDebtService.importFromJsonList(
        rawAccounts,
        replaceExisting: clearExisting,
      );
    }

    var incomeRestored = 0;
    final rawIncome = (payload['financialIncomeGains'] as List?) ?? const [];
    if (_accountsDebtService != null && rawIncome.isNotEmpty) {
      incomeRestored = await _accountsDebtService.importIncomeFromJsonList(
        rawIncome,
        replaceExisting: clearExisting,
      );
    }
    final savedExpenses = (payload['monthlyLivingExpenses'] as num?)?.toDouble();
    if (_accountsDebtService != null && savedExpenses != null) {
      await _accountsDebtService.setMonthlyLivingExpenses(savedExpenses);
    }

    final rawGoals = (payload['financialSavingsGoals'] as List?) ?? const [];
    if (_accountsDebtService != null && rawGoals.isNotEmpty) {
      await _accountsDebtService.importSavingsGoalsFromJsonList(
        rawGoals,
        replaceExisting: clearExisting,
      );
    }

    return BackupRestoreResult(
      transactionsRestored: txRestored,
      lineItemsRestored: itemsRestored,
      subscriptionsRestored: subsRestored,
      budgetsRestored: budgetsRestored,
      accountsRestored: accountsRestored,
      incomeEntriesRestored: incomeRestored,
    );
  }

  /// The "Nuclear Option": Delete all data
  Future<void> nuclearWipe() async {
    try {
      _logger.warning('EXECUTING NUCLEAR WIPE');

      await _isar.writeTxn(() async {
        await _isar.transactionModels.clear();
        await _isar.subscriptionModels.clear();
        await _isar.receiptLineItemModels.clear();
        await _isar.extractionMetadataModels.clear();
        await _isar.emailSenderPreferenceModels.clear();
        await _isar.budgetModels.clear();
        await _isar.spendingSplitModels.clear();
      });

      // Drift doesn't have a simple clearAll, so we delete from each table
      if (_db != null) {
        await _db.transaction(() async {
          await _db.delete(_db.transactions).go();
          await _db.delete(_db.subscriptions).go();
          await _db.delete(_db.categories).go();
          await _db.delete(_db.mappings).go();
          await _db.delete(_db.budgets).go();
          await _db.delete(_db.splits).go();
        });
      }

      await _barcodeService?.clearAll();
      await _reconciliationService?.clearAll();
      await _accountsDebtService?.clearAll();
      await _prefs?.remove('assistant_chat_history_v1');

      _logger.info('Nuclear wipe complete');
    } catch (e) {
      _logger.severe('Nuclear wipe failed', e);
      rethrow;
    }
  }

  TransactionKind _parseTransactionKind(String? raw) {
    return TransactionKind.values.firstWhere(
      (k) => k.name == raw,
      orElse: () => TransactionKind.expense,
    );
  }

  TransactionOrigin _parseTransactionOrigin(String? raw) {
    return TransactionOrigin.values.firstWhere(
      (o) => o.name == raw,
      orElse: () => TransactionOrigin.imported,
    );
  }

  LineItemType _parseLineItemType(String? raw) {
    return LineItemType.values.firstWhere(
      (t) => t.name == raw,
      orElse: () => LineItemType.item,
    );
  }

  SubscriptionFrequency _parseSubFreq(String? raw) {
    return SubscriptionFrequency.values.firstWhere(
      (f) => f.name == raw,
      orElse: () => SubscriptionFrequency.monthly,
    );
  }

  SubscriptionLifecycleState _parseSubState(String? raw) {
    return SubscriptionLifecycleState.values.firstWhere(
      (s) => s.name == raw,
      orElse: () => SubscriptionLifecycleState.active,
    );
  }

  BudgetPeriod _parseBudgetPeriod(String? raw) {
    return BudgetPeriod.values.firstWhere(
      (p) => p.name == raw,
      orElse: () => BudgetPeriod.monthly,
    );
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:isar/isar.dart';
import 'package:path/path.dart' as p;
import 'package:pennypilot/src/data/database/app_database.dart';
import 'package:pennypilot/src/data/models/budget_model.dart';
import 'package:pennypilot/src/data/models/category_model.dart';
import 'package:pennypilot/src/data/models/email_sender_preference_model.dart';
import 'package:pennypilot/src/data/models/merchant_normalization_rule_model.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/data/models/extraction_metadata_model.dart';
import 'package:pennypilot/src/data/models/subscription_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/services/accounts_debt_service.dart';
import 'package:pennypilot/src/services/barcode_product_service.dart';
import 'package:pennypilot/src/services/transaction_reconciliation_service.dart';
import 'package:pennypilot/src/services/wallet_tap_service.dart';
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';
import 'package:csv/csv.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class BackupPreview {
  final bool isEncrypted;
  final int version;
  final DateTime? exportedAt;
  final int transactionCount;
  final int receiptPhotoCount;
  final int subscriptionCount;
  final int budgetCount;
  final int accountCount;
  final int incomeEntryCount;
  final int savingsGoalCount;
  final int categoryCount;

  const BackupPreview({
    required this.isEncrypted,
    required this.version,
    this.exportedAt,
    required this.transactionCount,
    required this.receiptPhotoCount,
    required this.subscriptionCount,
    required this.budgetCount,
    required this.accountCount,
    required this.incomeEntryCount,
    required this.savingsGoalCount,
    required this.categoryCount,
  });

  String summaryLine() {
    final parts = <String>[
      '$transactionCount tx',
      if (receiptPhotoCount > 0) '$receiptPhotoCount receipt photo(s)',
      if (subscriptionCount > 0) '$subscriptionCount subs',
      if (accountCount > 0) '$accountCount account(s)',
      if (budgetCount > 0) '$budgetCount budget(s)',
    ];
    return parts.join(' • ');
  }
}

class BackupLastInfo {
  final DateTime exportedAt;
  final bool encrypted;
  final String summary;
  final String locationLabel;

  const BackupLastInfo({
    required this.exportedAt,
    required this.encrypted,
    required this.summary,
    required this.locationLabel,
  });
}

class BackupRestoreResult {
  final int transactionsRestored;
  final int lineItemsRestored;
  final int receiptPhotosRestored;
  final int subscriptionsRestored;
  final int budgetsRestored;
  final int accountsRestored;
  final int incomeEntriesRestored;
  final int categoriesRestored;
  final int rulesRestored;

  const BackupRestoreResult({
    required this.transactionsRestored,
    required this.lineItemsRestored,
    this.receiptPhotosRestored = 0,
    required this.subscriptionsRestored,
    required this.budgetsRestored,
    required this.accountsRestored,
    this.incomeEntriesRestored = 0,
    this.categoriesRestored = 0,
    this.rulesRestored = 0,
  });
}

class BackupService {
  static const String _prefLastBackupAtKey = 'backup_last_exported_at_v1';
  static const String _prefLastBackupEncryptedKey = 'backup_last_encrypted_v1';
  static const String _prefLastBackupSummaryKey = 'backup_last_summary_v1';
  static const String _prefLastBackupLocationKey = 'backup_last_location_v1';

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

  BackupLastInfo? getLastBackupInfo() {
    final prefs = _prefs;
    if (prefs == null) return null;
    final rawAt = prefs.getString(_prefLastBackupAtKey);
    if (rawAt == null || rawAt.isEmpty) return null;
    final exportedAt = DateTime.tryParse(rawAt);
    if (exportedAt == null) return null;
    return BackupLastInfo(
      exportedAt: exportedAt,
      encrypted: prefs.getBool(_prefLastBackupEncryptedKey) ?? false,
      summary: prefs.getString(_prefLastBackupSummaryKey) ?? '',
      locationLabel:
          prefs.getString(_prefLastBackupLocationKey) ?? 'Local file',
    );
  }

  Future<void> recordLastBackup(
    BackupPreview preview, {
    required bool encrypted,
    required String locationLabel,
  }) async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setString(
      _prefLastBackupAtKey,
      (preview.exportedAt ?? DateTime.now()).toIso8601String(),
    );
    await prefs.setBool(_prefLastBackupEncryptedKey, encrypted);
    await prefs.setString(_prefLastBackupSummaryKey, preview.summaryLine());
    await prefs.setString(_prefLastBackupLocationKey, locationLabel);
  }

  static String timestampedBackupFileName({required bool encrypted}) {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${now.year}-${two(now.month)}-${two(now.day)}_${two(now.hour)}${two(now.minute)}';
    return encrypted
        ? 'pennypilot_encrypted_$stamp.json'
        : 'pennypilot_backup_$stamp.json';
  }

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
        ],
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

      await Share.shareXFiles([
        XFile(csvFile.path),
      ], text: 'PennyPilot Transactions CSV');
    } catch (e) {
      _logger.severe('CSV Export failed', e);
      rethrow;
    }
  }

  Future<({Map<String, dynamic> payload, BackupPreview preview})>
  _buildBackupPayload() async {
    final transactions = await _isar.transactionModels.where().findAll();
    final lineItems = await _isar.receiptLineItemModels.where().findAll();
    final subs = await _isar.subscriptionModels.where().findAll();
    final budgets = await _isar.budgetModels.where().findAll();
    final splits = await _isar.spendingSplitModels.where().findAll();
    final categories = await _isar.categoryModels.where().findAll();
    final merchantMappings = await _isar.merchantCategoryMappingModels
        .where()
        .findAll();
    final normRules = await _isar.merchantNormalizationRuleModels
        .where()
        .findAll();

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

    var photoCount = 0;
    final serializedTransactions = <Map<String, dynamic>>[];
    for (final t in transactions) {
      final link = _reconciliationService?.getLink(t.id);
      Map<String, dynamic>? imageData;
      final imgPath = link?.receiptImagePath;
      if (imgPath != null && imgPath.isNotEmpty) {
        try {
          final imgFile = File(imgPath);
          if (await imgFile.exists()) {
            final bytes = await imgFile.readAsBytes();
            if (bytes.isNotEmpty) {
              final ext = p.extension(imgFile.path);
              imageData = {
                'ext': ext.isNotEmpty ? ext : '.jpg',
                'bytesBase64': base64Encode(bytes),
              };
              photoCount++;
            }
          }
        } catch (_) {
          // Skip unreadable image file without blocking financial backup.
        }
      }

      serializedTransactions.add({
        'id': t.id,
        'merchantName': t.merchantName,
        'rawMerchantName': t.rawMerchantName,
        'amount': t.amount,
        'subtotalAmount': t.subtotalAmount,
        'taxAmount': t.taxAmount,
        'discountAmount': t.discountAmount,
        'tipAmount': t.tipAmount,
        'date': t.date.toIso8601String(),
        'createdAt': t.createdAt.toIso8601String(),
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
        if (imageData != null) 'receiptImageData': imageData,
      });
    }

    final exportedAt = DateTime.now();
    final accountsList = _accountsDebtService?.exportJsonList() ?? const [];
    final incomeList = _accountsDebtService?.exportIncomeJsonList() ?? const [];
    final goalsList =
        _accountsDebtService?.exportSavingsGoalsJsonList() ?? const [];

    final appPreferences = <String, dynamic>{};
    final prefs = _prefs;
    if (prefs != null) {
      if (prefs.containsKey('currencyCode')) {
        appPreferences['currencyCode'] = prefs.getString('currencyCode');
      }
      if (prefs.containsKey('languageCode')) {
        appPreferences['languageCode'] = prefs.getString('languageCode');
      }
      if (prefs.containsKey('themeMode')) {
        appPreferences['themeMode'] = prefs.getInt('themeMode');
      }
      if (prefs.containsKey('isOledMode')) {
        appPreferences['isOledMode'] = prefs.getBool('isOledMode');
      }
      if (prefs.containsKey('isLocalOnlyMode')) {
        appPreferences['isLocalOnlyMode'] = prefs.getBool('isLocalOnlyMode');
      }
      if (prefs.containsKey('isSensitiveDataMasked')) {
        appPreferences['isSensitiveDataMasked'] = prefs.getBool(
          'isSensitiveDataMasked',
        );
      }
      for (final tapKey in const [
        WalletTapService.prefAutoSaveKey,
        WalletTapService.prefAndroidEnabledKey,
        WalletTapService.prefAndroidAutoOpenKey,
        WalletTapService.prefIncludeSamsungKey,
      ]) {
        if (prefs.containsKey(tapKey)) {
          appPreferences[tapKey] = prefs.getBool(tapKey);
        }
      }
    }

    final payload = <String, dynamic>{
      'exportedAt': exportedAt.toIso8601String(),
      'version': 5,
      'transactions': serializedTransactions,
      'subscriptions': subs
          .map(
            (s) => {
              'serviceName': s.serviceName,
              'amount': s.amount,
              'frequency': s.frequency.name,
              'lifecycleState': s.lifecycleState.name,
              'nextRenewalDate': s.nextRenewalDate.toIso8601String(),
              'firstSeenDate': s.firstSeenDate.toIso8601String(),
              'currency': s.currency,
              if (s.notes != null) 'notes': s.notes,
            },
          )
          .toList(),
      'budgets': budgets
          .map(
            (b) => {
              'categoryId': b.categoryId,
              'limitAmount': b.limitAmount,
              'currency': b.currency,
              'period': b.period.name,
              'rollover': b.rollover,
              'carryOverAmount': b.carryOverAmount,
            },
          )
          .toList(),
      'spendingSplits': splits
          .map(
            (sp) => {
              'transactionId': sp.transactionId,
              'amount': sp.amount,
              'participant': sp.participant,
              'isReimbursed': sp.isReimbursed,
              if (sp.notes != null) 'notes': sp.notes,
              'createdAt': sp.createdAt.toIso8601String(),
            },
          )
          .toList(),
      'categories': categories
          .map(
            (c) => {
              'id': c.id,
              'name': c.name,
              'parentCategoryId': c.parentCategoryId,
              'icon': c.icon,
              'color': c.color,
              'colorValue': c.colorValue,
              'isSystem': c.isSystem,
              'order': c.order,
              'isActive': c.isActive,
              'transactionCount': c.transactionCount,
              'createdAt': c.createdAt.toIso8601String(),
            },
          )
          .toList(),
      'merchantMappings': merchantMappings
          .map(
            (m) => {
              'merchantName': m.merchantName,
              'categoryId': m.categoryId,
              'isAutomatic': m.isAutomatic,
              'confidence': m.confidence,
              'userConfirmed': m.userConfirmed,
              'createdAt': m.createdAt.toIso8601String(),
            },
          )
          .toList(),
      'normalizationRules': normRules
          .where((r) => r.isUserDefined)
          .map(
            (r) => {
              'rawName': r.rawName,
              'normalizedName': r.normalizedName,
              'confidence': r.confidence,
              'isUserDefined': r.isUserDefined,
              'isSystemRule': r.isSystemRule,
              'usageCount': r.usageCount,
              'matchType': r.matchType.name,
              'createdAt': r.createdAt.toIso8601String(),
            },
          )
          .toList(),
      if (_accountsDebtService != null) 'financialAccounts': accountsList,
      if (_accountsDebtService != null) 'financialIncomeGains': incomeList,
      if (_accountsDebtService != null) 'financialSavingsGoals': goalsList,
      if (_accountsDebtService != null)
        'monthlyLivingExpenses': _accountsDebtService.monthlyLivingExpenses,
      if (_accountsDebtService?.customDebtAllocationPercent != null)
        'debtAllocationPercent':
            _accountsDebtService!.customDebtAllocationPercent,
      if (prefs != null)
        'learnedBarcodeCatalog': prefs.getString('barcode_product_catalog_v1'),
      if (prefs != null)
        'receiptAliases': prefs.getString('receipt_item_aliases_v1'),
      if (prefs != null && prefs.containsKey('product_group_overrides_v1'))
        'productGroupOverrides': prefs.getString('product_group_overrides_v1'),
      if (prefs != null && prefs.containsKey('product_group_manual_keys_v1'))
        'productGroupManualKeys': prefs.getStringList(
          'product_group_manual_keys_v1',
        ),
      if (prefs != null && prefs.containsKey('assistant_chat_history_v1'))
        'assistantHistory': prefs.getString('assistant_chat_history_v1'),
      if (appPreferences.isNotEmpty) 'appPreferences': appPreferences,
    };

    final preview = BackupPreview(
      isEncrypted: false,
      version: 5,
      exportedAt: exportedAt,
      transactionCount: serializedTransactions.length,
      receiptPhotoCount: photoCount,
      subscriptionCount: subs.length,
      budgetCount: budgets.length,
      accountCount: accountsList.length,
      incomeEntryCount: incomeList.length,
      savingsGoalCount: goalsList.length,
      categoryCount: categories.length,
    );

    return (payload: payload, preview: preview);
  }

  Future<Map<String, dynamic>> _encryptEnvelope(
    String plainText,
    String passphrase,
  ) async {
    final cleanPass = passphrase.trim();
    if (cleanPass.length < 4) {
      throw ArgumentError('Passphrase must be at least 4 characters.');
    }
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
    return {
      'format': 'pennypilot-encrypted-v1',
      'kdf': 'pbkdf2-sha256',
      'iterations': 100000,
      'salt': base64Encode(salt),
      'nonce': base64Encode(secretBox.nonce),
      'mac': base64Encode(secretBox.mac.bytes),
      'ciphertext': base64Encode(secretBox.cipherText),
      'exportedAt': DateTime.now().toIso8601String(),
    };
  }

  Future<({Map<String, dynamic> payload, bool isEncrypted})>
  _decodeAndDecryptPayload(String raw, {String? passphrase}) async {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('Invalid PennyPilot JSON backup file.');
    }
    var payload = Map<String, dynamic>.from(decoded);
    var isEncrypted = false;
    if (payload['format'] == 'pennypilot-encrypted-v1') {
      isEncrypted = true;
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
      final List<int> clearBytes;
      try {
        clearBytes = await aesGcm.decrypt(
          SecretBox(cipherBytes, nonce: nonce, mac: Mac(macBytes)),
          secretKey: key,
        );
      } catch (_) {
        throw const FormatException(
          'Incorrect passphrase or corrupted encrypted backup file.',
        );
      }
      final inner = jsonDecode(utf8.decode(clearBytes));
      if (inner is! Map) {
        throw const FormatException('Corrupt encrypted backup payload.');
      }
      payload = Map<String, dynamic>.from(inner);
    }
    return (payload: payload, isEncrypted: isEncrypted);
  }

  /// Inspects and verifies any backup file string without mutating local data.
  Future<BackupPreview> inspectBackupContent(
    String rawContent, {
    String? passphrase,
  }) async {
    final parsed = await _decodeAndDecryptPayload(
      rawContent,
      passphrase: passphrase,
    );
    final payload = parsed.payload;
    final rawTxs = (payload['transactions'] as List?) ?? const [];
    var photoCount = 0;
    for (final tx in rawTxs) {
      if (tx is Map && tx['receiptImageData'] is Map) {
        final b64 = (tx['receiptImageData'] as Map)['bytesBase64']?.toString();
        if (b64 != null && b64.isNotEmpty) photoCount++;
      }
    }
    return BackupPreview(
      isEncrypted: parsed.isEncrypted,
      version: (payload['version'] as num?)?.toInt() ?? 4,
      exportedAt: DateTime.tryParse(payload['exportedAt']?.toString() ?? ''),
      transactionCount: rawTxs.length,
      receiptPhotoCount: photoCount,
      subscriptionCount:
          ((payload['subscriptions'] as List?) ?? const []).length,
      budgetCount: ((payload['budgets'] as List?) ?? const []).length,
      accountCount:
          ((payload['financialAccounts'] as List?) ?? const []).length,
      incomeEntryCount:
          ((payload['financialIncomeGains'] as List?) ?? const []).length,
      savingsGoalCount:
          ((payload['financialSavingsGoals'] as List?) ?? const []).length,
      categoryCount: ((payload['categories'] as List?) ?? const []).length,
    );
  }

  /// Builds encoded backup bytes (plain JSON or AES-256-GCM encrypted) for
  /// saving directly to on-device user storage via Storage Access Framework / Files.
  Future<({String fileName, Uint8List bytes, BackupPreview preview})>
  buildBackupFileBytes({String? passphrase}) async {
    final built = await _buildBackupPayload();
    final plainText = const JsonEncoder.withIndent('  ').convert(built.payload);
    final encrypted = passphrase != null && passphrase.trim().isNotEmpty;
    final encoded = encrypted
        ? jsonEncode(await _encryptEnvelope(plainText, passphrase))
        : plainText;
    return (
      fileName: timestampedBackupFileName(encrypted: encrypted),
      bytes: Uint8List.fromList(utf8.encode(encoded)),
      preview: BackupPreview(
        isEncrypted: encrypted,
        version: built.preview.version,
        exportedAt: built.preview.exportedAt,
        transactionCount: built.preview.transactionCount,
        receiptPhotoCount: built.preview.receiptPhotoCount,
        subscriptionCount: built.preview.subscriptionCount,
        budgetCount: built.preview.budgetCount,
        accountCount: built.preview.accountCount,
        incomeEntryCount: built.preview.incomeEntryCount,
        savingsGoalCount: built.preview.savingsGoalCount,
        categoryCount: built.preview.categoryCount,
      ),
    );
  }

  /// Exports transactions, itemized line items, receipt photos, subscriptions,
  /// budgets, learned barcode catalog, reconciliation links, categories, and
  /// financial accounts as portable JSON.
  Future<File> exportFullBackupJson({
    bool share = true,
    Directory? outputDir,
  }) async {
    final built = await _buildBackupPayload();
    final tempDir = outputDir ?? await getTemporaryDirectory();
    final jsonFile = File('${tempDir.path}/pennypilot_full_backup.json');
    await jsonFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(built.payload),
    );

    if (share) {
      await Share.shareXFiles([
        XFile(jsonFile.path),
      ], text: 'PennyPilot Full Backup JSON');
    }
    await recordLastBackup(
      built.preview,
      encrypted: false,
      locationLabel: share ? 'Shared JSON export' : jsonFile.path,
    );
    return jsonFile;
  }

  /// Checks whether [raw] is a passphrase-encrypted PennyPilot backup envelope.
  static bool isEncryptedBackupContent(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map && decoded['format'] == 'pennypilot-encrypted-v1';
    } catch (_) {
      return false;
    }
  }

  /// Exports a passphrase-encrypted AES-256-GCM backup file including receipt photos.
  Future<File> exportEncryptedBackupJson({
    required String passphrase,
    bool share = true,
    Directory? outputDir,
  }) async {
    final cleanPass = passphrase.trim();
    if (cleanPass.length < 4) {
      throw ArgumentError('Passphrase must be at least 4 characters.');
    }
    final built = await _buildBackupPayload();
    final plainText = const JsonEncoder.withIndent('  ').convert(built.payload);
    final envelope = await _encryptEnvelope(plainText, cleanPass);

    final tempDir = outputDir ?? await getTemporaryDirectory();
    final outFile = File('${tempDir.path}/pennypilot_encrypted_backup.json');
    await outFile.writeAsString(jsonEncode(envelope));

    if (share) {
      await Share.shareXFiles([
        XFile(outFile.path),
      ], text: 'PennyPilot Encrypted Backup');
    }
    await recordLastBackup(
      built.preview,
      encrypted: true,
      locationLabel: share ? 'Shared encrypted export' : outFile.path,
    );
    return outFile;
  }

  /// Restores a portable JSON backup (plain v2/v3/v4/v5 or encrypted v1) from [File].
  Future<BackupRestoreResult> restoreFullBackupJson(
    File file, {
    bool clearExisting = false,
    String? passphrase,
    Directory? receiptsDirOverride,
  }) async {
    final bytes = await file.readAsBytes();
    return restoreFromBytes(
      bytes,
      clearExisting: clearExisting,
      passphrase: passphrase,
      receiptsDirOverride: receiptsDirOverride,
    );
  }

  /// Restores a portable backup from raw UTF-8 [bytes] (safe for Android SAF URIs).
  Future<BackupRestoreResult> restoreFromBytes(
    Uint8List bytes, {
    bool clearExisting = false,
    String? passphrase,
    Directory? receiptsDirOverride,
  }) async {
    return restoreFromString(
      utf8.decode(bytes),
      clearExisting: clearExisting,
      passphrase: passphrase,
      receiptsDirOverride: receiptsDirOverride,
    );
  }

  /// Restores a portable JSON backup string into local Isar, receipts storage,
  /// and SharedPreferences.
  Future<BackupRestoreResult> restoreFromString(
    String rawContent, {
    bool clearExisting = false,
    String? passphrase,
    Directory? receiptsDirOverride,
  }) async {
    final parsed = await _decodeAndDecryptPayload(
      rawContent,
      passphrase: passphrase,
    );
    final payload = parsed.payload;

    if (clearExisting) {
      await nuclearWipe();
    }

    var txRestored = 0;
    var itemsRestored = 0;
    var receiptPhotosRestored = 0;
    var subsRestored = 0;
    var budgetsRestored = 0;
    var accountsRestored = 0;
    var categoriesRestored = 0;
    var rulesRestored = 0;

    final pendingLineMeta = <({int id, LineItemMetadata meta})>[];
    final pendingLinks =
        <
          ({
            int txId,
            ReconciliationLink link,
            Uint8List? imageBytes,
            String imageExt,
          })
        >[];
    final oldToNewTxId = <int, int>{};
    final oldToNewCatId = <int, int>{};

    final rawCategories = (payload['categories'] as List?) ?? const [];
    final rawMappings = (payload['merchantMappings'] as List?) ?? const [];
    final rawRules = (payload['normalizationRules'] as List?) ?? const [];
    final rawTxs = (payload['transactions'] as List?) ?? const [];
    final rawSubs = (payload['subscriptions'] as List?) ?? const [];
    final rawBudgets = (payload['budgets'] as List?) ?? const [];
    final rawSplits = (payload['spendingSplits'] as List?) ?? const [];

    await _isar.writeTxn(() async {
      // 1. Restore categories cleanly by case-insensitive name match
      final existingCats = await _isar.categoryModels.where().findAll();
      final catByName = <String, CategoryModel>{
        for (final c in existingCats) c.name.trim().toLowerCase(): c,
      };
      for (final rawCat in rawCategories) {
        if (rawCat is! Map) continue;
        final cMap = Map<String, dynamic>.from(rawCat);
        final name = cMap['name']?.toString().trim() ?? '';
        if (name.isEmpty) continue;
        final key = name.toLowerCase();
        final oldCatId = (cMap['id'] as num?)?.toInt();
        final existing = catByName[key];
        if (existing != null) {
          if (oldCatId != null) oldToNewCatId[oldCatId] = existing.id;
          continue;
        }
        final created = CategoryModel()
          ..name = name
          ..parentCategoryId = (cMap['parentCategoryId'] as num?)?.toInt()
          ..icon = cMap['icon']?.toString() ?? 'category'
          ..color = cMap['color']?.toString() ?? '#0E6B5C'
          ..colorValue = (cMap['colorValue'] as num?)?.toInt()
          ..isSystem = cMap['isSystem'] == true
          ..order = (cMap['order'] as num?)?.toInt() ?? catByName.length
          ..isActive = cMap['isActive'] != false
          ..transactionCount = (cMap['transactionCount'] as num?)?.toInt() ?? 0
          ..createdAt =
              DateTime.tryParse(cMap['createdAt']?.toString() ?? '') ??
              DateTime.now();
        final newCatId = await _isar.categoryModels.put(created);
        created.id = newCatId;
        catByName[key] = created;
        if (oldCatId != null) oldToNewCatId[oldCatId] = newCatId;
        categoriesRestored++;
      }

      // 2. Restore user-defined normalization rules & merchant->category mappings
      final existingRules = await _isar.merchantNormalizationRuleModels
          .where()
          .findAll();
      final ruleKeys = <String>{
        for (final r in existingRules)
          '${r.rawName.trim().toLowerCase()}::${r.normalizedName.trim().toLowerCase()}',
      };
      for (final rawRule in rawRules) {
        if (rawRule is! Map) continue;
        final rMap = Map<String, dynamic>.from(rawRule);
        final rawName = rMap['rawName']?.toString() ?? '';
        final normalizedName = rMap['normalizedName']?.toString() ?? '';
        if (rawName.trim().isEmpty || normalizedName.trim().isEmpty) continue;
        final key =
            '${rawName.trim().toLowerCase()}::${normalizedName.trim().toLowerCase()}';
        if (ruleKeys.contains(key)) continue;
        final rule = MerchantNormalizationRuleModel()
          ..rawName = rawName
          ..normalizedName = normalizedName
          ..confidence = (rMap['confidence'] as num?)?.toInt() ?? 100
          ..isUserDefined = rMap['isUserDefined'] != false
          ..isSystemRule = rMap['isSystemRule'] == true
          ..usageCount = (rMap['usageCount'] as num?)?.toInt() ?? 1
          ..matchType = _parseMatchType(rMap['matchType']?.toString())
          ..createdAt =
              DateTime.tryParse(rMap['createdAt']?.toString() ?? '') ??
              DateTime.now();
        await _isar.merchantNormalizationRuleModels.put(rule);
        ruleKeys.add(key);
        rulesRestored++;
      }

      final existingMappings = await _isar.merchantCategoryMappingModels
          .where()
          .findAll();
      final mappingByMerchant = <String, MerchantCategoryMappingModel>{
        for (final m in existingMappings)
          m.merchantName.trim().toLowerCase(): m,
      };
      for (final rawMap in rawMappings) {
        if (rawMap is! Map) continue;
        final mMap = Map<String, dynamic>.from(rawMap);
        final merchant = mMap['merchantName']?.toString().trim() ?? '';
        final origCatId = (mMap['categoryId'] as num?)?.toInt();
        if (merchant.isEmpty || origCatId == null) continue;
        final mappedCatId = oldToNewCatId[origCatId] ?? origCatId;
        final key = merchant.toLowerCase();
        if (mappingByMerchant.containsKey(key)) continue;
        final mapping = MerchantCategoryMappingModel()
          ..merchantName = merchant
          ..categoryId = mappedCatId
          ..isAutomatic = mMap['isAutomatic'] == true
          ..confidence = (mMap['confidence'] as num?)?.toInt()
          ..userConfirmed = mMap['userConfirmed'] != false
          ..createdAt =
              DateTime.tryParse(mMap['createdAt']?.toString() ?? '') ??
              DateTime.now();
        await _isar.merchantCategoryMappingModels.put(mapping);
        mappingByMerchant[key] = mapping;
      }

      // 3. Restore transactions, line items, metadata & receipt links
      for (final rawTx in rawTxs) {
        if (rawTx is! Map) continue;
        final map = Map<String, dynamic>.from(rawTx);
        final rawItems = (map['lineItems'] as List?) ?? const [];
        final origCatId = (map['categoryId'] as num?)?.toInt();
        final mappedCatId = origCatId != null
            ? (oldToNewCatId[origCatId] ?? origCatId)
            : null;

        final tx = TransactionModel()
          ..merchantName = map['merchantName']?.toString() ?? 'Unknown'
          ..rawMerchantName = map['rawMerchantName']?.toString()
          ..amount = (map['amount'] as num?)?.toDouble() ?? 0.0
          ..subtotalAmount = (map['subtotalAmount'] as num?)?.toDouble()
          ..taxAmount = (map['taxAmount'] as num?)?.toDouble()
          ..discountAmount = (map['discountAmount'] as num?)?.toDouble()
          ..tipAmount = (map['tipAmount'] as num?)?.toDouble()
          ..date =
              DateTime.tryParse(map['date']?.toString() ?? '') ?? DateTime.now()
          ..currency = map['currency']?.toString() ?? 'USD'
          ..kind = _parseTransactionKind(map['kind']?.toString())
          ..origin = _parseTransactionOrigin(map['origin']?.toString())
          ..categoryId = mappedCatId
          ..category = map['category']?.toString()
          ..accountId = map['accountId']?.toString()
          ..toAccountId = map['toAccountId']?.toString()
          ..isSubscription = map['isSubscription'] == true
          ..isRecurring = map['isRecurring'] == true
          ..hasLineItems = map['hasLineItems'] == true || rawItems.isNotEmpty
          ..hasSplits = map['hasSplits'] == true
          ..userVerified = map['userVerified'] == true
          ..notes = map['notes']?.toString()
          ..createdAt =
              DateTime.tryParse(map['createdAt']?.toString() ?? '') ??
              DateTime.now();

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
                Map<String, dynamic>.from(liMap['metadata'] as Map),
              ),
            ));
          }
        }

        Uint8List? imageBytes;
        var imageExt = '.jpg';
        if (map['receiptImageData'] is Map) {
          final imgMap = Map<String, dynamic>.from(
            map['receiptImageData'] as Map,
          );
          final b64 = imgMap['bytesBase64']?.toString() ?? '';
          if (b64.isNotEmpty) {
            try {
              imageBytes = Uint8List.fromList(base64Decode(b64));
              imageExt = imgMap['ext']?.toString() ?? '.jpg';
            } catch (_) {
              imageBytes = null;
            }
          }
        }

        if (map['reconciliation'] is Map || imageBytes != null) {
          final recJson = map['reconciliation'] is Map
              ? Map<String, dynamic>.from(map['reconciliation'] as Map)
              : <String, dynamic>{
                  'hasReceiptLink': true,
                  'receiptMerchant': tx.merchantName,
                  'receiptDate': tx.date.toIso8601String(),
                  'updatedAt': DateTime.now().toIso8601String(),
                };
          recJson['transactionId'] = txId;
          pendingLinks.add((
            txId: txId,
            link: ReconciliationLink.fromJson(recJson),
            imageBytes: imageBytes,
            imageExt: imageExt,
          ));
        }
      }

      // 4. Restore subscriptions
      final existingSubs = await _isar.subscriptionModels.where().findAll();
      final subsByName = <String, SubscriptionModel>{
        for (final s in existingSubs) s.serviceName.trim().toLowerCase(): s,
      };
      for (final rawSub in rawSubs) {
        if (rawSub is! Map) continue;
        final sMap = Map<String, dynamic>.from(rawSub);
        final name = sMap['serviceName']?.toString().trim() ?? '';
        if (name.isEmpty) continue;
        final existing = subsByName[name.toLowerCase()];
        final model =
            existing ??
            SubscriptionModel(
              serviceName: name,
              amount: (sMap['amount'] as num?)?.toDouble() ?? 0.0,
              nextRenewalDate:
                  DateTime.tryParse(
                    sMap['nextRenewalDate']?.toString() ?? '',
                  ) ??
                  DateTime.now().add(const Duration(days: 30)),
              firstSeenDate:
                  DateTime.tryParse(sMap['firstSeenDate']?.toString() ?? '') ??
                  DateTime.now(),
              createdAt: DateTime.now(),
            );
        model.amount = (sMap['amount'] as num?)?.toDouble() ?? model.amount;
        model.frequency = _parseSubFreq(sMap['frequency']?.toString());
        model.lifecycleState = _parseSubState(
          sMap['lifecycleState']?.toString(),
        );
        model.currency = sMap['currency']?.toString() ?? model.currency;
        model.notes = sMap['notes']?.toString() ?? model.notes;
        await _isar.subscriptionModels.put(model);
        subsByName[name.toLowerCase()] = model;
        subsRestored++;
      }

      // 5. Restore budgets (mapping categoryId cleanly)
      final existingBudgets = await _isar.budgetModels.where().findAll();
      final budgetByCatId = <int?, BudgetModel>{
        for (final b in existingBudgets) b.categoryId: b,
      };
      for (final rawBudget in rawBudgets) {
        if (rawBudget is! Map) continue;
        final bMap = Map<String, dynamic>.from(rawBudget);
        final origCatId = (bMap['categoryId'] as num?)?.toInt();
        final mappedCatId = origCatId != null
            ? (oldToNewCatId[origCatId] ?? origCatId)
            : null;
        final existing = budgetByCatId[mappedCatId];
        final model =
            existing ??
            (BudgetModel()
              ..categoryId = mappedCatId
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
        budgetByCatId[mappedCatId] = model;
        budgetsRestored++;
      }

      // 6. Restore spending splits
      for (final rawSplit in rawSplits) {
        if (rawSplit is! Map) continue;
        final sMap = Map<String, dynamic>.from(rawSplit);
        final origTxId = (sMap['transactionId'] as num?)?.toInt();
        final newTxId = origTxId != null
            ? (oldToNewTxId[origTxId] ?? origTxId)
            : null;
        if (newTxId == null) continue;
        final split = SpendingSplitModel()
          ..transactionId = newTxId
          ..amount = (sMap['amount'] as num?)?.toDouble() ?? 0.0
          ..participant = sMap['participant']?.toString() ?? 'Shared'
          ..isReimbursed = sMap['isReimbursed'] == true
          ..notes = sMap['notes']?.toString()
          ..createdAt =
              DateTime.tryParse(sMap['createdAt']?.toString() ?? '') ??
              DateTime.now();
        await _isar.spendingSplitModels.put(split);
      }
    });

    for (final item in pendingLineMeta) {
      await _barcodeService?.saveLineItemMetadata(item.id, item.meta);
    }

    for (final rec in pendingLinks) {
      var updatedLink = rec.link;
      if (rec.imageBytes != null &&
          rec.imageBytes!.isNotEmpty &&
          _reconciliationService != null) {
        final newPath = await _reconciliationService.persistReceiptImageBytes(
          rec.imageBytes!,
          rec.txId,
          ext: rec.imageExt,
          receiptsDirOverride: receiptsDirOverride,
        );
        if (newPath != null) {
          updatedLink = updatedLink.copyWith(
            hasReceiptLink: true,
            receiptImagePath: newPath,
          );
          receiptPhotosRestored++;
        }
      } else if (updatedLink.receiptImagePath != null &&
          updatedLink.receiptImagePath!.isNotEmpty &&
          !File(updatedLink.receiptImagePath!).existsSync()) {
        updatedLink = updatedLink.copyWith(clearImagePath: true);
      }
      await _reconciliationService?.saveLink(updatedLink);
    }

    final prefs = _prefs;
    if (prefs != null) {
      final catalogRaw = payload['learnedBarcodeCatalog']?.toString();
      if (catalogRaw != null && catalogRaw.isNotEmpty) {
        await prefs.setString('barcode_product_catalog_v1', catalogRaw);
      }
      final aliasesRaw = payload['receiptAliases']?.toString();
      if (aliasesRaw != null && aliasesRaw.isNotEmpty) {
        await prefs.setString('receipt_item_aliases_v1', aliasesRaw);
      }
      final overridesRaw = payload['productGroupOverrides']?.toString();
      if (overridesRaw != null && overridesRaw.isNotEmpty) {
        await prefs.setString('product_group_overrides_v1', overridesRaw);
      }
      final manualKeys = payload['productGroupManualKeys'];
      if (manualKeys is List) {
        await prefs.setStringList(
          'product_group_manual_keys_v1',
          manualKeys.map((e) => e.toString()).toList(),
        );
      }
      final historyRaw = payload['assistantHistory']?.toString();
      if (historyRaw != null && historyRaw.isNotEmpty) {
        await prefs.setString('assistant_chat_history_v1', historyRaw);
      }
      if (payload['appPreferences'] is Map) {
        final appPrefs = Map<String, dynamic>.from(
          payload['appPreferences'] as Map,
        );
        final currencyCode = appPrefs['currencyCode']?.toString();
        if (currencyCode != null && currencyCode.isNotEmpty) {
          await prefs.setString('currencyCode', currencyCode);
        }
        final languageCode = appPrefs['languageCode']?.toString();
        if (languageCode != null && languageCode.isNotEmpty) {
          await prefs.setString('languageCode', languageCode);
          await prefs.setBool('hasSelectedLanguage', true);
        }
        final themeModeIdx = (appPrefs['themeMode'] as num?)?.toInt();
        if (themeModeIdx != null) {
          await prefs.setInt('themeMode', themeModeIdx);
        }
        if (appPrefs['isOledMode'] is bool) {
          await prefs.setBool('isOledMode', appPrefs['isOledMode'] == true);
        }
        if (appPrefs['isLocalOnlyMode'] is bool) {
          await prefs.setBool(
            'isLocalOnlyMode',
            appPrefs['isLocalOnlyMode'] == true,
          );
        }
        if (appPrefs['isSensitiveDataMasked'] is bool) {
          await prefs.setBool(
            'isSensitiveDataMasked',
            appPrefs['isSensitiveDataMasked'] == true,
          );
        }
        for (final tapKey in const [
          WalletTapService.prefAutoSaveKey,
          WalletTapService.prefAndroidEnabledKey,
          WalletTapService.prefAndroidAutoOpenKey,
          WalletTapService.prefIncludeSamsungKey,
        ]) {
          if (appPrefs[tapKey] is bool) {
            await prefs.setBool(tapKey, appPrefs[tapKey] == true);
          }
        }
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
    final savedExpenses = (payload['monthlyLivingExpenses'] as num?)
        ?.toDouble();
    if (_accountsDebtService != null && savedExpenses != null) {
      await _accountsDebtService.setMonthlyLivingExpenses(savedExpenses);
    }
    final savedAlloc = (payload['debtAllocationPercent'] as num?)?.toDouble();
    if (_accountsDebtService != null && savedAlloc != null) {
      await _accountsDebtService.setDebtAllocationPercent(savedAlloc);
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
      receiptPhotosRestored: receiptPhotosRestored,
      subscriptionsRestored: subsRestored,
      budgetsRestored: budgetsRestored,
      accountsRestored: accountsRestored,
      incomeEntriesRestored: incomeRestored,
      categoriesRestored: categoriesRestored,
      rulesRestored: rulesRestored,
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
        await _isar.merchantCategoryMappingModels.clear();
        final allRules = await _isar.merchantNormalizationRuleModels
            .where()
            .findAll();
        final userRuleIds = allRules
            .where((r) => r.isUserDefined)
            .map((r) => r.id)
            .toList();
        if (userRuleIds.isNotEmpty) {
          await _isar.merchantNormalizationRuleModels.deleteAll(userRuleIds);
        }
        final allCats = await _isar.categoryModels.where().findAll();
        final customCatIds = allCats
            .where((c) => !c.isSystem)
            .map((c) => c.id)
            .toList();
        if (customCatIds.isNotEmpty) {
          await _isar.categoryModels.deleteAll(customCatIds);
        }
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

  MatchType _parseMatchType(String? raw) {
    return MatchType.values.firstWhere(
      (m) => m.name == raw,
      orElse: () => MatchType.exact,
    );
  }
}

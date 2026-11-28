import 'package:intl/intl.dart';
import 'package:isar/isar.dart';
import 'package:pennypilot/src/data/models/budget_model.dart';
import 'package:pennypilot/src/data/models/category_model.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/data/models/subscription_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/services/accounts_debt_service.dart';
import 'package:pennypilot/src/services/barcode_product_service.dart';
import 'package:pennypilot/src/services/budget_service.dart';
import 'package:pennypilot/src/services/categorization_service.dart';
import 'package:pennypilot/src/services/llm_extraction_service.dart';
import 'package:pennypilot/src/services/merchant_normalization_service.dart';
import 'package:pennypilot/src/services/product_grouping_service.dart';
import 'package:pennypilot/src/services/subscription_intelligence_service.dart';
import 'package:pennypilot/src/services/transaction_reconciliation_service.dart';

/// Action button rendered inline below a bot response so the user can open screens or act directly.
class AssistantAction {
  final String label;
  final String routeOrAction; // e.g. '/subscriptions', 'action:scan_receipt', 'prompt:...'
  final Object? payload;

  const AssistantAction({
    required this.label,
    required this.routeOrAction,
    this.payload,
  });
}

/// Structured reply produced by [AssistantService] after executing requested actions/queries.
class AssistantReply {
  final String text;
  final List<AssistantAction> actions;
  final String? engineTag;

  const AssistantReply({
    required this.text,
    this.actions = const [],
    this.engineTag,
  });
}

/// Conversational agentic assistant that runs local actions on Isar transactions,
/// subscriptions, receipt line items, barcodes, and on-device LLM inference.
class AssistantService {
  final Isar _isar;
  final BarcodeProductService _barcodeService;
  final SubscriptionIntelligenceService _subscriptionService;
  final CategorizationService _categorizationService;
  final MerchantNormalizationService _merchantService;
  final LLMExtractionService? _llmService;
  final BudgetService _budgetService;
  final TransactionReconciliationService _reconciliationService;
  final AccountsDebtService _accountsDebtService;
  final ProductGroupingService _groupingService;

  String? _pendingBarcode;
  String? _pendingRawDescription;
  int? _pendingLineItemId;
  List<UnidentifiedReceiptItem> _lastUnidentifiedList = const [];
  final List<({bool isUser, String text})> _chatHistory = [];

  AssistantService(
    this._isar,
    this._barcodeService,
    this._subscriptionService,
    this._categorizationService,
    this._merchantService, [
    this._llmService,
    BudgetService? budgetService,
    TransactionReconciliationService? reconciliationService,
    AccountsDebtService? accountsDebtService,
    ProductGroupingService? groupingService,
  ])  : _budgetService = budgetService ?? BudgetService(_isar),
        _reconciliationService =
            reconciliationService ?? TransactionReconciliationService(),
        _accountsDebtService = accountsDebtService ?? AccountsDebtService(),
        _groupingService = groupingService ?? ProductGroupingService();

  void resetConversationContext() {
    _pendingBarcode = null;
    _pendingRawDescription = null;
    _pendingLineItemId = null;
    _lastUnidentifiedList = const [];
    _chatHistory.clear();
  }

  /// Processes a user request, runs any requested app/DB/barcode tasks, and returns a grounded reply.
  Future<AssistantReply> handleRequest(
    String userInput, {
    String currencySymbol = '\$',
    DateTime? now,
  }) async {
    final reply = await _routeRequest(
      userInput,
      currencySymbol: currencySymbol,
      now: now,
    );
    if (userInput.trim().isNotEmpty) {
      _chatHistory.add((isUser: true, text: userInput.trim()));
      _chatHistory.add((isUser: false, text: reply.text));
      if (_chatHistory.length > 12) {
        _chatHistory.removeRange(0, _chatHistory.length - 12);
      }
    }
    return reply;
  }

  Future<AssistantReply> _routeRequest(
    String userInput, {
    required String currencySymbol,
    DateTime? now,
  }) async {
    final effectiveNow = now ?? DateTime.now();
    final input = userInput.trim();
    if (input.isEmpty) {
      return const AssistantReply(
        text: 'Ask me to identify a barcode, show receipts or items, check budgets or monthly subscriptions, or log/edit an expense.',
      );
    }
    final lower = input.toLowerCase();

    // 1. User is directly teaching/identifying a barcode or an unidentified receipt item
    final teachReply = await _tryHandleTeachProduct(input, lower);
    if (teachReply != null) return teachReply;

    // 2. Barcode lookup request (e.g. "lookup barcode 049000028904" or "what is 049000028904?")
    final lookupReply = await _tryHandleBarcodeLookup(input, lower);
    if (lookupReply != null) return lookupReply;

    // 3. List unidentified items from saved receipts
    if (_matchesAny(lower, [
      'unidentified',
      'unknown item',
      'unknown barcode',
      'needs id',
      'identify item',
      'missing item',
    ])) {
      return _listUnidentifiedItems(currencySymbol);
    }

    // 4. Delete or recategorize transactions
    final modReply = await _tryHandleModifyTransaction(input, lower, currencySymbol);
    if (modReply != null) return modReply;

    // 5. Budget setup / check / safe-to-spend
    final budgetReply = await _tryHandleBudgetQuery(input, lower, currencySymbol);
    if (budgetReply != null) return budgetReply;

    // 5b. Savings goals / sinking funds
    final goalReply = await _tryHandleSavingsGoalCommand(input, lower, currencySymbol);
    if (goalReply != null) return goalReply;

    // 6. Add or update income, gains, or monthly living expenses for payoff predictions
    final incomeGainReply =
        await _tryHandleAddOrUpdateIncomeOrGain(input, lower, currencySymbol);
    if (incomeGainReply != null) return incomeGainReply;

    // 6b. Transfers & debt payments between local accounts (offline)
    final transferReply =
        await _tryHandleTransferOrPayment(input, lower, currencySymbol);
    if (transferReply != null) return transferReply;

    // 6c. Add or update bank/card/loan accounts for self or family members
    final accountReply =
        await _tryHandleAddOrUpdateAccount(input, lower, currencySymbol);
    if (accountReply != null) return accountReply;

    // 7. Add expense / transaction via chat (e.g. "add expense $12.50 at Chipotle")
    final addTxReply = await _tryHandleAddTransaction(input, lower, currencySymbol);
    if (addTxReply != null) return addTxReply;

    // 8. Add subscription via chat (e.g. "add subscription Netflix $15.99 monthly")
    final addSubReply = await _tryHandleAddSubscription(input, lower, currencySymbol);
    if (addSubReply != null) return addSubReply;

    // 9. Scan/detect recurring subscriptions
    if (_matchesAny(lower, [
      'detect subscription',
      'scan subscription',
      'find recurring',
      'refresh intelligence',
    ])) {
      final detected = await _subscriptionService.detectSubscriptions();
      return AssistantReply(
        text: detected.isEmpty
            ? 'Analyzed your saved transactions and did not find new recurring subscriptions yet (import 2+ months of bank statements for best results).'
            : 'Subscription scan complete: found ${detected.length} recurring subscription(s): '
                '${detected.map((s) => '${s.serviceName} ($currencySymbol${s.amount.toStringAsFixed(2)})').join(', ')}.',
        actions: const [
          AssistantAction(label: 'View Subscriptions', routeOrAction: '/subscriptions'),
        ],
      );
    }

    // 10. Navigation / screen open requests
    final navReply = _tryHandleNavigation(lower);
    if (navReply != null) return navReply;

    // 11. Receipt <-> Bank Statement reconciliation queries
    if (_matchesAny(lower, [
      'linked receipt',
      'reconcil',
      'matched transaction',
      'bank match',
      'unlinked receipt',
    ])) {
      return _buildReconciliationReport(currencySymbol);
    }

    // 12. Debt, APR, bank balances & payoff recommendation queries
    final debtReply = _tryHandleDebtAndPayoffQuery(input, lower, currencySymbol);
    if (debtReply != null) return debtReply;

    // 11. Cross-receipt item-level spending queries (e.g. "how much did I spend on milk?")
    final itemSpendReply = await _tryHandleItemSpendQuery(
      input,
      lower,
      currencySymbol,
      now: effectiveNow,
    );
    if (itemSpendReply != null) return itemSpendReply;

    // 11b. Frequent / most-bought staple items across stores
    if (_matchesAny(lower, [
      'most bought',
      'buy most',
      'frequently bought',
      'frequent items',
      'frequent products',
      'top items',
      'top products',
      'most purchased',
      'most frequent',
      'product list',
      'product lists',
    ])) {
      return _buildFrequentProductsReport(
        lower,
        currencySymbol,
        now: effectiveNow,
      );
    }

    // 12. Query itemized receipt items (e.g. "what did I buy at Walmart?", "show Walmart receipt items")
    final receiptItemsReply = await _tryHandleReceiptItemsQuery(lower, currencySymbol);
    if (receiptItemsReply != null) return receiptItemsReply;

    // 13. Subscriptions summary ("show my subscriptions", "monthly subscriptions")
    if (_matchesAny(lower, [
      'subscription',
      'subscriptions',
      'monthly subs',
      'recurring',
      'monthly burn',
    ])) {
      return _buildSubscriptionsReport(currencySymbol);
    }

    // 14. Insights / category spending breakdown
    if (_matchesAny(lower, [
      'category',
      'categories',
      'insight',
      'breakdown',
      'where did my money go',
    ])) {
      return _buildCategoryReport(currencySymbol);
    }

    // 15. General spending / transaction query (supports merchant filter like "spent at Walmart")
    if (_matchesAny(lower, [
      'spend',
      'spent',
      'expenditure',
      'transaction',
      'transactions',
      'receipt',
      'receipts',
      'expense',
      'expenses',
      'income',
      'how much',
      'show me',
    ])) {
      return _buildSpendingReport(lower, currencySymbol);
    }

    // 16. Conversational fallback: use multi-turn on-device GGUF LLM grounded with real stats if active
    return _buildConversationalReply(input, currencySymbol);
  }

  Future<AssistantReply?> _tryHandleTeachProduct(
    String input,
    String lower,
  ) async {
    // Explicit pattern: "(barcode|upc|item) <digits?> (is|was|=) <product name>"
    final explicitBarcodePattern = RegExp(
      r'(?:barcode|upc|ean|code)\s*#?\s*(\d{8,14})\s+(?:is|was|=|:)\s+(.+)$',
      caseSensitive: false,
    );
    final bcMatch = explicitBarcodePattern.firstMatch(input);
    if (bcMatch != null) {
      final code = bcMatch.group(1)!;
      final name = _stripTrailingPunctuation(bcMatch.group(2)!);
      final count = await _barcodeService.teachProduct(
        barcode: code,
        productName: name,
        isar: _isar,
      );
      _pendingBarcode = null;
      _pendingLineItemId = null;
      return AssistantReply(
        text: count > 0
            ? 'Saved! Learned barcode UPC $code as "$name" and updated $count saved receipt item(s).'
            : 'Saved! Learned barcode UPC $code as "$name" for future receipt scans.',
        actions: const [
          AssistantAction(label: 'View Transactions', routeOrAction: '/transactions'),
        ],
      );
    }

    // Explicit index pattern after listing unidentified items: "#1 was Great Value Milk", "number 2 is ...", "item 1 was ..."
    final indexMatch = RegExp(
      r'^(?:#|number\s+|item\s+#?|no\.?\s*)?(\d{1,2})(?:st|nd|rd|th)?(?:\s+item)?\s+(?:is|was|=)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(input);
    if (indexMatch != null) {
      final list = _lastUnidentifiedList.isNotEmpty
          ? _lastUnidentifiedList
          : await _barcodeService.getUnidentifiedItems(_isar);
      final idx = int.tryParse(indexMatch.group(1)!) ?? 0;
      if (idx >= 1 && idx <= list.length) {
        final target = list[idx - 1];
        final name = _stripTrailingPunctuation(indexMatch.group(2)!);
        final count = await _barcodeService.teachProduct(
          barcode: target.barcode,
          rawText: target.rawDescription,
          productName: name,
          targetLineItemId: target.lineItem.id,
          isar: _isar,
        );
        _lastUnidentifiedList = await _barcodeService.getUnidentifiedItems(_isar);
        return AssistantReply(
          text:
              'Updated "${target.rawDescription ?? target.lineItem.description}"'
              '${target.barcode != null ? " (UPC ${target.barcode})" : ""} to "$name" ($count item(s) updated).',
          actions: [
            if (_lastUnidentifiedList.isNotEmpty)
              const AssistantAction(
                label: 'Show Remaining Unknowns',
                routeOrAction: 'prompt:Show unidentified items',
              ),
          ],
        );
      }
    }

    // Natural phrase matching an unknown item fragment: "the Equate one was Equate Beauty Cleanser"
    final fuzzyMatch = RegExp(
      r'^(?:the\s+)?(.+?)\s+(?:one|item|product)\s+(?:is|was|=)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(input);
    if (fuzzyMatch != null) {
      final fragment = fuzzyMatch.group(1)!.trim().toLowerCase();
      final name = _stripTrailingPunctuation(fuzzyMatch.group(2)!);
      final list = _lastUnidentifiedList.isNotEmpty
          ? _lastUnidentifiedList
          : await _barcodeService.getUnidentifiedItems(_isar);
      for (final target in list) {
        final desc = target.lineItem.description.toLowerCase();
        final raw = (target.rawDescription ?? '').toLowerCase();
        if (desc.contains(fragment) ||
            raw.contains(fragment) ||
            (fragment.length >= 3 &&
                (desc.startsWith(fragment.substring(0, 2)) &&
                    desc.contains(fragment.substring(0, 2))))) {
          final count = await _barcodeService.teachProduct(
            barcode: target.barcode,
            rawText: target.rawDescription,
            productName: name,
            targetLineItemId: target.lineItem.id,
            isar: _isar,
          );
          _lastUnidentifiedList =
              await _barcodeService.getUnidentifiedItems(_isar);
          return AssistantReply(
            text:
                'Updated "${target.rawDescription ?? target.lineItem.description}" to "$name" ($count item(s) updated).',
          );
        }
      }
    }

    // Contextual reply: if bot previously asked about an unidentified item/barcode, accept "it is X" / "that was X"
    final followUpMatch = RegExp(
      r'^(?:it|that|the item|unidentified item|the unidentified item)\s+(?:is|was)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(input);
    if (followUpMatch != null &&
        (_pendingBarcode != null || _pendingRawDescription != null)) {
      final name = _stripTrailingPunctuation(followUpMatch.group(1)!);
      final count = await _barcodeService.teachProduct(
        barcode: _pendingBarcode,
        rawText: _pendingRawDescription,
        productName: name,
        targetLineItemId: _pendingLineItemId,
        isar: _isar,
      );
      final codeNote =
          _pendingBarcode != null ? ' (UPC $_pendingBarcode)' : '';
      _pendingBarcode = null;
      _pendingRawDescription = null;
      _pendingLineItemId = null;
      return AssistantReply(
        text: 'Got it! Updated$codeNote to "$name" ($count receipt item(s) updated) and remembered it for future scans.',
      );
    }

    // Named brand/item mapping: "item EQ BEAUTY is Equate Beauty Cleanser"
    final namedItemMatch = RegExp(
      r'^(?:the\s+)?(?:unidentified\s+)?item\s+(.+?)\s+(?:is|was|=)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(input);
    if (namedItemMatch != null) {
      final raw = namedItemMatch.group(1)!.trim();
      final name = _stripTrailingPunctuation(namedItemMatch.group(2)!);
      final normCode = BarcodeProductService.normalizeBarcode(raw);
      final count = await _barcodeService.teachProduct(
        barcode: normCode,
        rawText: normCode == null ? raw : null,
        productName: name,
        isar: _isar,
      );
      return AssistantReply(
        text: count > 0
            ? 'Learned "$raw" -> "$name" and updated $count receipt item(s).'
            : 'Learned "$raw" -> "$name" for future receipts.',
      );
    }

    return null;
  }

  Future<AssistantReply?> _tryHandleBarcodeLookup(
    String input,
    String lower,
  ) async {
    final codeMatch = RegExp(r'\b(\d{8,14})\b').firstMatch(input);
    if (codeMatch == null) return null;

    final wantsLookup = _matchesAny(lower, [
      'barcode',
      'upc',
      'ean',
      'what is',
      'look up',
      'lookup',
      'find',
      'check',
      'identify',
    ]);
    if (!wantsLookup) return null;

    final code = codeMatch.group(1)!;
    final found = await _barcodeService.lookupBarcode(code);
    if (found != null) {
      final updated = await _barcodeService.teachProduct(
        barcode: code,
        productName: found.productName,
        category: found.category,
        isar: _isar,
      );
      _pendingBarcode = null;
      return AssistantReply(
        text: 'Barcode UPC $code matches **${found.productName}**'
            '${found.brand != null && found.brand!.isNotEmpty ? " by ${found.brand}" : ""}'
            ' (source: ${found.source}).'
            '${updated > 0 ? "\nUpdated $updated matching receipt item(s) in your records." : ""}',
        actions: const [
          AssistantAction(label: 'View Transactions', routeOrAction: '/transactions'),
        ],
      );
    }

    _pendingBarcode = code;
    _pendingRawDescription = null;
    _pendingLineItemId = null;
    return AssistantReply(
      text: 'I checked local memory, Open Food Facts, and UPCitemdb for barcode **$code**, '
          'but could not find a public listing.\n\n'
          'Tell me what it was (for example: `barcode $code is Great Value Paper Towels`) and I will save and update your receipt items.',
    );
  }

  Future<AssistantReply> _listUnidentifiedItems(String currencySymbol) async {
    final unknowns = await _barcodeService.getUnidentifiedItems(_isar);
    _lastUnidentifiedList = unknowns;

    if (unknowns.isEmpty) {
      return const AssistantReply(
        text: 'All saved receipt items look identified! You can also scan a Walmart receipt or type a barcode number (e.g. `lookup barcode 049000028904`) anytime.',
        actions: [
          AssistantAction(label: 'Scan Receipt', routeOrAction: 'action:scan_receipt'),
        ],
      );
    }

    final target = unknowns.first;
    _pendingBarcode = target.barcode;
    _pendingRawDescription = target.rawDescription;
    _pendingLineItemId = target.lineItem.id;

    final lines = StringBuffer(
        'Found ${unknowns.length} unidentified item(s) from your receipts:\n');
    for (var i = 0; i < unknowns.length && i < 8; i++) {
      final u = unknowns[i];
      final merchant = u.transaction?.merchantName ?? 'Receipt';
      final upc = u.barcode != null ? ' • UPC ${u.barcode}' : '';
      lines.writeln(
          '${i + 1}. ${u.lineItem.description} ($currencySymbol${u.lineItem.amount.toStringAsFixed(2)} at $merchant$upc)');
    }
    lines.writeln(
        '\nReply with e.g. `#1 was Great Value Whole Milk` or `it was ...` to name and save it.');

    final actions = <AssistantAction>[];
    if (target.barcode != null) {
      actions.add(AssistantAction(
        label: 'Lookup UPC ${target.barcode}',
        routeOrAction: 'prompt:lookup barcode ${target.barcode}',
      ));
    }
    actions.add(const AssistantAction(
      label: 'Open Transactions',
      routeOrAction: '/transactions',
    ));

    return AssistantReply(text: lines.toString().trim(), actions: actions);
  }

  Future<AssistantReply?> _tryHandleAddTransaction(
    String input,
    String lower,
    String currencySymbol,
  ) async {
    if (!_matchesAny(lower, ['add expense', 'log expense', 'add transaction', 'spent ', 'log \$'])) {
      return null;
    }
    if (lower.contains('subscription')) return null;

    final amountMatch = RegExp(r'\$?\s*(\d+(?:\.\d{1,2})?)').firstMatch(input);
    if (amountMatch == null) return null;
    final amount = double.tryParse(amountMatch.group(1)!) ?? 0.0;
    if (amount <= 0) return null;

    var merchant = 'Expense';
    final atMatch = RegExp(r'\b(?:at|for|from|to)\s+(.+)$', caseSensitive: false)
        .firstMatch(input);
    if (atMatch != null) {
      merchant = _stripTrailingPunctuation(atMatch.group(1)!);
    }

    await _merchantService.initializeDefaultRules();
    await _categorizationService.initializeDefaultCategories();
    final normalized = await _merchantService.normalizeMerchantName(merchant);
    final categoryId = await _categorizationService.categorizeMerchant(normalized);

    final tx = TransactionModel()
      ..merchantName = normalized
      ..rawMerchantName = merchant
      ..amount = amount
      ..date = DateTime.now()
      ..kind = TransactionKind.expense
      ..origin = TransactionOrigin.manual
      ..categoryId = categoryId
      ..extractionConfidence = ConfidenceLevel.high
      ..userVerified = true
      ..notes = 'Added via PennyPilot Assistant'
      ..createdAt = DateTime.now();

    await _isar.writeTxn(() async {
      await _isar.transactionModels.put(tx);
    });

    return AssistantReply(
      text: 'Added expense: **$normalized** for **$currencySymbol${amount.toStringAsFixed(2)}** today.',
      actions: const [
        AssistantAction(label: 'View Transactions', routeOrAction: '/transactions'),
      ],
    );
  }

  Future<AssistantReply?> _tryHandleAddSubscription(
    String input,
    String lower,
    String currencySymbol,
  ) async {
    if (!_matchesAny(lower, ['add subscription', 'track subscription', 'new subscription'])) {
      return null;
    }
    final amountMatch = RegExp(r'\$?\s*(\d+(?:\.\d{1,2})?)').firstMatch(input);
    if (amountMatch == null) return null;
    final amount = double.tryParse(amountMatch.group(1)!) ?? 0.0;
    if (amount <= 0) return null;

    var freq = SubscriptionFrequency.monthly;
    if (lower.contains('yearly') || lower.contains('annual')) {
      freq = SubscriptionFrequency.yearly;
    } else if (lower.contains('weekly')) {
      freq = SubscriptionFrequency.weekly;
    }

    var namePart = input
        .replaceAll(RegExp(r'add subscription|track subscription|new subscription', caseSensitive: false), '')
        .replaceAll(amountMatch.group(0)!, '')
        .replaceAll(RegExp(r'\b(monthly|yearly|annual|weekly)\b', caseSensitive: false), '')
        .trim();
    if (namePart.isEmpty) namePart = 'Subscription';
    final normalized = await _merchantService.normalizeMerchantName(namePart);
    final categoryId = await _categorizationService.categorizeMerchant(normalized);

    final sub = SubscriptionModel(
      serviceName: normalized,
      amount: amount,
      nextRenewalDate: DateTime.now().add(const Duration(days: 30)),
      frequency: freq,
      lifecycleState: SubscriptionLifecycleState.active,
      categoryId: categoryId,
      firstSeenDate: DateTime.now(),
      detectionSource: SubscriptionDetectionSource.manual,
      userConfirmed: true,
      createdAt: DateTime.now(),
    );

    await _isar.writeTxn(() async {
      await _isar.subscriptionModels.put(sub);
    });

    return AssistantReply(
      text: 'Added ${freq.name} subscription **$normalized** at **$currencySymbol${amount.toStringAsFixed(2)}**.',
      actions: const [
        AssistantAction(label: 'Open Subscriptions', routeOrAction: '/subscriptions'),
      ],
    );
  }

  AssistantReply? _tryHandleNavigation(String lower) {
    if (_matchesAny(lower, ['scan receipt', 'upload receipt', 'camera'])) {
      return const AssistantReply(
        text: 'Ready to scan or upload a receipt (supports itemized Walmart & grocery receipts with barcode lookup).',
        actions: [
          AssistantAction(label: 'Open Receipt Scanner', routeOrAction: 'action:scan_receipt'),
        ],
      );
    }
    if (_matchesAny(lower, ['bank statement', 'import statement', 'upload statement'])) {
      return const AssistantReply(
        text: 'Ready to import a bank or credit-card statement (CSV, PDF, or screenshot) for monthly expenditure and subscriptions.',
        actions: [
          AssistantAction(label: 'Import Bank Statement', routeOrAction: 'action:import_statement'),
        ],
      );
    }
    if (_matchesAny(lower, ['local llm', 'gguf', 'download model', 'llm settings'])) {
      return const AssistantReply(
        text: 'Manage mobile GGUF models (SmolLM2, Qwen 2.5, Llama 3.2) running on-device via llama.cpp.',
        actions: [
          AssistantAction(label: 'Open Local LLM Settings', routeOrAction: 'action:local_llm'),
        ],
      );
    }
    if (_matchesAny(lower, ['open settings', 'show settings'])) {
      return const AssistantReply(
        text: 'Opening Settings.',
        actions: [
          AssistantAction(label: 'Open Settings', routeOrAction: '/settings'),
        ],
      );
    }
    if (_matchesAny(lower, [
      'apple pay',
      'applepay',
      'google wallet',
      'google pay',
      'tap to pay',
      'wallet popup',
      'ios shortcut',
    ])) {
      return const AssistantReply(
        text:
            'Configure Apple Pay iOS Shortcuts (`pennypilot://quick-add?...`) or Android Google Wallet tap capture to pop up a pre-filled confirmation sheet every time you pay — with zero bank logins.',
        actions: [
          AssistantAction(
            label: 'Setup Wallet Tap Popups',
            routeOrAction: '/wallet-tap',
          ),
        ],
      );
    }
    if (_matchesAny(lower, ['open budget', 'show budget', 'budgets', 'category limit'])) {
      return const AssistantReply(
        text: 'Open Budgets & Category Limits to configure monthly caps and rollover rules.',
        actions: [
          AssistantAction(label: 'Open Budgets', routeOrAction: '/budgets'),
        ],
      );
    }
    if (_matchesAny(lower, ['open debt planner', 'debt planner', 'accounts planner', 'open accounts'])) {
      return const AssistantReply(
        text: 'Open Accounts, Family Debt & APR Planner to inspect balances and payoff schedules.',
        actions: [
          AssistantAction(label: 'Open Debt Planner', routeOrAction: 'action:accounts_debt'),
        ],
      );
    }
    return null;
  }

  Future<AssistantReply?> _tryHandleReceiptItemsQuery(
    String lower,
    String currencySymbol,
  ) async {
    final wantsItems = _matchesAny(lower, [
      'item',
      'items',
      'bought',
      'buy',
      'itemize',
      'itemized',
      'walmart receipt',
    ]);
    if (!wantsItems) return null;

    final transactions = await _isar.transactionModels
        .filter()
        .hasLineItemsEqualTo(true)
        .sortByDateDesc()
        .findAll();

    if (transactions.isEmpty) {
      return const AssistantReply(
        text: 'No itemized receipts are saved yet. Scan a Walmart or grocery receipt and I will itemize and save every item.',
        actions: [
          AssistantAction(label: 'Scan Receipt', routeOrAction: 'action:scan_receipt'),
        ],
      );
    }

    // Filter by merchant keyword if user asked e.g. "what did I buy at Walmart?"
    TransactionModel matchTx = transactions.first;
    for (final t in transactions) {
      if (lower.contains(t.merchantName.toLowerCase())) {
        matchTx = t;
        break;
      }
    }

    final lineItems = await _isar.receiptLineItemModels
        .filter()
        .transactionIdEqualTo(matchTx.id)
        .sortByOrder()
        .findAll();
    final purchaseItems =
        lineItems.where((i) => i.type == LineItemType.item).toList();

    if (purchaseItems.isEmpty) {
      return AssistantReply(
        text: 'Found **${matchTx.merchantName}** ($currencySymbol${matchTx.amount.toStringAsFixed(2)}), but no itemized rows were stored for it.',
      );
    }

    final buf = StringBuffer(
      '**${matchTx.merchantName}** (${DateFormat.yMMMd().format(matchTx.date)}) • Total $currencySymbol${matchTx.amount.toStringAsFixed(2)}\n'
      'Itemized (${purchaseItems.length} items):\n',
    );
    for (final it in purchaseItems.take(12)) {
      final meta = _barcodeService.getLineItemMetadata(it.id);
      final tag = meta?.barcode != null ? ' [UPC ${meta!.barcode}]' : '';
      buf.writeln(
          '• ${it.description} — $currencySymbol${it.amount.toStringAsFixed(2)}$tag');
    }

    return AssistantReply(
      text: buf.toString().trim(),
      actions: const [
        AssistantAction(label: 'Open Transactions', routeOrAction: '/transactions'),
        AssistantAction(label: 'Check Unidentified Items', routeOrAction: 'prompt:Show unidentified items'),
      ],
    );
  }

  Future<AssistantReply> _buildSubscriptionsReport(
    String currencySymbol,
  ) async {
    final subs = await _isar.subscriptionModels.where().sortByNextRenewalDate().findAll();
    if (subs.isEmpty) {
      return const AssistantReply(
        text: 'No subscriptions are tracked yet. Import a bank statement or add one manually to see your monthly recurring cost.',
        actions: [
          AssistantAction(label: 'Import Bank Statement', routeOrAction: 'action:import_statement'),
          AssistantAction(label: 'Open Subscriptions', routeOrAction: '/subscriptions'),
        ],
      );
    }

    final stats = await _subscriptionService.getStatistics();
    final monthly = (stats['totalMonthlySpend'] as num?)?.toDouble() ?? 0.0;
    final buf = StringBuffer(
      'You have **${subs.length} tracked subscription(s)**:\n'
      '• Estimated monthly spend: **$currencySymbol${monthly.toStringAsFixed(2)}/mo** '
      '($currencySymbol${(monthly * 12).toStringAsFixed(2)}/yr)\n\n',
    );
    for (final s in subs.take(8)) {
      buf.writeln(
          '• ${s.serviceName}: $currencySymbol${s.amount.toStringAsFixed(2)} (${s.frequency.name}) • Next ${DateFormat.MMMd().format(s.nextRenewalDate)}');
    }
    return AssistantReply(
      text: buf.toString().trim(),
      actions: const [
        AssistantAction(label: 'Open Subscriptions', routeOrAction: '/subscriptions'),
        AssistantAction(label: 'Import Bank Statement', routeOrAction: 'action:import_statement'),
      ],
    );
  }

  Future<AssistantReply> _buildCategoryReport(String currencySymbol) async {
    final expenses = await _isar.transactionModels
        .filter()
        .kindEqualTo(TransactionKind.expense)
        .findAll();
    if (expenses.isEmpty) {
      return const AssistantReply(
        text: 'No expenses recorded yet to break down by category.',
      );
    }
    final categories = await _isar.categoryModels.where().findAll();
    final catNames = {for (final c in categories) c.id: c.name};

    final totals = <String, double>{};
    var grandTotal = 0.0;
    for (final t in expenses) {
      final name = t.categoryId != null ? (catNames[t.categoryId!] ?? 'Other') : 'Other';
      totals[name] = (totals[name] ?? 0) + t.amount;
      grandTotal += t.amount;
    }

    final sorted = totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final buf = StringBuffer(
        'Spending breakdown across **${expenses.length} expenses** ($currencySymbol${grandTotal.toStringAsFixed(2)} total):\n');
    for (final e in sorted.take(6)) {
      final pct = grandTotal > 0 ? (e.value / grandTotal * 100) : 0.0;
      buf.writeln(
          '• ${e.key}: $currencySymbol${e.value.toStringAsFixed(2)} (${pct.toStringAsFixed(0)}%)');
    }

    return AssistantReply(
      text: buf.toString().trim(),
      actions: const [
        AssistantAction(label: 'Open Insights', routeOrAction: '/insights'),
      ],
    );
  }

  Future<AssistantReply> _buildSpendingReport(
    String lower,
    String currencySymbol,
  ) async {
    final all = await _isar.transactionModels.where().sortByDateDesc().findAll();
    if (all.isEmpty) {
      return const AssistantReply(
        text: 'No transactions yet. Scan a receipt, import a bank statement, or tell me e.g. `add expense \$12.50 at Chipotle`.',
        actions: [
          AssistantAction(label: 'Scan Receipt', routeOrAction: 'action:scan_receipt'),
          AssistantAction(label: 'Import Statement', routeOrAction: 'action:import_statement'),
        ],
      );
    }

    // Check if query asks about a specific merchant
    final merchantMatches = all.where(
      (t) =>
          t.merchantName.trim().length >= 3 &&
          lower.contains(t.merchantName.toLowerCase()),
    ).toList();

    final targetList = merchantMatches.isNotEmpty ? merchantMatches : all;
    final expenses =
        targetList.where((t) => t.kind == TransactionKind.expense).toList();
    final totalExp = expenses.fold<double>(0.0, (s, t) => s + t.amount);
    final header = merchantMatches.isNotEmpty
        ? 'Spending at **${merchantMatches.first.merchantName}**:'
        : 'Overall recorded spending:';

    final buf = StringBuffer(
      '$header **$currencySymbol${totalExp.toStringAsFixed(2)}** across ${expenses.length} expense(s).\n'
      'Recent entries:\n',
    );
    for (final t in targetList.take(5)) {
      final sign = t.kind == TransactionKind.income ? '+' : '-';
      buf.writeln(
          '• ${DateFormat.MMMd().format(t.date)} • ${t.merchantName}: $sign$currencySymbol${t.amount.toStringAsFixed(2)}');
    }

    return AssistantReply(
      text: buf.toString().trim(),
      actions: const [
        AssistantAction(label: 'Open Transactions', routeOrAction: '/transactions'),
        AssistantAction(label: 'Open Overview', routeOrAction: '/dashboard'),
      ],
    );
  }

  Future<AssistantReply> _buildConversationalReply(
    String input,
    String currencySymbol,
  ) async {
    final txCount = await _isar.transactionModels.count();
    final expenses = await _isar.transactionModels
        .filter()
        .kindEqualTo(TransactionKind.expense)
        .findAll();
    final totalExp = expenses.fold<double>(0.0, (s, t) => s + t.amount);
    final subStats = await _subscriptionService.getStatistics();
    final monthlySubs = (subStats['totalMonthlySpend'] as num?)?.toDouble() ?? 0.0;
    final unknowns = await _barcodeService.getUnidentifiedItems(_isar);

    final safeToSpend = await _budgetService.calculateSafeToSpend();
    final acctSummary = _accountsDebtService.summarize();
    final debtRec = acctSummary.totalDebt > 0
        ? _accountsDebtService.buildRecommendation()
        : null;

    if (_llmService != null && _llmService.isInitialized) {
      try {
        final categories = await _isar.categoryModels.where().findAll();
        final catNames = {for (final c in categories) c.id: c.name};
        final catTotals = <String, double>{};
        for (final t in expenses) {
          final cn = t.categoryId != null ? (catNames[t.categoryId!] ?? 'Other') : 'Other';
          catTotals[cn] = (catTotals[cn] ?? 0) + t.amount;
        }
        final topCats = (catTotals.entries.toList()
              ..sort((a, b) => b.value.compareTo(a.value)))
            .take(4)
            .map((e) => '${e.key}: $currencySymbol${e.value.toStringAsFixed(0)}')
            .join(', ');
        final budgetNote = safeToSpend.isBudgetSet
            ? 'Monthly budget remaining: $currencySymbol${safeToSpend.remainingMonthly.toStringAsFixed(2)} ($currencySymbol${safeToSpend.dailySafeAmount.toStringAsFixed(2)}/day safe).'
            : '';
        final debtNote = acctSummary.accounts.isNotEmpty
            ? 'Accounts (${acctSummary.people.length} person(s)): cash $currencySymbol${acctSummary.totalCash.toStringAsFixed(2)}, '
                'debt $currencySymbol${acctSummary.totalDebt.toStringAsFixed(2)} at ${acctSummary.weightedApr.toStringAsFixed(2)}% weighted APR '
                '($currencySymbol${acctSummary.monthlyInterestCost.toStringAsFixed(2)}/mo interest). '
                '${debtRec != null ? "Top payoff priority: ${debtRec.headline}." : ""}'
            : '';

        final systemContext =
            'You are PennyPilot, an on-device privacy-first personal finance assistant. '
            'User metrics: $txCount transactions ($currencySymbol${totalExp.toStringAsFixed(2)} spent), '
            'top categories: [${topCats.isEmpty ? 'none' : topCats}], '
            '${subStats['total']} subscriptions ($currencySymbol${monthlySubs.toStringAsFixed(2)}/mo), '
            '${unknowns.length} unidentified receipt items. $budgetNote $debtNote '
            'Answer concisely (max 4 sentences) grounded only in this data.';

        final reply = await _llmService.runChatPrompt(
          systemContext: systemContext,
          history: _chatHistory,
          userMessage: input,
        );
        if (reply.isNotEmpty) {
          return AssistantReply(
            text: reply,
            engineTag: _llmService.activeModelName,
          );
        }
      } catch (_) {
        // Fall through to grounded deterministic response if model times out
      }
    }

    final acctFallbackLine = acctSummary.accounts.isNotEmpty
        ? '\n• Cash vs Debt: **$currencySymbol${acctSummary.totalCash.toStringAsFixed(2)}** cash • '
            '**$currencySymbol${acctSummary.totalDebt.toStringAsFixed(2)}** debt '
            '(${acctSummary.weightedApr.toStringAsFixed(2)}% APR)'
        : '';

    return AssistantReply(
      text: 'Here is what I see locally:\n'
          '• Recorded expenditure: **$currencySymbol${totalExp.toStringAsFixed(2)}** across $txCount transactions\n'
          '• Active monthly subscriptions: **$currencySymbol${monthlySubs.toStringAsFixed(2)}/mo**\n'
          '• Unidentified receipt items: **${unknowns.length}**$acctFallbackLine\n\n'
          'You can ask me:\n'
          '• `Add Sarah\'s Visa card \$2,400 at 24.9% APR`\n'
          '• `What should I pay off first?` / `How much debt does family have?`\n'
          '• `Show my Walmart items` / `How much did I spend on milk?`\n'
          '• `Show unidentified items` / `Lookup barcode 049000028904`\n'
          '• `Set Groceries budget \$400` / `Am I over budget?`',
      actions: [
        if (unknowns.isNotEmpty)
          const AssistantAction(
            label: 'Identify Unknown Items',
            routeOrAction: 'prompt:Show unidentified items',
          ),
        const AssistantAction(
          label: 'Accounts & Debt Planner',
          routeOrAction: 'action:accounts_debt',
        ),
        if (_llmService == null || !_llmService.isInitialized)
          const AssistantAction(
            label: 'Setup Local LLM',
            routeOrAction: 'action:local_llm',
          ),
        const AssistantAction(
          label: 'Scan Receipt',
          routeOrAction: 'action:scan_receipt',
        ),
        const AssistantAction(
          label: 'Import Statement',
          routeOrAction: 'action:import_statement',
        ),
      ],
    );
  }

  Future<AssistantReply?> _tryHandleModifyTransaction(
    String input,
    String lower,
    String currencySymbol,
  ) async {
    // 1. Delete last transaction / expense
    if (_matchesAny(lower, [
      'delete last',
      'delete my last',
      'remove last',
      'remove my last',
      'undo last',
    ])) {
      final latest = await _isar.transactionModels
          .where()
          .sortByCreatedAtDesc()
          .findFirst();
      if (latest == null) {
        return const AssistantReply(text: 'There are no saved transactions to delete.');
      }
      final items = await _isar.receiptLineItemModels
          .filter()
          .transactionIdEqualTo(latest.id)
          .findAll();
      await _isar.writeTxn(() async {
        await _isar.receiptLineItemModels
            .filter()
            .transactionIdEqualTo(latest.id)
            .deleteAll();
        await _isar.transactionModels.delete(latest.id);
      });
      for (final it in items) {
        await _barcodeService.removeLineItemMetadata(it.id);
      }
      await _reconciliationService.removeLink(latest.id);
      return AssistantReply(
        text: 'Deleted your most recent transaction: **${latest.merchantName}** '
            '($currencySymbol${latest.amount.toStringAsFixed(2)} on ${DateFormat.yMMMd().format(latest.date)}).',
        actions: const [
          AssistantAction(label: 'View Transactions', routeOrAction: '/transactions'),
        ],
      );
    }

    // 2. Recategorize merchant ("change Walmart category to Household", "move Target to Groceries")
    final recatMatch = RegExp(
      r'^(?:change|move|set|recategorize)\s+(.+?)(?:\s+category)?\s+(?:to|as)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(input);
    if (recatMatch != null &&
        !lower.contains('budget') &&
        !lower.contains('balance') &&
        !lower.contains('apr') &&
        !lower.contains('debt') &&
        !lower.contains('account')) {
      final merchantQuery = recatMatch.group(1)!.trim().toLowerCase();
      final targetCatRaw = _stripTrailingPunctuation(recatMatch.group(2)!);
      final categories = await _isar.categoryModels.where().findAll();
      CategoryModel? matchedCat;
      for (final c in categories) {
        if (c.name.toLowerCase() == targetCatRaw.toLowerCase() ||
            c.name.toLowerCase().contains(targetCatRaw.toLowerCase())) {
          matchedCat = c;
          break;
        }
      }
      if (matchedCat == null) {
        final names = categories.map((c) => c.name).take(8).join(', ');
        return AssistantReply(
          text: 'Could not find category "$targetCatRaw". Available categories include: $names.',
        );
      }

      final allTx = await _isar.transactionModels.where().findAll();
      final hits = allTx
          .where((t) => t.merchantName.toLowerCase().contains(merchantQuery))
          .toList();
      if (hits.isEmpty) {
        return AssistantReply(
          text: 'No saved transactions matched "$merchantQuery".',
        );
      }
      await _isar.writeTxn(() async {
        for (final tx in hits) {
          tx.categoryId = matchedCat!.id;
          tx.category = matchedCat.name;
          tx.isManuallyEdited = true;
          tx.updatedAt = DateTime.now();
          await _isar.transactionModels.put(tx);
        }
      });
      return AssistantReply(
        text: 'Updated **${hits.length}** transaction(s) matching "$merchantQuery" to category **${matchedCat.name}**.',
        actions: const [
          AssistantAction(label: 'View Transactions', routeOrAction: '/transactions'),
        ],
      );
    }

    return null;
  }

  Future<AssistantReply?> _tryHandleBudgetQuery(
    String input,
    String lower,
    String currencySymbol,
  ) async {
    if (!_matchesAny(lower, ['budget', 'safe to spend', 'over limit'])) {
      return null;
    }

    final categories = await _isar.categoryModels.where().findAll();

    // Check if setting a budget: e.g. "set Groceries budget $400" or "set budget $2500"
    if (_matchesAny(lower, ['set ', 'create ', 'update '])) {
      final amtMatch = RegExp(r'\$?\s*(\d+(?:\.\d{1,2})?)').firstMatch(input);
      if (amtMatch != null) {
        final limit = double.tryParse(amtMatch.group(1)!) ?? 0.0;
        if (limit > 0) {
          CategoryModel? catMatch;
          for (final c in categories) {
            if (lower.contains(c.name.toLowerCase())) {
              catMatch = c;
              break;
            }
          }
          await _budgetService.setBudget(
            categoryId: catMatch?.id,
            limitAmount: limit,
            period: BudgetPeriod.monthly,
          );
          final label = catMatch != null ? '${catMatch.name} monthly budget' : 'Monthly total budget';
          return AssistantReply(
            text: 'Saved **$label** at **$currencySymbol${limit.toStringAsFixed(2)}**.',
            actions: const [
              AssistantAction(label: 'Open Budgets', routeOrAction: '/budgets'),
              AssistantAction(label: 'Open Overview', routeOrAction: '/dashboard'),
            ],
          );
        }
      }
    }

    final budgets = await _isar.budgetModels.where().findAll();
    if (budgets.isEmpty) {
      return const AssistantReply(
        text: r'No budgets are configured yet. Say e.g. `Set monthly budget $2000` or `Set Groceries budget $400`.',
      );
    }

    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);
    final monthExpenses = await _isar.transactionModels
        .filter()
        .kindEqualTo(TransactionKind.expense)
        .dateGreaterThan(monthStart.subtract(const Duration(seconds: 1)))
        .findAll();

    final catNames = {for (final c in categories) c.id: c.name};
    final buf = StringBuffer('Monthly Budget Status (${DateFormat.yMMM().format(now)}):\n');
    for (final b in budgets) {
      final label = b.categoryId == null
          ? 'Overall Monthly Budget'
          : (catNames[b.categoryId!] ?? 'Category #${b.categoryId}');
      final spent = monthExpenses
          .where((t) => b.categoryId == null || t.categoryId == b.categoryId)
          .fold<double>(0.0, (s, t) => s + t.amount);
      final limit = b.limitAmount + b.carryOverAmount;
      final pct = limit > 0 ? (spent / limit * 100) : 0.0;
      final status = spent > limit ? 'OVER' : 'OK';
      buf.writeln(
          '• $label: $currencySymbol${spent.toStringAsFixed(2)} / $currencySymbol${limit.toStringAsFixed(2)} (${pct.toStringAsFixed(0)}% • $status)');
    }

    final safe = await _budgetService.calculateSafeToSpend();
    if (safe.isBudgetSet) {
      buf.writeln(
          '\nSafe to spend: **$currencySymbol${safe.dailySafeAmount.toStringAsFixed(2)}/day** '
          '($currencySymbol${safe.remainingMonthly.toStringAsFixed(2)} left this month).');
    }

    return AssistantReply(
      text: buf.toString().trim(),
      actions: const [
        AssistantAction(label: 'Open Budgets', routeOrAction: '/budgets'),
        AssistantAction(label: 'Open Overview', routeOrAction: '/dashboard'),
      ],
    );
  }

  Future<AssistantReply?> _tryHandleSavingsGoalCommand(
    String input,
    String lower,
    String currencySymbol,
  ) async {
    final mentionsGoal = _matchesAny(lower, [
      'savings goal',
      'saving goal',
      'sinking fund',
      'emergency fund',
      'my goals',
      'add goal',
    ]);
    final isContribute = RegExp(
      r'^\s*(?:save|contribute|put|deposit)\s+\$?\s*\d+(?:\.\d{1,2})?\s+(?:to|toward|towards|for|into)\s+.+',
      caseSensitive: false,
    ).hasMatch(input);
    if (!mentionsGoal && !isContribute) return null;

    final service = _accountsDebtService;

    if (isContribute) {
      final m = RegExp(
        r'(?:save|contribute|put|deposit)\s+\$?\s*(\d+(?:,\d{3})*(?:\.\d{1,2})?)\s+(?:to|toward|towards|for|into)\s+(.+)$',
        caseSensitive: false,
      ).firstMatch(input);
      if (m != null) {
        final delta = double.tryParse(m.group(1)!.replaceAll(',', '')) ?? 0.0;
        final nameQuery = _stripTrailingPunctuation(m.group(2)!);
        final match = service.findBestGoalMatch(nameQuery);
        if (match != null && delta > 0) {
          final updated = await service.contributeToGoal(match.id, delta);
          if (updated != null) {
            return AssistantReply(
              text:
                  'Added **$currencySymbol${delta.toStringAsFixed(2)}** to **${updated.name}** '
                  '($currencySymbol${updated.currentAmount.toStringAsFixed(2)} / '
                  '$currencySymbol${updated.targetAmount.toStringAsFixed(2)} • '
                  '${updated.progressPercent.toStringAsFixed(0)}%).',
              actions: const [
                AssistantAction(
                  label: 'Open Goals & Accounts',
                  routeOrAction: 'action:accounts_debt',
                ),
              ],
            );
          }
        }
      }
    }

    final wantsCreate = _matchesAny(lower, ['add ', 'create ', 'set ', 'new ']) &&
        !lower.contains('show');
    if (wantsCreate) {
      final amtMatch =
          RegExp(r'\$?\s*(\d+(?:,\d{3})*(?:\.\d{1,2})?)').firstMatch(input);
      final targetAmt =
          double.tryParse((amtMatch?.group(1) ?? '').replaceAll(',', '')) ??
              0.0;
      if (targetAmt > 0) {
        var name = input
            .replaceAll(
                RegExp(r'\b(?:add|create|set|new|savings?\s+goal|sinking\s+fund|target|for)\b',
                    caseSensitive: false),
                ' ')
            .replaceAll(
                RegExp(r'\$?\s*\d+(?:,\d{3})*(?:\.\d{1,2})?'), ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        name = _stripTrailingPunctuation(name);
        if (name.isEmpty) {
          name = lower.contains('emergency')
              ? 'Emergency Fund'
              : 'Savings Goal';
        }
        final goal = await service.upsertSavingsGoal(
          name: name,
          targetAmount: targetAmt,
        );
        return AssistantReply(
          text:
              'Created savings goal **${goal.name}** with target **$currencySymbol${goal.targetAmount.toStringAsFixed(2)}**.',
          actions: const [
            AssistantAction(
              label: 'Open Goals & Accounts',
              routeOrAction: 'action:accounts_debt',
            ),
          ],
        );
      }
    }

    final goals = service.getSavingsGoals();
    if (goals.isEmpty) {
      return const AssistantReply(
        text: r'No savings goals set yet. Say e.g. `Add savings goal Emergency Fund $10000` or open Goals & Accounts.',
        actions: [
          AssistantAction(
            label: 'Open Goals & Accounts',
            routeOrAction: 'action:accounts_debt',
          ),
        ],
      );
    }

    final buf = StringBuffer('Savings Goals (${goals.length}):\n');
    for (final g in goals) {
      buf.writeln(
        '• ${g.name}: $currencySymbol${g.currentAmount.toStringAsFixed(2)} / '
        '$currencySymbol${g.targetAmount.toStringAsFixed(2)} '
        '(${g.progressPercent.toStringAsFixed(0)}%)',
      );
    }
    return AssistantReply(
      text: buf.toString().trim(),
      actions: const [
        AssistantAction(
          label: 'Open Goals & Accounts',
          routeOrAction: 'action:accounts_debt',
        ),
      ],
    );
  }

  Future<AssistantReply?> _tryHandleTransferOrPayment(
    String input,
    String lower,
    String currencySymbol,
  ) async {
    final service = _accountsDebtService;

    final mFromTo = RegExp(
      r'(?:transfer|move|send|pay)\s+\$?\s*(\d+(?:,\d{3})*(?:\.\d{1,2})?)\s+from\s+(.+?)\s+to\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(input);
    final mToFrom = RegExp(
      r'pay\s+\$?\s*(\d+(?:,\d{3})*(?:\.\d{1,2})?)\s+(?:to|toward|towards)\s+(.+?)\s+from\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(input);
    final m = mFromTo ?? mToFrom;
    if (m == null) return null;

    final amount = double.tryParse(m.group(1)!.replaceAll(',', '')) ?? 0.0;
    if (amount <= 0) return null;
    final rawFrom = _stripTrailingPunctuation(mFromTo != null ? m.group(2)! : m.group(3)!);
    final rawTo = _stripTrailingPunctuation(mFromTo != null ? m.group(3)! : m.group(2)!);

    final fromAcct = service.findBestMatch(query: rawFrom);
    final toAcct = service.findBestMatch(query: rawTo);
    if (fromAcct == null && toAcct == null) return null;

    final fromLabel = fromAcct?.accountName ?? rawFrom;
    final toLabel = toAcct?.accountName ?? rawTo;
    final tx = TransactionModel()
      ..merchantName = '$fromLabel -> $toLabel'
      ..rawMerchantName = '$fromLabel -> $toLabel'
      ..amount = amount
      ..date = DateTime.now()
      ..kind = TransactionKind.transfer
      ..origin = TransactionOrigin.manual
      ..category = toAcct?.isDebt == true ? 'Credit Card Payment' : 'Account Transfer'
      ..accountId = fromAcct?.id
      ..toAccountId = toAcct?.id
      ..extractionConfidence = ConfidenceLevel.high
      ..userVerified = true
      ..notes = 'Transfer recorded offline via PennyPilot Assistant'
      ..createdAt = DateTime.now();

    await _isar.writeTxn(() async {
      await _isar.transactionModels.put(tx);
    });
    await service.applyTransactionToAccounts(
      kind: TransactionKind.transfer,
      amount: amount,
      accountId: fromAcct?.id,
      toAccountId: toAcct?.id,
    );

    return AssistantReply(
      text:
          'Recorded transfer of **$currencySymbol${amount.toStringAsFixed(2)}** '
          'from **$fromLabel** to **$toLabel** and updated local balances.',
      actions: const [
        AssistantAction(
          label: 'Open Debt & Accounts',
          routeOrAction: 'action:accounts_debt',
        ),
        AssistantAction(label: 'View Transactions', routeOrAction: '/transactions'),
      ],
    );
  }

  bool _matchesTimeframe(DateTime date, String lower, DateTime now) {
    if (lower.contains('this month')) {
      return date.year == now.year && date.month == now.month;
    }
    if (lower.contains('last month')) {
      final prevMonth = DateTime(now.year, now.month - 1, 1);
      return date.year == prevMonth.year && date.month == prevMonth.month;
    }
    if (lower.contains('30 days') || lower.contains('past 30')) {
      final cutoff = now.subtract(const Duration(days: 30));
      return !date.isBefore(cutoff);
    }
    return true;
  }

  String _timeframeLabel(String lower) {
    if (lower.contains('this month')) return 'this month';
    if (lower.contains('last month')) return 'last month';
    if (lower.contains('30 days') || lower.contains('past 30')) {
      return 'in the last 30 days';
    }
    return 'across all saved receipts';
  }

  Future<AssistantReply> _buildFrequentProductsReport(
    String lower,
    String currencySymbol, {
    required DateTime now,
  }) async {
    final allItems = await _isar.receiptLineItemModels
        .filter()
        .typeEqualTo(LineItemType.item)
        .findAll();
    final txs = await _isar.transactionModels.where().findAll();
    final txById = {for (final tx in txs) tx.id: tx};

    final grouped = <String,
        ({
          String groupName,
          int count,
          double totalSpent,
          Set<String> stores,
          Set<String> variants,
        })>{};

    for (final item in allItems) {
      if (!ProductGroupingService.isLikelyProductDescription(item.description)) {
        continue;
      }
      final tx = txById[item.transactionId];
      final date = tx?.date ?? item.createdAt;
      if (!_matchesTimeframe(date, lower, now)) continue;

      final meta = _barcodeService.getLineItemMetadata(item.id);
      final groupName = _groupingService.groupFor(
        item.description,
        rawDescription: meta?.rawDescription,
      );
      final key = groupName.toLowerCase();
      final existing = grouped[key];
      final store = tx?.merchantName ?? 'Receipt';
      final variant = item.description.trim();

      if (existing == null) {
        grouped[key] = (
          groupName: groupName,
          count: 1,
          totalSpent: item.amount,
          stores: {store},
          variants: {variant},
        );
      } else {
        existing.stores.add(store);
        existing.variants.add(variant);
        grouped[key] = (
          groupName: existing.groupName,
          count: existing.count + 1,
          totalSpent: existing.totalSpent + item.amount,
          stores: existing.stores,
          variants: existing.variants,
        );
      }
    }

    final tfLabel = _timeframeLabel(lower);
    if (grouped.isEmpty) {
      return AssistantReply(
        text: 'No itemized products found $tfLabel yet. Scan a receipt to build your frequent items list.',
        actions: const [
          AssistantAction(label: 'Open Product Lists', routeOrAction: 'action:products'),
          AssistantAction(label: 'Scan Receipt', routeOrAction: 'action:scan_receipt'),
        ],
      );
    }

    final ranked = grouped.values.toList()
      ..sort((a, b) {
        final cnt = b.count.compareTo(a.count);
        return cnt != 0 ? cnt : b.totalSpent.compareTo(a.totalSpent);
      });

    final totalSpend =
        ranked.fold<double>(0.0, (sum, entry) => sum + entry.totalSpent);
    final totalPurchases =
        ranked.fold<int>(0, (sum, entry) => sum + entry.count);

    final buf = StringBuffer(
      'Most bought items ($tfLabel — **$totalPurchases** purchase(s), **$currencySymbol${totalSpend.toStringAsFixed(2)}**):\n',
    );
    for (final entry in ranked.take(8)) {
      final stores = (entry.stores.toList()..sort()).join(', ');
      final extraVariants = ProductGroupingService.deduplicateVariants(
        entry.variants,
      )
          .where((v) => v.toLowerCase() != entry.groupName.toLowerCase())
          .take(2)
          .join(', ');
      final variantSuffix =
          extraVariants.isNotEmpty ? ' ($extraVariants)' : '';
      buf.writeln(
        '• **${entry.groupName}** — **${entry.count}x** ($currencySymbol${entry.totalSpent.toStringAsFixed(2)}) at $stores$variantSuffix',
      );
    }

    return AssistantReply(
      text: buf.toString().trim(),
      actions: const [
        AssistantAction(label: 'Open Product Lists', routeOrAction: 'action:products'),
        AssistantAction(label: 'View Transactions', routeOrAction: '/transactions'),
      ],
    );
  }

  Future<AssistantReply?> _tryHandleItemSpendQuery(
    String input,
    String lower,
    String currencySymbol, {
    required DateTime now,
  }) async {
    // Let "what did I buy at <merchant>" route cleanly to receipt item listing.
    if (lower.contains('what did i buy')) return null;

    final itemQueryMatch = RegExp(
      r'(?:how much did i spend on|spent on|how many times did i buy|did i ever buy|have i bought|search items? for)\s+(.+?)\??$',
      caseSensitive: false,
    ).firstMatch(input.trim());
    if (itemQueryMatch == null) return null;

    var term = _stripTrailingPunctuation(itemQueryMatch.group(1)!).toLowerCase();
    term = term
        .replaceAll(
          RegExp(
            r'\b(in the last 30 days|last 30 days|past 30 days|this month|last month|ever|recently)\b',
          ),
          '',
        )
        .trim();
    if (term.startsWith('at ') || term.length < 2) return null;

    final allItems = await _isar.receiptLineItemModels
        .filter()
        .typeEqualTo(LineItemType.item)
        .findAll();
    final txs = await _isar.transactionModels.where().findAll();
    final txById = {for (final tx in txs) tx.id: tx};

    final matched = <({
      ReceiptLineItemModel item,
      TransactionModel? tx,
      String groupName,
      DateTime date,
    })>[];

    for (final item in allItems) {
      if (!ProductGroupingService.isLikelyProductDescription(item.description)) {
        continue;
      }
      final tx = txById[item.transactionId];
      final date = tx?.date ?? item.createdAt;
      if (!_matchesTimeframe(date, lower, now)) continue;

      final meta = _barcodeService.getLineItemMetadata(item.id);
      final groupName = _groupingService.groupFor(
        item.description,
        rawDescription: meta?.rawDescription,
      );
      final matchesDesc = item.description.toLowerCase().contains(term);
      final matchesRaw =
          meta?.rawDescription?.toLowerCase().contains(term) ?? false;
      final matchesGroup = groupName.toLowerCase().contains(term);
      if (matchesDesc || matchesRaw || matchesGroup) {
        matched.add((
          item: item,
          tx: tx,
          groupName: groupName,
          date: date,
        ));
      }
    }

    matched.sort((a, b) => b.date.compareTo(a.date));
    final tfLabel = _timeframeLabel(lower);

    if (matched.isEmpty) {
      return AssistantReply(
        text:
            'I did not find any saved receipt line items matching "$term" ($tfLabel).',
        actions: const [
          AssistantAction(
              label: 'Open Product Lists', routeOrAction: 'action:products'),
        ],
      );
    }

    final total = matched.fold<double>(0.0, (s, e) => s + e.item.amount);
    final stores = <String>{
      for (final m in matched) m.tx?.merchantName ?? 'Receipt',
    }.toList()
      ..sort();
    final displayTerm = matched
            .every((m) => m.groupName.toLowerCase() == matched.first.groupName.toLowerCase())
        ? matched.first.groupName
        : term;

    final buf = StringBuffer(
      'Found **${matched.length}** purchase(s) for **$displayTerm** ($tfLabel) '
      'across ${stores.join(', ')} totaling **$currencySymbol${total.toStringAsFixed(2)}**:\n',
    );
    for (final entry in matched.take(8)) {
      final where = entry.tx != null
          ? '${entry.tx!.merchantName} (${DateFormat.MMMd().format(entry.tx!.date)})'
          : 'Receipt';
      buf.writeln(
          '• ${entry.item.description} — $currencySymbol${entry.item.amount.toStringAsFixed(2)} at $where');
    }
    return AssistantReply(
      text: buf.toString().trim(),
      actions: const [
        AssistantAction(label: 'Open Product Lists', routeOrAction: 'action:products'),
        AssistantAction(label: 'View Transactions', routeOrAction: '/transactions'),
      ],
    );
  }

  Future<AssistantReply> _buildReconciliationReport(
    String currencySymbol,
  ) async {
    final all = await _isar.transactionModels.where().sortByDateDesc().findAll();
    final links = _reconciliationService.getAllLinksByTxId();

    var reconciledCount = 0;
    var bankOnlyCount = 0;
    var receiptOnlyCount = 0;
    final sampleLines = <String>[];

    for (final tx in all) {
      final link = links[tx.id];
      final isBank = _reconciliationService.isStatementTransaction(tx, link);
      final isReceipt = _reconciliationService.isReceiptTransaction(tx, link);
      if (isBank && isReceipt) {
        reconciledCount++;
        if (sampleLines.length < 4) {
          sampleLines.add(
              '• ${tx.merchantName} ($currencySymbol${tx.amount.toStringAsFixed(2)}, ${DateFormat.MMMd().format(tx.date)})');
        }
      } else if (isBank) {
        bankOnlyCount++;
      } else if (isReceipt) {
        receiptOnlyCount++;
      }
    }

    final buf = StringBuffer(
      'Reconciliation summary:\n'
      '• **Reconciled (Receipt + Bank Statement)**: $reconciledCount\n'
      '• Receipt-only (waiting for bank statement link): $receiptOnlyCount\n'
      '• Bank-statement-only (no receipt attached): $bankOnlyCount',
    );
    if (sampleLines.isNotEmpty) {
      buf.writeln('\n\nReconciled purchases:');
      for (final l in sampleLines) {
        buf.writeln(l);
      }
    }
    return AssistantReply(
      text: buf.toString().trim(),
      actions: const [
        AssistantAction(label: 'Scan Receipt', routeOrAction: 'action:scan_receipt'),
        AssistantAction(label: 'Import Statement', routeOrAction: 'action:import_statement'),
      ],
    );
  }

  Future<AssistantReply?> _tryHandleAddOrUpdateIncomeOrGain(
    String input,
    String lower,
    String currencySymbol,
  ) async {
    final isLivingExpenseSet = _matchesAny(lower, [
      'living expense',
      'living expenses',
      'monthly expense',
      'monthly expenses',
      'monthly cost',
      'monthly costs',
    ]) &&
        _matchesAny(lower, ['set ', 'my ', 'update ', 'add ', 'are ', 'is ']);

    if (isLivingExpenseSet) {
      final amtMatch =
          RegExp(r'\$?\s*(\d[\d,]*(?:\.\d{1,2})?)').firstMatch(input);
      if (amtMatch == null) return null;
      final amt = double.tryParse(amtMatch.group(1)!.replaceAll(',', ''));
      if (amt == null || amt < 0) return null;
      await _accountsDebtService.setMonthlyLivingExpenses(amt);
      final rec = _accountsDebtService.buildRecommendation();
      final summary = rec.summary;
      final timeline = summary.totalDebt > 0
          ? '\n• Predicted debt power: **+$currencySymbol${rec.incomeExtraMonthlyUsed.toStringAsFixed(0)}/mo** '
              '-> debt-free in **${rec.activePlan.hitMaxHorizon ? '600+ mo' : '${rec.activePlan.monthsToDebtFree} month(s)'}**'
          : '';
      return AssistantReply(
        text:
            'Set monthly living expenses to **$currencySymbol${amt.toStringAsFixed(2)}/mo**.\n'
            '• Net surplus: **${summary.monthlyNetSurplus >= 0 ? '+' : '-'}$currencySymbol${summary.monthlyNetSurplus.abs().toStringAsFixed(2)}/mo**$timeline',
        actions: const [
          AssistantAction(
            label: 'Open Debt Planner',
            routeOrAction: 'action:accounts_debt',
          ),
        ],
      );
    }

    final isAction = _matchesAny(lower, [
      'add ',
      'log ',
      'record ',
      'save ',
      'set ',
      'earned ',
      'made ',
      'got ',
      'received ',
    ]);
    if (!isAction) return null;
    if (_matchesAny(lower, [
      'add expense',
      'log expense',
      'add transaction',
      'subscription',
      'budget',
      'credit card',
      'checking',
      'savings',
      'loan',
      'mortgage',
    ])) {
      return null;
    }

    final mentionsIncomeOrGain = _matchesAny(lower, [
      'income',
      'salary',
      'paycheck',
      'wage',
      'wages',
      'freelance',
      'side hustle',
      'dividend',
      'dividends',
      'capital gain',
      'stock gain',
      'crypto gain',
      'investment gain',
      'gain',
      'gains',
      'profit',
      'bonus',
      'tax refund',
      'windfall',
      'rental',
    ]);
    if (!mentionsIncomeOrGain) return null;

    final amtMatch = RegExp(r'\$?\s*(\d[\d,]*(?:\.\d{1,2})?)').firstMatch(input);
    if (amtMatch == null) return null;
    final amount = double.tryParse(amtMatch.group(1)!.replaceAll(',', ''));
    if (amount == null || amount <= 0) return null;

    final kind = IncomeSourceKind.fromName(lower);
    var frequency = IncomeFrequency.monthly;
    if (RegExp(r'\b(bi-?weekly|every 2 weeks|every two weeks)\b',
            caseSensitive: false)
        .hasMatch(lower)) {
      frequency = IncomeFrequency.biweekly;
    } else if (RegExp(r'\b(weekly|per week|/wk|/week)\b', caseSensitive: false)
        .hasMatch(lower)) {
      frequency = IncomeFrequency.weekly;
    } else if (RegExp(r'\b(semi-?monthly|twice a month)\b',
            caseSensitive: false)
        .hasMatch(lower)) {
      frequency = IncomeFrequency.semiMonthly;
    } else if (RegExp(r'\b(quarterly|per quarter)\b', caseSensitive: false)
        .hasMatch(lower)) {
      frequency = IncomeFrequency.quarterly;
    } else if (RegExp(r'\b(annual|annually|yearly|per year|/yr)\b',
            caseSensitive: false)
        .hasMatch(lower)) {
      frequency = IncomeFrequency.annual;
    } else if (RegExp(r'\b(one-?time|lump\s*sum|once)\b', caseSensitive: false)
            .hasMatch(lower) ||
        (kind.isGain &&
            !RegExp(r'\b(monthly|per month|/mo|weekly|biweekly|quarterly|annual|yearly)\b',
                    caseSensitive: false)
                .hasMatch(lower))) {
      frequency = IncomeFrequency.oneTime;
    }

    var ownerName = 'Me';
    final possessive =
        RegExp(r"\b([A-Za-z][A-Za-z0-9_-]{1,20})'s\b").firstMatch(input);
    if (possessive != null) {
      ownerName = _titleCaseWord(possessive.group(1)!);
    } else if (RegExp(r'\b(spouse|wife|husband)\b', caseSensitive: false)
        .hasMatch(lower)) {
      ownerName = 'Spouse';
    }

    var sourceName = input
        .replaceFirst(amtMatch.group(0)!, ' ')
        .replaceAll(
          RegExp(
            r"\b(add|log|record|save|set|earned|made|got|received|my|a|an|the|of|to|for|as|weekly|bi-?weekly|monthly|per\s+month|/mo|quarterly|annual|yearly|one-?time)\b",
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r"\b[A-Za-z0-9_-]+'s\b"), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    sourceName = _stripTrailingPunctuation(sourceName);
    if (sourceName.isEmpty) {
      sourceName = kind.label;
    } else {
      sourceName = sourceName
          .split(' ')
          .where((w) => w.isNotEmpty)
          .map(_titleCaseWord)
          .join(' ');
    }

    final saved = await _accountsDebtService.upsertIncomeOrGain(
      ownerName: ownerName,
      sourceName: sourceName,
      kind: kind,
      amount: amount,
      frequency: frequency,
    );

    final rec = _accountsDebtService.buildRecommendation();
    final summary = rec.summary;
    final monthlyNote = saved.isOneTime
        ? 'one-time gain'
        : '${saved.frequency.label.toLowerCase()} (~$currencySymbol${saved.monthlyEquivalent.toStringAsFixed(0)}/mo)';

    final buf = StringBuffer(
      'Saved **${saved.displayLabel}** (${saved.kind.label}): '
      '**$currencySymbol${saved.amount.toStringAsFixed(2)}** ($monthlyNote).\n',
    );
    if (summary.totalDebt > 0) {
      final dateStr = rec.activePlan.estimatedPayoffDate != null
          ? DateFormat.yMMM().format(rec.activePlan.estimatedPayoffDate!)
          : '600+ mo';
      buf.writeln(
        '• Recurring income: **$currencySymbol${summary.recurringMonthlyIncome.toStringAsFixed(0)}/mo**'
        '${summary.oneTimeGainsTotal > 0 ? ' • One-time gains: **$currencySymbol${summary.oneTimeGainsTotal.toStringAsFixed(0)}**' : ''}',
      );
      buf.writeln(
        '• Predicted payoff (${rec.activePlan.strategy.label}): '
        '**${rec.activePlan.hitMaxHorizon ? '600+ mo' : '${rec.activePlan.monthsToDebtFree} month(s)'}** '
        '(est. **$dateStr**), saving **$currencySymbol${rec.activePlan.interestSavedVsMinimum.toStringAsFixed(0)}** in interest!',
      );
    }

    return AssistantReply(
      text: buf.toString().trim(),
      actions: const [
        AssistantAction(
          label: 'Open Debt Planner',
          routeOrAction: 'action:accounts_debt',
        ),
      ],
    );
  }

  Future<AssistantReply?> _tryHandleAddOrUpdateAccount(
    String input,
    String lower,
    String currencySymbol,
  ) async {
    final isAction = _matchesAny(lower, [
      'add ',
      'update ',
      'set ',
      'track ',
      'record ',
      'log ',
      'save ',
    ]);
    if (!isAction) return null;
    if (_matchesAny(lower, [
      'add expense',
      'log expense',
      'add transaction',
      'subscription',
      'budget',
      'income',
      'salary',
      'capital gain',
      'stock gain',
      'dividend',
      'bonus',
    ])) {
      return null;
    }

    final mentionsAccount = _matchesAny(lower, [
      'checking',
      'savings',
      'bank account',
      'account',
      'balance',
      'credit card',
      'visa',
      'mastercard',
      'amex',
      'discover',
      'card',
      'loan',
      'mortgage',
      'line of credit',
      'heloc',
      'debt',
      'apr',
    ]);
    if (!mentionsAccount) return null;

    double? apr;
    final aprRegex = RegExp(
      r'(?:at\s+)?(\d{1,2}(?:\.\d{1,2})?)\s*%\s*(?:apr)?|\bapr\s*(?:of|at|is|:)?\s*(\d{1,2}(?:\.\d{1,2})?)\s*%?',
      caseSensitive: false,
    );
    var cleaned = input;
    final aprMatch = aprRegex.firstMatch(cleaned);
    if (aprMatch != null) {
      apr = double.tryParse(aprMatch.group(1) ?? aprMatch.group(2) ?? '');
      cleaned = cleaned.replaceFirst(aprMatch.group(0)!, ' ');
    }

    double? minPay;
    final minRegex = RegExp(
      r'\b(?:min(?:imum)?(?:\s+monthly)?(?:\s+payment)?(?:\s+(?:is|of|at))?)\s*\$?\s*(\d[\d,]*(?:\.\d{1,2})?)',
      caseSensitive: false,
    );
    final minMatch = minRegex.firstMatch(cleaned);
    if (minMatch != null) {
      minPay = double.tryParse(minMatch.group(1)!.replaceAll(',', ''));
      cleaned = cleaned.replaceFirst(minMatch.group(0)!, ' ');
    }

    double? creditLimit;
    final limitRegex = RegExp(
      r'\b(?:credit\s+limit|limit)(?:\s+(?:of|is|at))?\s*\$?\s*(\d[\d,]*(?:\.\d{1,2})?)',
      caseSensitive: false,
    );
    final limitMatch = limitRegex.firstMatch(cleaned);
    if (limitMatch != null) {
      creditLimit = double.tryParse(limitMatch.group(1)!.replaceAll(',', ''));
      cleaned = cleaned.replaceFirst(limitMatch.group(0)!, ' ');
    }

    final balMatch = RegExp(
      r'\$?\s*(\d[\d,]*(?:\.\d{1,2})?)',
    ).firstMatch(cleaned);
    if (balMatch == null) return null;
    final balance = double.tryParse(balMatch.group(1)!.replaceAll(',', ''));
    if (balance == null || balance < 0) return null;
    cleaned = cleaned.replaceFirst(balMatch.group(0)!, ' ');

    var ownerName = 'Me';
    var relation = 'Self';
    final possessiveMatch = RegExp(
      r"\b([A-Za-z][A-Za-z0-9_-]{1,20})'s\b",
      caseSensitive: false,
    ).firstMatch(cleaned);
    final forPersonMatch = RegExp(
      r'\b(?:for|owned\s+by)\s+([A-Za-z][A-Za-z0-9_-]{1,20})\b',
      caseSensitive: false,
    ).firstMatch(cleaned);

    if (possessiveMatch != null) {
      ownerName = _titleCaseWord(possessiveMatch.group(1)!);
      cleaned = cleaned.replaceFirst(possessiveMatch.group(0)!, ' ');
    } else if (forPersonMatch != null) {
      ownerName = _titleCaseWord(forPersonMatch.group(1)!);
      cleaned = cleaned.replaceFirst(forPersonMatch.group(0)!, ' ');
    } else if (RegExp(r'\b(spouse|wife|husband|partner)\b',
            caseSensitive: false)
        .hasMatch(lower)) {
      ownerName = 'Spouse';
      relation = 'Spouse';
    } else if (RegExp(r'\bmom\b', caseSensitive: false).hasMatch(lower)) {
      ownerName = 'Mom';
      relation = 'Parent';
    } else if (RegExp(r'\bdad\b', caseSensitive: false).hasMatch(lower)) {
      ownerName = 'Dad';
      relation = 'Parent';
    }

    if (ownerName.toLowerCase() == 'mom' || ownerName.toLowerCase() == 'dad') {
      relation = 'Parent';
    } else if (ownerName.toLowerCase() == 'spouse' ||
        lower.contains('wife') ||
        lower.contains('husband')) {
      relation = 'Spouse';
    } else if (ownerName.toLowerCase() != 'me') {
      relation = 'Family';
    }

    var accountName = cleaned
        .replaceAll(
          RegExp(
            r'\b(add|update|set|track|record|log|save|my|the|a|an|with|balance|of|to|at|for|debt|owed|owing)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    accountName = _stripTrailingPunctuation(accountName);

    final inferredType = FinancialAccountType.fromName(
      '${accountName.isEmpty ? '' : '$accountName '}$lower',
    );
    if (accountName.isEmpty) {
      accountName = inferredType.label;
    } else {
      accountName = accountName
          .split(' ')
          .where((w) => w.isNotEmpty)
          .map(_titleCaseWord)
          .join(' ');
    }

    final isExplicitUpdate =
        lower.startsWith('update ') || lower.startsWith('set ');
    final existing = _accountsDebtService.findBestMatch(
      query: accountName,
      ownerName: ownerName,
    );

    if (isExplicitUpdate && existing != null) {
      final updated = await _accountsDebtService.updateBalanceAndApr(
        id: existing.id,
        balance: balance,
        aprPercent: apr,
        minMonthlyPayment: minPay,
        creditLimit: creditLimit,
      );
      if (updated != null) {
        return _formatAccountSavedReply(updated, currencySymbol, isUpdate: true);
      }
    }

    final saved = await _accountsDebtService.upsertAccount(
      id: existing?.id,
      ownerName: ownerName,
      ownerRelation: existing?.ownerRelation ?? relation,
      accountName: existing?.accountName ?? accountName,
      type: existing?.type ?? inferredType,
      balance: balance,
      aprPercent: apr ?? existing?.aprPercent ?? 0.0,
      minMonthlyPayment: minPay ?? existing?.minMonthlyPayment,
      creditLimit: creditLimit ?? existing?.creditLimit,
    );
    return _formatAccountSavedReply(
      saved,
      currencySymbol,
      isUpdate: existing != null,
    );
  }

  AssistantReply _formatAccountSavedReply(
    FinancialAccount saved,
    String currencySymbol, {
    required bool isUpdate,
  }) {
    final rec = _accountsDebtService.buildRecommendation(
      ownerFilter:
          saved.ownerName.toLowerCase() == 'me' ? null : saved.ownerName,
    );
    final verb = isUpdate ? 'Updated' : 'Saved';
    final aprNote = saved.isDebt
        ? ' at **${saved.aprPercent.toStringAsFixed(2)}% APR** (~$currencySymbol${saved.monthlyInterestCost.toStringAsFixed(2)}/mo interest)'
        : '';
    final summaryNote = rec.summary.totalDebt > 0
        ? '\n• Total debt (${rec.summary.ownerFilter ?? 'Household'}): '
            '**$currencySymbol${rec.summary.totalDebt.toStringAsFixed(2)}** '
            '(${rec.summary.weightedApr.toStringAsFixed(2)}% weighted APR)'
            '\n• Top payoff target: **${rec.headline}**'
        : '';
    return AssistantReply(
      text: '$verb **${saved.displayLabel}** (${saved.type.label}): '
          '**$currencySymbol${saved.balance.toStringAsFixed(2)}**$aprNote.$summaryNote',
      actions: const [
        AssistantAction(
          label: 'Open Debt Planner',
          routeOrAction: 'action:accounts_debt',
        ),
      ],
    );
  }

  AssistantReply? _tryHandleDebtAndPayoffQuery(
    String input,
    String lower,
    String currencySymbol,
  ) {
    final matchesDebt = _matchesAny(lower, [
      'debt',
      'apr',
      'pay off',
      'payoff',
      'avalanche',
      'snowball',
      'interest rate',
      'interest cost',
      'bank balance',
      'checking',
      'savings',
      'net worth',
      'net position',
      'owe',
      'accounts',
      'credit card',
      'when will i be debt',
      'how long to pay',
      'predict',
      'gains',
    ]);
    if (!matchesDebt) return null;

    final owners = _accountsDebtService.getOwners();
    String? ownerFilter;
    for (final owner in owners) {
      if (owner.toLowerCase() == 'me') continue;
      if (RegExp(r'\b' + RegExp.escape(owner.toLowerCase()) + r'\b')
          .hasMatch(lower)) {
        ownerFilter = owner;
        break;
      }
    }

    final wantsHousehold = _matchesAny(lower, [
      'family',
      'household',
      'everyone',
      'combined',
      'all of us',
      'we ',
    ]);
    final wantsOnlyMe = _matchesAny(lower, [
      'only my',
      'just my',
      'for me',
      'me only',
    ]);
    if (ownerFilter == null &&
        !wantsHousehold &&
        owners.any((o) => o.toLowerCase() == 'me') &&
        owners.length > 1 &&
        (wantsOnlyMe || RegExp(r'\b(my|i)\b').hasMatch(lower))) {
      final meSummary = _accountsDebtService.summarize(ownerFilter: 'Me');
      if (wantsOnlyMe || meSummary.totalDebt > 0) {
        ownerFilter = 'Me';
      }
    }

    var strategy = PayoffStrategy.avalanche;
    if (lower.contains('snowball')) {
      strategy = PayoffStrategy.snowball;
    } else if (lower.contains('cash flow') || lower.contains('cashflow')) {
      strategy = PayoffStrategy.cashFlowIndex;
    }

    var extraMonthly = 0.0;
    final extraMatch = RegExp(
      r'(?:extra|additional|more)\s+\$?\s*(\d[\d,]*(?:\.\d{1,2})?)',
      caseSensitive: false,
    ).firstMatch(input);
    if (extraMatch != null) {
      extraMonthly =
          double.tryParse(extraMatch.group(1)!.replaceAll(',', '')) ?? 0.0;
    }

    final useCash = _matchesAny(lower, [
      'use cash',
      'from checking',
      'from savings',
      'excess cash',
    ]);

    final rec = _accountsDebtService.buildRecommendation(
      ownerFilter: ownerFilter,
      strategy: strategy,
      extraMonthlyPayment: extraMonthly,
      useExcessCash: useCash,
    );
    final summary = rec.summary;

    if (summary.accounts.isEmpty) {
      return const AssistantReply(
        text: 'No bank accounts or debts are saved yet.\n'
            'Tell me e.g. `Add my Chase checking balance \$3,500` or '
            "`Add Sarah's Visa card \$2,400 at 24.9% APR`, or open the Accounts & Debt Planner.",
        actions: [
          AssistantAction(
            label: 'Open Debt Planner',
            routeOrAction: 'action:accounts_debt',
          ),
        ],
      );
    }

    final scopeLabel = ownerFilter ?? 'Household';
    final buf = StringBuffer(
      '**$scopeLabel Accounts & Debt Summary:**\n'
      '• Cash balance: **$currencySymbol${summary.totalCash.toStringAsFixed(2)}**\n'
      '• Total debt: **$currencySymbol${summary.totalDebt.toStringAsFixed(2)}**\n'
      '• Weighted APR: **${summary.weightedApr.toStringAsFixed(2)}%** '
      '(~$currencySymbol${summary.monthlyInterestCost.toStringAsFixed(2)}/mo interest)\n',
    );
    if (summary.hasIncomeOrGains) {
      buf.writeln(
        '• Recurring income: **$currencySymbol${summary.recurringMonthlyIncome.toStringAsFixed(2)}/mo**'
        '${summary.oneTimeGainsTotal > 0 ? ' • One-time gains: **$currencySymbol${summary.oneTimeGainsTotal.toStringAsFixed(2)}**' : ''}'
        '${summary.monthlyLivingExpenses > 0 ? ' • Expenses: **$currencySymbol${summary.monthlyLivingExpenses.toStringAsFixed(2)}/mo**' : ''}',
      );
      if (summary.totalDebt > 0) {
        final payoffDate = rec.activePlan.estimatedPayoffDate != null
            ? DateFormat.yMMM().format(rec.activePlan.estimatedPayoffDate!)
            : '600+ mo';
        buf.writeln(
          '• Payoff prediction: **${rec.activePlan.hitMaxHorizon ? '600+ mo' : '${rec.activePlan.monthsToDebtFree} month(s)'}** '
          '(est. **$payoffDate**) using +$currencySymbol${rec.incomeExtraMonthlyUsed.toStringAsFixed(0)}/mo from income'
          '${rec.oneTimeGainsApplied > 0 ? ' & $currencySymbol${rec.oneTimeGainsApplied.toStringAsFixed(0)} gains' : ''}',
        );
      }
    }
    if (rec.cashFlowWarning != null) {
      buf.writeln('• Note: ${rec.cashFlowWarning}');
    }

    if (ownerFilter == null && summary.people.length > 1) {
      buf.writeln('\nBy person:');
      for (final p in summary.people) {
        buf.writeln(
          '• ${p.ownerName} (${p.ownerRelation}): Cash $currencySymbol${p.cashBalance.toStringAsFixed(2)} • '
          'Debt $currencySymbol${p.totalDebt.toStringAsFixed(2)}'
          '${p.totalDebt > 0 ? ' (${p.weightedApr.toStringAsFixed(1)}% APR)' : ''}',
        );
      }
    }

    buf.writeln('\n**Recommendation (${strategy.label}):** ${rec.headline}');
    buf.writeln(rec.rationale);

    if (rec.activePlan.schedule.isNotEmpty) {
      buf.writeln('\nPayoff order:');
      for (final step in rec.activePlan.schedule.take(4)) {
        final mo = step.paidOffMonth == null
            ? '600+ mo'
            : step.paidOffMonth == 0
                ? 'paid now'
                : 'mo ${step.paidOffMonth}';
        buf.writeln(
          '${step.priorityOrder}. ${step.account.displayLabel}: '
          '$currencySymbol${step.account.balance.toStringAsFixed(2)} at '
          '${step.account.aprPercent.toStringAsFixed(2)}% APR ($mo)',
        );
      }
    }

    return AssistantReply(
      text: buf.toString().trim(),
      actions: const [
        AssistantAction(
          label: 'Open Debt Planner',
          routeOrAction: 'action:accounts_debt',
        ),
      ],
    );
  }

  String _titleCaseWord(String word) {
    if (word.isEmpty) return word;
    return word[0].toUpperCase() + word.substring(1).toLowerCase();
  }

  String _stripTrailingPunctuation(String s) {
    return s.trim().replaceAll(RegExp(r'[.!?\s]+$'), '');
  }

  bool _matchesAny(String lower, List<String> terms) {
    return terms.any((t) => lower.contains(t));
  }
}

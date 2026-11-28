import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/providers/navigation_provider.dart';
import 'package:pennypilot/src/presentation/screens/transactions/bank_statement_import_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/products_list_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/receipt_scan_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/split_settlements_sheet.dart';
import 'package:pennypilot/src/presentation/screens/transactions/transaction_details_screen.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/amount_display.dart';
import 'package:pennypilot/src/presentation/widgets/empty_state.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/presentation/widgets/transaction_card.dart';
import 'package:pennypilot/src/services/product_grouping_service.dart';

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  String _sortBy = 'date';
  String _typeFilter = 'all';
  int? _filterCategoryId;
  String _searchQuery = '';
  bool _isSearching = false;
  bool _showProductsView = false;
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool get _hasActiveFilters =>
      _sortBy != 'date' || _typeFilter != 'all' || _filterCategoryId != null;

  @override
  Widget build(BuildContext context) {
    final transactionsAsync = ref.watch(transactionsProvider);
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isIOS = AppTheme.isCupertinoPlatform(context);
    final bottomPad = 96 + MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      body: RefreshIndicator.adaptive(
        onRefresh: () async {
          ref.invalidate(transactionsProvider);
          await Future.delayed(const Duration(milliseconds: 400));
        },
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverAppBar(
              pinned: true,
              centerTitle: isIOS && !_isSearching,
              title: _isSearching
                  ? TextField(
                      controller: _searchController,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onTapOutside: (_) =>
                          FocusManager.instance.primaryFocus?.unfocus(),
                      decoration: InputDecoration(
                        hintText: l10n.searchHint,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: EdgeInsets.zero,
                      ),
                      onChanged: (value) =>
                          setState(() => _searchQuery = value),
                    )
                  : Text(l10n.transactions),
              actions: [
                IconButton(
                  icon: Icon(_isSearching ? Icons.close : Icons.search),
                  tooltip: _isSearching
                      ? MaterialLocalizations.of(context).closeButtonTooltip
                      : l10n.searchHint,
                  onPressed: () {
                    setState(() {
                      if (_isSearching) {
                        _isSearching = false;
                        _searchQuery = '';
                        _searchController.clear();
                      } else {
                        _isSearching = true;
                      }
                    });
                  },
                ),
                if (!_isSearching) ...[
                  IconButton(
                    icon: _hasActiveFilters
                        ? Badge(
                            child: Icon(
                              Icons.filter_list,
                              color: theme.colorScheme.primary,
                            ),
                          )
                        : const Icon(Icons.filter_list),
                    tooltip: l10n.filterAndSort,
                    onPressed: () => _showFilterSheet(context),
                  ),
                  if (isIOS)
                    IconButton(
                      icon: const Icon(Icons.add),
                      tooltip: 'Quick actions',
                      onPressed: () => showQuickActionsMenu(context, ref),
                    ),
                  AdaptiveMenu<String>(
                    tooltip: 'More options',
                    items: [
                      AdaptiveMenuItem(
                        value: 'insights',
                        label: l10n.insights,
                        materialIcon: Icons.insights_outlined,
                      ),
                      const AdaptiveMenuItem(
                        value: 'splits',
                        label: 'Bill Splits',
                        materialIcon: Icons.call_split,
                      ),
                      const AdaptiveMenuItem(
                        value: 'import',
                        label: 'Import Statement',
                        materialIcon: Icons.upload_file_outlined,
                      ),
                      AdaptiveMenuItem(
                        value: 'settings',
                        label: l10n.settings,
                        materialIcon: Icons.settings_outlined,
                      ),
                    ],
                    onSelected: (v) {
                      if (v == 'insights') context.push('/insights');
                      if (v == 'splits') {
                        AdaptiveSheet.show<void>(
                          context: context,
                          builder: (_) => const SplitSettlementsSheet(),
                        );
                      }
                      if (v == 'import') {
                        Navigator.of(context, rootNavigator: true).push(
                          MaterialPageRoute(
                            builder: (_) => const BankStatementImportScreen(),
                          ),
                        );
                      }
                      if (v == 'settings') context.push('/settings');
                    },
                  ),
                ],
              ],
            ),
            transactionsAsync.when(
              data: (transactions) {
                if (transactions.isEmpty) {
                  return SliverFillRemaining(
                    child: EmptyState(
                      icon: Icons.receipt_long_outlined,
                      title: l10n.noTransactionsYet,
                      message:
                          'Scan a receipt or add an entry to track spending locally.',
                      action: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          AdaptiveButton(
                            onPressed: () {
                              Navigator.of(context, rootNavigator: true).push(
                                MaterialPageRoute(
                                  builder: (_) => const ReceiptScanScreen(),
                                ),
                              );
                            },
                            icon: Icons.document_scanner_outlined,
                            label: l10n.scanReceipt,
                          ),
                          AdaptiveButton(
                            variant: AdaptiveButtonVariant.outlined,
                            onPressed: () {
                              Navigator.of(context, rootNavigator: true).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const BankStatementImportScreen(),
                                ),
                              );
                            },
                            icon: Icons.upload_file_outlined,
                            label: 'Import Statement',
                          ),
                        ],
                      ),
                    ),
                  );
                }

                final allLineItems =
                    ref.watch(allLineItemsProvider).valueOrNull ?? const [];
                final categories =
                    ref.watch(categoriesProvider).valueOrNull ?? const [];
                final catNames = {for (final c in categories) c.id: c.name};
                final barcodeService = ref.watch(barcodeProductServiceProvider);
                final recService =
                    ref.watch(transactionReconciliationServiceProvider);

                final itemsByTx = <int, List<ReceiptLineItemModel>>{};
                for (final li in allLineItems) {
                  if (li.type == LineItemType.item &&
                      ProductGroupingService.isLikelyProductDescription(
                          li.description)) {
                    itemsByTx.putIfAbsent(li.transactionId, () => []).add(li);
                  }
                }
                final totalProductCount = allLineItems
                    .where((li) =>
                        li.type == LineItemType.item &&
                        ProductGroupingService.isLikelyProductDescription(
                            li.description))
                    .length;

                final viewToggleSliver = SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: AdaptiveSegmentedControl<bool>(
                      values: const [false, true],
                      selected: _showProductsView,
                      labels: {
                        false: 'Transactions',
                        true: totalProductCount > 0
                            ? 'Products ($totalProductCount)'
                            : 'Products',
                      },
                      icons: const {
                        false: Icons.receipt_long_outlined,
                        true: Icons.shopping_bag_outlined,
                      },
                      onChanged: (v) => setState(() => _showProductsView = v),
                    ),
                  ),
                );

                if (_showProductsView) {
                  return SliverMainAxisGroup(
                    slivers: [
                      viewToggleSliver,
                      SliverFillRemaining(
                        child: ProductsListBody(
                          externalSearchQuery: _searchQuery,
                          showSearchBar: !_isSearching,
                        ),
                      ),
                    ],
                  );
                }

                var filteredTransactions = transactions.where((t) {
                  if (_filterCategoryId != null &&
                      t.categoryId != _filterCategoryId) {
                    return false;
                  }
                  switch (_typeFilter) {
                    case 'expenses':
                      if (t.kind != TransactionKind.expense) return false;
                      break;
                    case 'income':
                      if (t.kind != TransactionKind.income) return false;
                      break;
                    case 'transfers':
                      if (t.kind != TransactionKind.transfer) return false;
                      break;
                    case 'itemized':
                      if (!t.hasLineItems) return false;
                      break;
                    case 'linked':
                      final link = recService.getLink(t.id);
                      if (link?.isFullyReconciled != true) return false;
                      break;
                  }
                  return true;
                }).toList();

                if (_searchQuery.isNotEmpty) {
                  final query = _searchQuery.toLowerCase();
                  filteredTransactions = filteredTransactions.where((t) {
                    if (t.merchantName.toLowerCase().contains(query)) {
                      return true;
                    }
                    if (t.rawMerchantName?.toLowerCase().contains(query) ??
                        false) {
                      return true;
                    }
                    if (t.notes?.toLowerCase().contains(query) ?? false) {
                      return true;
                    }
                    final catName = t.categoryId != null
                        ? catNames[t.categoryId!]
                        : t.category;
                    if (catName?.toLowerCase().contains(query) ?? false) {
                      return true;
                    }
                    final lineList = itemsByTx[t.id];
                    if (lineList != null) {
                      for (final li in lineList) {
                        if (li.description.toLowerCase().contains(query)) {
                          return true;
                        }
                        final meta = barcodeService.getLineItemMetadata(li.id);
                        if (meta?.barcode?.contains(query) ?? false) {
                          return true;
                        }
                      }
                    }
                    return false;
                  }).toList();
                }

                filteredTransactions = List.from(filteredTransactions);
                switch (_sortBy) {
                  case 'amount':
                    filteredTransactions
                        .sort((a, b) => b.amount.compareTo(a.amount));
                    break;
                  case 'merchant':
                    filteredTransactions
                        .sort((a, b) => a.merchantName.compareTo(b.merchantName));
                    break;
                  case 'date':
                  default:
                    filteredTransactions
                        .sort((a, b) => b.date.compareTo(a.date));
                }

                return SliverMainAxisGroup(
                  slivers: [
                    viewToggleSliver,
                    if (_hasActiveFilters)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              if (_typeFilter != 'all')
                                InputChip(
                                  label: Text('Type: $_typeFilter'),
                                  onDeleted: () =>
                                      setState(() => _typeFilter = 'all'),
                                ),
                              if (_filterCategoryId != null)
                                InputChip(
                                  label: Text(
                                    catNames[_filterCategoryId!] ?? 'Category',
                                  ),
                                  onDeleted: () =>
                                      setState(() => _filterCategoryId = null),
                                ),
                              if (_sortBy != 'date')
                                InputChip(
                                  label: Text('Sort: $_sortBy'),
                                  onDeleted: () =>
                                      setState(() => _sortBy = 'date'),
                                ),
                            ],
                          ),
                        ),
                      ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                        child:
                            _buildRefinedSummary(context, filteredTransactions),
                      ),
                    ),
                    ..._buildGroupedList(
                      context,
                      filteredTransactions,
                      l10n,
                      itemsByTx,
                    ),
                    SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
                  ],
                );
              },
              loading: () =>
                  const SliverFillRemaining(child: LoadingState()),
              error: (error, stack) => SliverFillRemaining(
                child: ErrorState(
                  title: l10n.failedToLoad,
                  message: error.toString(),
                  onRetry: () => ref.refresh(transactionsProvider),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildGroupedList(
    BuildContext context,
    List<TransactionModel> transactions,
    AppLocalizations l10n,
    Map<int, List<ReceiptLineItemModel>> itemsByTx,
  ) {
    if (transactions.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.filter_alt_off_outlined,
            title: l10n.noMatches,
            message: l10n.tryAdjustingFilters,
            action: TextButton(
              onPressed: () => setState(() {
                _sortBy = 'date';
                _typeFilter = 'all';
                _filterCategoryId = null;
                _searchQuery = '';
                _searchController.clear();
              }),
              child: Text(l10n.clearFilters),
            ),
          ),
        ),
      ];
    }

    if (_sortBy != 'date') {
      return [
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) => _buildTransactionItem(
              transactions[index],
              itemsByTx[transactions[index].id] ?? const [],
            ),
            childCount: transactions.length,
          ),
        ),
      ];
    }

    final groups = <DateTime, List<TransactionModel>>{};
    for (final t in transactions) {
      final date = DateTime(t.date.year, t.date.month, t.date.day);
      groups.putIfAbsent(date, () => []).add(t);
    }

    final sortedDates = groups.keys.toList()..sort((a, b) => b.compareTo(a));

    return sortedDates.map((date) {
      return SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
              child: Text(
                _formatHeaderDate(date, l10n),
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
          ),
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final tx = groups[date]![index];
                return _buildTransactionItem(tx, itemsByTx[tx.id] ?? const []);
              },
              childCount: groups[date]!.length,
            ),
          ),
        ],
      );
    }).toList();
  }

  Widget _buildTransactionItem(
    TransactionModel transaction,
    List<ReceiptLineItemModel> lineItems,
  ) {
    final isReconciled = ref
            .read(transactionReconciliationServiceProvider)
            .getLink(transaction.id)
            ?.isFullyReconciled ==
        true;
    return TransactionCard(
      transaction: transaction,
      showConfidence: true,
      expandable: true,
      isReconciled: isReconciled,
      lineItems: lineItems,
      onTap: () {
        Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute(
            builder: (_) => TransactionDetailsScreen(
              transaction: transaction,
            ),
          ),
        );
      },
    );
  }

  String _formatHeaderDate(DateTime date, AppLocalizations l10n) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));

    if (date == today) return l10n.today;
    if (date == yesterday) return l10n.yesterday;

    if (date.year == now.year) {
      return DateFormat('EEEE, MMMM d').format(date);
    }
    return DateFormat('MMMM d, y').format(date);
  }

  Widget _buildRefinedSummary(
    BuildContext context,
    List<TransactionModel> transactions,
  ) {
    final flows = _calculateMonthlyFlows(transactions);
    final theme = Theme.of(context);
    final fin = FinancialColors.of(context);
    final l10n = AppLocalizations.of(context)!;

    return SurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(
              child: _summaryColumn(
                context,
                l10n.income,
                flows['income']!,
                fin.positive,
              ),
            ),
            const VerticalDivider(width: 16),
            Expanded(
              child: _summaryColumn(
                context,
                l10n.expenses,
                flows['expense']!,
                theme.colorScheme.onSurface,
              ),
            ),
            const VerticalDivider(width: 16),
            Expanded(
              child: _summaryColumn(
                context,
                l10n.net,
                flows['net']!,
                flows['net']! >= 0 ? fin.positive : fin.negative,
                showSign: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryColumn(
    BuildContext context,
    String label,
    double amount,
    Color color, {
    bool showSign = false,
  }) {
    final theme = Theme.of(context);
    final appCurrency = ref.watch(appStateProvider).currencyCode;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        AmountDisplay(
          amount: amount,
          currency: appCurrency,
          showSign: showSign,
          style: AppTheme.tabularStyle(
            theme.textTheme.titleSmall,
            color: color,
          ),
        ),
      ],
    );
  }

  Map<String, double> _calculateMonthlyFlows(List<TransactionModel> transactions) {
    final now = DateTime.now();
    final baseCurrency = ref.read(appStateProvider).currencyCode;
    final currencyService = ref.read(currencyApiServiceProvider);

    double income = 0;
    double expense = 0;

    for (final t in transactions) {
      if (t.kind == TransactionKind.transfer) continue;
      if (t.date.year == now.year && t.date.month == now.month) {
        final amt = currencyService.convertToTarget(
          t.amount,
          fromCurrency: t.currency,
          toCurrency: baseCurrency,
        );
        if (t.kind == TransactionKind.income) {
          income += amt;
        } else {
          expense += amt;
        }
      }
    }

    return {
      'income': income,
      'expense': expense,
      'net': income - expense,
    };
  }

  void _showFilterSheet(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final categories = ref.read(categoriesProvider).valueOrNull ?? const [];
    final theme = Theme.of(context);

    AdaptiveSheet.show<void>(
      context: context,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.filterAndSort, style: theme.textTheme.titleLarge),
                const SizedBox(height: 16),
                Text('Sort By', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text(l10n.date),
                      selected: _sortBy == 'date',
                      onSelected: (_) {
                        setState(() => _sortBy = 'date');
                        setSheetState(() {});
                      },
                    ),
                    ChoiceChip(
                      label: Text(l10n.amount),
                      selected: _sortBy == 'amount',
                      onSelected: (_) {
                        setState(() => _sortBy = 'amount');
                        setSheetState(() {});
                      },
                    ),
                    ChoiceChip(
                      label: Text(l10n.merchant),
                      selected: _sortBy == 'merchant',
                      onSelected: (_) {
                        setState(() => _sortBy = 'merchant');
                        setSheetState(() {});
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text('Type', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final opt in const [
                      ('all', 'All'),
                      ('expenses', 'Expenses'),
                      ('income', 'Income'),
                      ('transfers', 'Transfers & Debt Payments'),
                      ('itemized', 'Itemized Receipts'),
                      ('linked', 'Bank + Receipt Linked'),
                    ])
                      ChoiceChip(
                        label: Text(opt.$2),
                        selected: _typeFilter == opt.$1,
                        onSelected: (_) {
                          setState(() => _typeFilter = opt.$1);
                          setSheetState(() {});
                        },
                      ),
                  ],
                ),
                if (categories.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text('Category', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('All Categories'),
                        selected: _filterCategoryId == null,
                        onSelected: (_) {
                          setState(() => _filterCategoryId = null);
                          setSheetState(() {});
                        },
                      ),
                      ...categories.map(
                        (cat) => ChoiceChip(
                          label: Text(cat.name),
                          selected: _filterCategoryId == cat.id,
                          onSelected: (_) {
                            setState(() => _filterCategoryId = cat.id);
                            setSheetState(() {});
                          },
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    AdaptiveButton(
                      variant: AdaptiveButtonVariant.text,
                      label: l10n.reset,
                      onPressed: () {
                        setState(() {
                          _sortBy = 'date';
                          _typeFilter = 'all';
                          _filterCategoryId = null;
                        });
                        Navigator.pop(sheetCtx);
                      },
                    ),
                    AdaptiveButton(
                      label: l10n.apply,
                      onPressed: () => Navigator.pop(sheetCtx),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

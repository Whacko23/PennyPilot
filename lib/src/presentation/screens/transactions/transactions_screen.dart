import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pennypilot/src/presentation/widgets/transaction_card.dart';
import 'package:pennypilot/src/presentation/widgets/empty_state.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
import 'package:pennypilot/src/presentation/screens/transactions/receipt_scan_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/bank_statement_import_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/products_list_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/split_settlements_sheet.dart';
import 'package:pennypilot/src/presentation/screens/transactions/transaction_details_screen.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/services/product_grouping_service.dart';

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  String _sortBy = 'date'; // 'date', 'amount', 'merchant'
  String _typeFilter = 'all'; // 'all', 'expenses', 'income', 'itemized', 'linked'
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

  @override
  Widget build(BuildContext context) {
    final transactionsAsync = ref.watch(transactionsProvider);
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(transactionsProvider);
          await Future.delayed(const Duration(milliseconds: 500));
        },
        child: CustomScrollView(
        slivers: [
          SliverAppBar.large(
            title: _isSearching
                ? TextField(
                    controller: _searchController,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: l10n.searchHint,
                      border: InputBorder.none,
                      filled: false,
                    ),
                    onChanged: (value) => setState(() => _searchQuery = value),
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
                  icon: const Icon(Icons.insights_outlined),
                  tooltip: l10n.insights,
                  onPressed: () => context.push('/insights'),
                ),
                IconButton(
                  icon: const Icon(Icons.call_split),
                  tooltip: 'Bill Splits',
                  onPressed: () {
                    showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      builder: (_) => const SplitSettlementsSheet(),
                    );
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.account_balance_outlined),
                  tooltip: 'Import Bank Statement',
                  onPressed: () {
                    Navigator.of(context, rootNavigator: true).push(
                      MaterialPageRoute(
                        builder: (_) => const BankStatementImportScreen(),
                      ),
                    );
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.filter_list),
                  tooltip: l10n.filterAndSort,
                  onPressed: () => _showFilterSheet(context),
                ),
                IconButton(
                  icon: const Icon(Icons.settings_outlined),
                  tooltip: l10n.settings,
                  onPressed: () => context.push('/settings'),
                ),
              ],
            ],
          ),
          transactionsAsync.when(
            data: (transactions) {
              if (transactions.isEmpty) {
                return SliverFillRemaining(
                  child: EmptyState(
                    icon: Icons.receipt_long,
                    title: l10n.noTransactionsYet,
                    message:
                        'Scan a receipt or add an entry to get started locally.',
                    action: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        FilledButton.icon(
                          onPressed: () {
                            Navigator.of(context, rootNavigator: true).push(
                              MaterialPageRoute(
                                builder: (_) => const ReceiptScanScreen(),
                              ),
                            );
                          },
                          icon: const Icon(Icons.document_scanner),
                          label: Text(l10n.scanReceipt),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(context, rootNavigator: true).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    const BankStatementImportScreen(),
                              ),
                            );
                          },
                          icon: const Icon(Icons.account_balance_outlined),
                          label: const Text('Import Statement'),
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
                  child: SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      const ButtonSegment<bool>(
                        value: false,
                        icon: Icon(Icons.receipt_long_outlined, size: 16),
                        label: Text('Transactions'),
                      ),
                      ButtonSegment<bool>(
                        value: true,
                        icon: const Icon(Icons.shopping_bag_outlined, size: 16),
                        label: Text(
                          totalProductCount > 0
                              ? 'Products ($totalProductCount)'
                              : 'Products',
                        ),
                      ),
                    ],
                    selected: {_showProductsView},
                    onSelectionChanged: (sel) =>
                        setState(() => _showProductsView = sel.first),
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
                  if (t.merchantName.toLowerCase().contains(query)) return true;
                  if (t.rawMerchantName?.toLowerCase().contains(query) ?? false) {
                    return true;
                  }
                  if (t.notes?.toLowerCase().contains(query) ?? false) return true;
                  final catName =
                      t.categoryId != null ? catNames[t.categoryId!] : t.category;
                  if (catName?.toLowerCase().contains(query) ?? false) return true;

                  final lineList = itemsByTx[t.id];
                  if (lineList != null) {
                    for (final li in lineList) {
                      if (li.description.toLowerCase().contains(query)) return true;
                      final meta = barcodeService.getLineItemMetadata(li.id);
                      if (meta?.barcode?.contains(query) ?? false) return true;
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
                  filteredTransactions.sort((a, b) => b.date.compareTo(a.date));
              }

              return SliverMainAxisGroup(
                slivers: [
                  viewToggleSliver,
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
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
                  const SliverToBoxAdapter(child: SizedBox(height: 100)),
                ],
              );
            },
            loading: () => const SliverFillRemaining(
                child: Center(child: CircularProgressIndicator())),
            error: (error, stack) => SliverFillRemaining(
              child: Center(child: Text(error.toString())),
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
            icon: Icons.filter_alt_off,
            title: l10n.noMatches,
            message: l10n.tryAdjustingFilters,
            action: TextButton(
              onPressed: () => setState(() {
                _sortBy = 'date';
                _typeFilter = 'all';
                _filterCategoryId = null;
              }),
              child: Text(l10n.clearFilters),
            ),
          ),
        )
      ];
    }

    if (_sortBy != 'date') {
      return [
        SliverPadding(
          padding: const EdgeInsets.only(bottom: 20),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) => _buildTransactionItem(
                transactions[index],
                itemsByTx[transactions[index].id] ?? const [],
              ),
              childCount: transactions.length,
            ),
          ),
        )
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
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
              child: Text(
                _formatHeaderDate(date, l10n),
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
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

    if (date == today) return l10n.today.toUpperCase();
    if (date == yesterday) return l10n.yesterday.toUpperCase();

    if (date.year == now.year) {
      return DateFormat('MMMM d').format(date).toUpperCase();
    }
    return DateFormat('MMMM d, y').format(date).toUpperCase();
  }

  Widget _buildRefinedSummary(
      BuildContext context, List<TransactionModel> transactions) {
    final flows = _calculateMonthlyFlows(transactions);
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(28),
        border:
            Border.all(color: theme.colorScheme.outlineVariant.withAlpha(51)),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(
              child: _summaryColumn(
                context,
                l10n.income,
                flows['income']!,
                theme.colorScheme.primary,
              ),
            ),
            VerticalDivider(
                color: theme.colorScheme.outlineVariant.withAlpha(51),
                thickness: 1,
                indent: 4,
                endIndent: 4),
            Expanded(
              child: _summaryColumn(
                context,
                l10n.expenses,
                flows['expense']!,
                theme.colorScheme.onSurface,
              ),
            ),
            VerticalDivider(
                color: theme.colorScheme.outlineVariant.withAlpha(51),
                thickness: 1,
                indent: 4,
                endIndent: 4),
            Expanded(
              child: _summaryColumn(
                context,
                l10n.net,
                flows['net']!,
                flows['net']! >= 0 ? Colors.green : theme.colorScheme.error,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryColumn(
      BuildContext context, String label, double amount, Color color) {
    final appCurrency = ref.watch(appStateProvider).currencyCode;
    final currencyFormat =
        NumberFormat.compactSimpleCurrency(name: appCurrency);

    return Column(
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 4),
        Text(
          currencyFormat.format(amount.abs()),
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.bold,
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

    for (var t in transactions) {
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

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.filterAndSort,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Sort By',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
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
                  const SizedBox(height: 18),
                  Text(
                    'Type',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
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
                    const SizedBox(height: 18),
                    Text(
                      'Category',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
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
                        ...categories.map((cat) => ChoiceChip(
                              label: Text(cat.name),
                              selected: _filterCategoryId == cat.id,
                              onSelected: (_) {
                                setState(() => _filterCategoryId = cat.id);
                                setSheetState(() {});
                              },
                            )),
                      ],
                    ),
                  ],
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: () {
                          setState(() {
                            _sortBy = 'date';
                            _typeFilter = 'all';
                            _filterCategoryId = null;
                          });
                          Navigator.pop(context);
                        },
                        child: Text(l10n.reset),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(l10n.apply),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

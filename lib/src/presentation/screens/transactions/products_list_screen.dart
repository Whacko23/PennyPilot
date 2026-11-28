import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/receipt_line_item_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/screens/settings/local_llm_settings_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/receipt_scan_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/transaction_details_screen.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/empty_state.dart';
import 'package:pennypilot/src/presentation/widgets/scanner/line_item_editor_dialog.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/services/barcode_product_service.dart';
import 'package:pennypilot/src/services/product_grouping_service.dart';

enum ProductCatalogViewMode { byItem, exact, byReceipt }

enum ProductCatalogFilter { all, hasBarcode, needsId }

enum ProductCatalogSort { recent, mostSpent, mostBought, name }

enum ProductTimeframe { allTime, thisMonth, last30Days }

class ProductPurchaseRecord {
  final ReceiptLineItemModel item;
  final TransactionModel? transaction;
  final LineItemMetadata? metadata;
  final bool needsIdentification;
  final String canonicalGroup;

  const ProductPurchaseRecord({
    required this.item,
    required this.transaction,
    required this.metadata,
    required this.needsIdentification,
    this.canonicalGroup = '',
  });

  DateTime get purchaseDate => transaction?.date ?? item.createdAt;
  String get storeName => transaction?.merchantName ?? 'Receipt';
  String get currency => transaction?.currency ?? 'USD';
}

class ProductCatalogGroup {
  final String displayName;
  final List<ProductPurchaseRecord> purchases;
  final double totalSpent;
  final double averagePrice;
  final DateTime latestDate;
  final List<String> stores;
  final List<String> variants;
  final String? primaryBarcode;
  final bool needsIdentification;

  const ProductCatalogGroup({
    required this.displayName,
    required this.purchases,
    required this.totalSpent,
    required this.averagePrice,
    required this.latestDate,
    required this.stores,
    this.variants = const [],
    required this.primaryBarcode,
    required this.needsIdentification,
  });

  int get purchaseCount => purchases.length;
  double get latestPrice => purchases.first.item.amount;
}

class ReceiptProductsGroup {
  final TransactionModel transaction;
  final List<ProductPurchaseRecord> items;

  const ReceiptProductsGroup({
    required this.transaction,
    required this.items,
  });

  double get itemsTotal =>
      items.fold<double>(0.0, (sum, entry) => sum + entry.item.amount);
}

class ProductCatalogSummary {
  final List<ProductCatalogGroup> itemGroups;
  final List<ProductCatalogGroup> productGroups;
  final List<ReceiptProductsGroup> receiptGroups;
  final int uniqueProducts;
  final int totalItemCount;
  final double totalItemSpend;
  final int needsIdCount;

  const ProductCatalogSummary({
    required this.itemGroups,
    required this.productGroups,
    required this.receiptGroups,
    required this.uniqueProducts,
    required this.totalItemCount,
    required this.totalItemSpend,
    required this.needsIdCount,
  });

  int get uniqueStaples => itemGroups.length;
}

bool _matchesProductTimeframe(
  DateTime purchaseDate,
  ProductTimeframe timeframe,
  DateTime now,
) {
  switch (timeframe) {
    case ProductTimeframe.allTime:
      return true;
    case ProductTimeframe.thisMonth:
      return purchaseDate.year == now.year && purchaseDate.month == now.month;
    case ProductTimeframe.last30Days:
      final cutoff = now.subtract(const Duration(days: 30));
      return !purchaseDate.isBefore(cutoff);
  }
}

List<ProductCatalogGroup> _buildSortedGroups(
  Map<String, List<ProductPurchaseRecord>> groupedRecords,
  ProductCatalogSort sort, {
  required bool useCanonicalDisplayName,
}) {
  final groups = <ProductCatalogGroup>[];
  for (final list in groupedRecords.values) {
    list.sort((a, b) => b.purchaseDate.compareTo(a.purchaseDate));
    final total = list.fold<double>(0.0, (s, r) => s + r.item.amount);
    final stores = <String>{
      for (final r in list) r.storeName,
    }.toList()
      ..sort();
    final variants = ProductGroupingService.deduplicateVariants(
      list.map((r) => r.item.description),
    );
    String? primaryBarcode;
    for (final r in list) {
      if (r.metadata?.barcode != null && r.metadata!.barcode!.isNotEmpty) {
        primaryBarcode = r.metadata!.barcode;
        break;
      }
    }
    final displayName = useCanonicalDisplayName
        ? list.first.canonicalGroup
        : list.first.item.description.trim();

    groups.add(
      ProductCatalogGroup(
        displayName: displayName,
        purchases: list,
        totalSpent: total,
        averagePrice: total / list.length,
        latestDate: list.first.purchaseDate,
        stores: stores,
        variants: variants,
        primaryBarcode: primaryBarcode,
        needsIdentification: list.any((r) => r.needsIdentification),
      ),
    );
  }

  groups.sort((a, b) {
    switch (sort) {
      case ProductCatalogSort.mostSpent:
        final spend = b.totalSpent.compareTo(a.totalSpent);
        return spend != 0 ? spend : b.purchaseCount.compareTo(a.purchaseCount);
      case ProductCatalogSort.mostBought:
        final cnt = b.purchaseCount.compareTo(a.purchaseCount);
        return cnt != 0 ? cnt : b.totalSpent.compareTo(a.totalSpent);
      case ProductCatalogSort.name:
        return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
      case ProductCatalogSort.recent:
        return b.latestDate.compareTo(a.latestDate);
    }
  });

  return groups;
}

/// Groups itemized [ReceiptLineItemModel] rows across saved transactions into
/// canonical cross-store staples ([itemGroups]), exact items ([productGroups]),
/// and receipt-level shopping lists ([receiptGroups]).
ProductCatalogSummary buildProductCatalog({
  required List<ReceiptLineItemModel> lineItems,
  required List<TransactionModel> transactions,
  required BarcodeProductService barcodeService,
  ProductGroupingService? groupingService,
  String searchQuery = '',
  ProductCatalogFilter filter = ProductCatalogFilter.all,
  ProductCatalogSort sort = ProductCatalogSort.recent,
  ProductTimeframe timeframe = ProductTimeframe.allTime,
  DateTime? now,
}) {
  final effectiveNow = now ?? DateTime.now();
  final txById = <int, TransactionModel>{
    for (final tx in transactions) tx.id: tx,
  };

  final records = <ProductPurchaseRecord>[];
  for (final item in lineItems) {
    if (item.type != LineItemType.item) continue;
    final clean = item.description.trim();
    if (!ProductGroupingService.isLikelyProductDescription(clean)) continue;

    final meta = barcodeService.getLineItemMetadata(item.id);
    final needsId = meta?.needsIdentification == true ||
        (meta?.barcode != null &&
            meta?.resolvedBy == null &&
            BarcodeProductService.looksAbbreviatedOrBrandOnly(clean));
    final canonical = groupingService != null
        ? groupingService.groupFor(clean, rawDescription: meta?.rawDescription)
        : ProductGroupingService.canonicalFallbackFor(
            clean,
            rawDescription: meta?.rawDescription,
          );

    records.add(
      ProductPurchaseRecord(
        item: item,
        transaction: txById[item.transactionId],
        metadata: meta,
        needsIdentification: needsId,
        canonicalGroup: canonical,
      ),
    );
  }

  final q = searchQuery.trim().toLowerCase();
  final filtered = records.where((rec) {
    if (!_matchesProductTimeframe(rec.purchaseDate, timeframe, effectiveNow)) {
      return false;
    }
    if (filter == ProductCatalogFilter.hasBarcode &&
        (rec.metadata?.barcode == null || rec.metadata!.barcode!.isEmpty)) {
      return false;
    }
    if (filter == ProductCatalogFilter.needsId && !rec.needsIdentification) {
      return false;
    }
    if (q.isEmpty) return true;
    final name = rec.item.description.toLowerCase();
    final canonical = rec.canonicalGroup.toLowerCase();
    final raw = rec.metadata?.rawDescription?.toLowerCase() ?? '';
    final barcode = rec.metadata?.barcode?.toLowerCase() ?? '';
    final store = rec.storeName.toLowerCase();
    return name.contains(q) ||
        canonical.contains(q) ||
        raw.contains(q) ||
        barcode.contains(q) ||
        store.contains(q);
  }).toList();

  final byCanonicalKey = <String, List<ProductPurchaseRecord>>{};
  final byExactKey = <String, List<ProductPurchaseRecord>>{};
  for (final rec in filtered) {
    final canonicalKey = rec.canonicalGroup.trim().toLowerCase();
    byCanonicalKey.putIfAbsent(canonicalKey, () => []).add(rec);

    final exactKey = rec.item.description.trim().toLowerCase();
    byExactKey.putIfAbsent(exactKey, () => []).add(rec);
  }

  final itemGroups = _buildSortedGroups(
    byCanonicalKey,
    sort,
    useCanonicalDisplayName: true,
  );
  final productGroups = _buildSortedGroups(
    byExactKey,
    sort,
    useCanonicalDisplayName: false,
  );

  final byTx = <int, List<ProductPurchaseRecord>>{};
  for (final rec in filtered) {
    if (rec.transaction != null) {
      byTx.putIfAbsent(rec.transaction!.id, () => []).add(rec);
    }
  }
  final receiptGroups = <ReceiptProductsGroup>[];
  for (final entry in byTx.entries) {
    final tx = txById[entry.key];
    if (tx == null) continue;
    entry.value.sort((a, b) => a.item.order.compareTo(b.item.order));
    receiptGroups.add(ReceiptProductsGroup(transaction: tx, items: entry.value));
  }
  receiptGroups.sort((a, b) => b.transaction.date.compareTo(a.transaction.date));

  return ProductCatalogSummary(
    itemGroups: itemGroups,
    productGroups: productGroups,
    receiptGroups: receiptGroups,
    uniqueProducts: productGroups.length,
    totalItemCount: filtered.length,
    totalItemSpend: filtered.fold<double>(0.0, (s, r) => s + r.item.amount),
    needsIdCount: filtered.where((r) => r.needsIdentification).length,
  );
}

class ProductsListScreen extends StatelessWidget {
  const ProductsListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const AdaptiveScaffold(
      appBar: AdaptiveAppBar(
        title: 'Product Lists',
      ),
      body: ProductsListBody(),
    );
  }
}

class ProductsListBody extends ConsumerStatefulWidget {
  final String externalSearchQuery;
  final bool showSearchBar;

  const ProductsListBody({
    super.key,
    this.externalSearchQuery = '',
    this.showSearchBar = true,
  });

  @override
  ConsumerState<ProductsListBody> createState() => _ProductsListBodyState();
}

class _ProductsListBodyState extends ConsumerState<ProductsListBody> {
  final TextEditingController _searchCtrl = TextEditingController();
  ProductCatalogViewMode _viewMode = ProductCatalogViewMode.byItem;
  ProductCatalogFilter _filter = ProductCatalogFilter.all;
  ProductCatalogSort _sort = ProductCatalogSort.mostBought;
  ProductTimeframe _timeframe = ProductTimeframe.allTime;
  String _searchText = '';
  bool _isAiSorting = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _editProductRecord(ProductPurchaseRecord record) async {
    final changed = await editOrIdentifySavedLineItem(
      context: context,
      isar: ref.read(isarProvider),
      barcodeService: ref.read(barcodeProductServiceProvider),
      item: record.item,
      currency: record.currency,
    );
    if (changed) {
      ref.invalidate(allLineItemsProvider);
      ref.invalidate(lineItemsForTransactionProvider(record.item.transactionId));
      ref.invalidate(transactionsProvider);
    }
  }

  Future<void> _runAiSort(List<ReceiptLineItemModel> lineItems) async {
    if (_isAiSorting) return;
    setState(() => _isAiSorting = true);
    try {
      final groupingService = ref.read(productGroupingServiceProvider);
      final llmService = ref.read(llmExtractionServiceProvider);
      final descriptions = lineItems
          .where((li) => li.type == LineItemType.item)
          .map((li) => li.description)
          .toList();

      final res = await groupingService.sortWithLocalAi(
        descriptions: descriptions,
        llmService: llmService,
      );

      if (!mounted) return;
      setState(() {
        _viewMode = ProductCatalogViewMode.byItem;
        if (_sort == ProductCatalogSort.recent) {
          _sort = ProductCatalogSort.mostBought;
        }
      });

      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      if (res.usedLocalLlm) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Local AI (${res.modelName ?? 'GGUF'}) sorted ${res.itemsAnalyzed} item(s)'
              '${res.updatedCount > 0 ? ' (${res.updatedCount} updated)' : ''}.',
            ),
          ),
        );
      } else {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Grouped ${res.updatedCount} of ${res.itemsAnalyzed} item(s) using built-in smart rules.',
            ),
            action: SnackBarAction(
              label: 'Local AI',
              onPressed: () {
                Navigator.of(context, rootNavigator: true).push(
                  AdaptiveScaffold.pageRoute(
                    context,
                    builder: (_) => const LocalLlmSettingsScreen(),
                  ),
                );
              },
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not complete AI sort: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isAiSorting = false);
      }
    }
  }

  Future<void> _showAssignGroupDialog({
    required List<String> itemDescriptions,
    required String currentGroup,
  }) async {
    final groupingService = ref.read(productGroupingServiceProvider);
    final uniqueDescriptions = <String>{
      for (final d in itemDescriptions)
        if (d.trim().isNotEmpty) d.trim(),
    }.toList();
    if (uniqueDescriptions.isEmpty) return;

    final result = await AdaptiveDialog.show<String?>(
      context: context,
      builder: (_) => _AssignProductGroupDialog(
        itemLabels: uniqueDescriptions,
        currentGroup: currentGroup,
        suggestedGroups: groupingService.knownGroupNames,
        hasOverride: uniqueDescriptions.any(groupingService.hasOverride),
      ),
    );
    if (result == null) return;

    if (result == _AssignProductGroupDialog.resetSentinel) {
      for (final desc in uniqueDescriptions) {
        await groupingService.removeGroupOverride(desc);
      }
    } else if (result.trim().isNotEmpty) {
      for (final desc in uniqueDescriptions) {
        await groupingService.setGroupOverride(desc, result.trim());
      }
    }
  }

  void _openReceipt(TransactionModel tx) {
    Navigator.of(context, rootNavigator: true).push(
      AdaptiveScaffold.pageRoute(
        context,
        builder: (_) => TransactionDetailsScreen(transaction: tx),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final lineItemsAsync = ref.watch(allLineItemsProvider);
    final txAsync = ref.watch(transactionsProvider);
    final barcodeService = ref.watch(barcodeProductServiceProvider);
    final groupingService = ref.watch(productGroupingServiceProvider);
    final llmService = ref.watch(llmExtractionServiceProvider);
    final currencyCode = ref.watch(appStateProvider).currencyCode;
    final money = NumberFormat.currency(
      symbol: CurrencyInfo.getSymbol(currencyCode),
      decimalDigits: 2,
    );

    if (lineItemsAsync.isLoading || txAsync.isLoading) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }

    final effectiveQuery =
        widget.externalSearchQuery.isNotEmpty ? widget.externalSearchQuery : _searchText;
    final lineItems = lineItemsAsync.valueOrNull ?? const <ReceiptLineItemModel>[];
    final transactions = txAsync.valueOrNull ?? const <TransactionModel>[];

    final catalog = buildProductCatalog(
      lineItems: lineItems,
      transactions: transactions,
      barcodeService: barcodeService,
      groupingService: groupingService,
      searchQuery: effectiveQuery,
      filter: _filter,
      sort: _sort,
      timeframe: _timeframe,
    );

    final hasAnyItemsAnywhere = lineItems.any(
      (li) =>
          li.type == LineItemType.item &&
          ProductGroupingService.isLikelyProductDescription(li.description),
    );

    if (!hasAnyItemsAnywhere) {
      return EmptyState(
        icon: Icons.shopping_bag_outlined,
        title: 'No Products Recorded Yet',
        message:
            'Scan an itemized receipt or add products inside any transaction to build your searchable product list.',
        action: AdaptiveButton(
          onPressed: () {
            Navigator.of(context, rootNavigator: true).push(
              AdaptiveScaffold.pageRoute(
                context,
                builder: (_) => const ReceiptScanScreen(),
              ),
            );
          },
          icon: Icons.document_scanner_outlined,
          label: 'Scan Receipt',
        ),
      );
    }

    final llmActive = llmService.isInitialized && llmService.isEnabled;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        tokens.spaceMd,
        tokens.spaceSm,
        tokens.spaceMd,
        96 + bottomSafe,
      ),
      children: [
        _buildSummaryCard(theme, catalog, money),
        SizedBox(height: tokens.spaceMd),
        if (widget.showSearchBar) ...[
          TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: 'Search milk, items, stores, or UPC...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchText.isNotEmpty
                  ? IconButton(
                      tooltip: 'Clear search',
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _searchText = '');
                      },
                      icon: const Icon(Icons.close),
                    )
                  : null,
              isDense: true,
            ),
            onChanged: (val) => setState(() => _searchText = val),
          ),
          const SizedBox(height: 10),
        ],
        AdaptiveSegmentedControl<ProductCatalogViewMode>(
          values: const [
            ProductCatalogViewMode.byItem,
            ProductCatalogViewMode.exact,
            ProductCatalogViewMode.byReceipt,
          ],
          labels: const {
            ProductCatalogViewMode.byItem: 'By Item',
            ProductCatalogViewMode.exact: 'Exact',
            ProductCatalogViewMode.byReceipt: 'By Receipt',
          },
          icons: const {
            ProductCatalogViewMode.byItem: Icons.auto_awesome_mosaic_outlined,
            ProductCatalogViewMode.exact: Icons.shopping_bag_outlined,
            ProductCatalogViewMode.byReceipt: Icons.receipt_long_outlined,
          },
          selected: _viewMode,
          onChanged: (mode) => setState(() => _viewMode = mode),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ChoiceChip(
              label: const Text('All Time'),
              selected: _timeframe == ProductTimeframe.allTime,
              onSelected: (_) =>
                  setState(() => _timeframe = ProductTimeframe.allTime),
            ),
            ChoiceChip(
              label: const Text('This Month'),
              selected: _timeframe == ProductTimeframe.thisMonth,
              onSelected: (_) =>
                  setState(() => _timeframe = ProductTimeframe.thisMonth),
            ),
            ChoiceChip(
              label: const Text('Last 30d'),
              selected: _timeframe == ProductTimeframe.last30Days,
              onSelected: (_) =>
                  setState(() => _timeframe = ProductTimeframe.last30Days),
            ),
            ActionChip(
              avatar: _isAiSorting
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      Icons.auto_awesome,
                      size: 16,
                      color: llmActive
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
              label: Text(_isAiSorting ? 'Sorting...' : 'AI Sort'),
              tooltip: llmActive
                  ? 'Sort items with on-device Local LLM'
                  : 'Group items cleanly with smart staple rules / Local AI',
              onPressed: _isAiSorting ? null : () => _runAiSort(lineItems),
            ),
            if (_viewMode != ProductCatalogViewMode.byReceipt)
              PopupMenuButton<ProductCatalogSort>(
                tooltip: 'Sort products',
                onSelected: (val) => setState(() => _sort = val),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: ProductCatalogSort.mostBought,
                    child: Text('Sort: Most Bought'),
                  ),
                  PopupMenuItem(
                    value: ProductCatalogSort.mostSpent,
                    child: Text('Sort: Most Spent'),
                  ),
                  PopupMenuItem(
                    value: ProductCatalogSort.recent,
                    child: Text('Sort: Recent'),
                  ),
                  PopupMenuItem(
                    value: ProductCatalogSort.name,
                    child: Text('Sort: Name A-Z'),
                  ),
                ],
                child: Chip(
                  avatar: const Icon(Icons.sort, size: 16),
                  label: Text(_sortLabel(_sort)),
                ),
              ),
            FilterChip(
              label: const Text('All'),
              selected: _filter == ProductCatalogFilter.all,
              onSelected: (_) =>
                  setState(() => _filter = ProductCatalogFilter.all),
            ),
            FilterChip(
              label: const Text('Has UPC'),
              selected: _filter == ProductCatalogFilter.hasBarcode,
              onSelected: (_) =>
                  setState(() => _filter = ProductCatalogFilter.hasBarcode),
            ),
            FilterChip(
              label: const Text('Needs ID'),
              selected: _filter == ProductCatalogFilter.needsId,
              onSelected: (_) =>
                  setState(() => _filter = ProductCatalogFilter.needsId),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_viewMode == ProductCatalogViewMode.byItem)
          if (catalog.itemGroups.isEmpty)
            _buildEmptyFiltered(theme)
          else
            ...catalog.itemGroups.map(
              (group) => _buildProductGroupCard(
                theme,
                group,
                money,
                isCanonicalGroup: true,
              ),
            )
        else if (_viewMode == ProductCatalogViewMode.exact)
          if (catalog.productGroups.isEmpty)
            _buildEmptyFiltered(theme)
          else
            ...catalog.productGroups.map(
              (group) => _buildProductGroupCard(
                theme,
                group,
                money,
                isCanonicalGroup: false,
              ),
            )
        else if (catalog.receiptGroups.isEmpty)
          _buildEmptyFiltered(theme)
        else
          ...catalog.receiptGroups
              .map((rg) => _buildReceiptGroupCard(theme, rg, money)),
      ],
    );
  }

  Widget _buildSummaryCard(
    ThemeData theme,
    ProductCatalogSummary catalog,
    NumberFormat money,
  ) {
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final isByItem = _viewMode == ProductCatalogViewMode.byItem;
    return SurfaceCard(
      backgroundColor: theme.colorScheme.surfaceContainerLow,
      padding: EdgeInsets.all(tokens.spaceMd),
      child: Row(
        children: [
          _summaryStat(
            theme,
            isByItem ? 'Staples' : 'Products',
            '${isByItem ? catalog.uniqueStaples : catalog.uniqueProducts}',
          ),
          _summaryStat(theme, 'Bought', '${catalog.totalItemCount}'),
          _summaryStat(theme, 'Spend', money.format(catalog.totalItemSpend)),
          if (catalog.needsIdCount > 0)
            _summaryStat(
              theme,
              'Needs ID',
              '${catalog.needsIdCount}',
              color: fin.warning,
            ),
        ],
      ),
    );
  }

  Widget _summaryStat(
    ThemeData theme,
    String label,
    String value, {
    Color? color,
  }) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: AppTheme.tabularStyle(theme.textTheme.titleMedium).copyWith(
              fontWeight: FontWeight.bold,
              color: color,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildProductGroupCard(
    ThemeData theme,
    ProductCatalogGroup group,
    NumberFormat money, {
    required bool isCanonicalGroup,
  }) {
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final latest = group.purchases.first;
    final subtitleParts = <String>[
      '${group.purchaseCount}x',
      group.stores.join(', '),
      DateFormat.MMMd().format(group.latestDate),
    ];

    final visibleVariants = isCanonicalGroup
        ? group.variants
            .where(
              (v) => v.toLowerCase() != group.displayName.toLowerCase(),
            )
            .toList()
        : const <String>[];

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SurfaceCard(
        padding: EdgeInsets.zero,
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          leading: CircleAvatar(
            backgroundColor: group.needsIdentification
                ? fin.warningContainer
                : theme.colorScheme.primaryContainer,
            child: group.purchaseCount > 1 && !group.needsIdentification
                ? Text(
                    '${group.purchaseCount}x',
                    style: AppTheme.tabularStyle(theme.textTheme.labelMedium)
                        .copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  )
                : Icon(
                    group.needsIdentification
                        ? Icons.qr_code_scanner
                        : Icons.shopping_bag_outlined,
                    color: group.needsIdentification
                        ? fin.onWarningContainer
                        : theme.colorScheme.onPrimaryContainer,
                  ),
          ),
          title: Text(
            group.displayName,
            style:
                theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 2),
              Text(
                subtitleParts.join(' • '),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (visibleVariants.isNotEmpty ||
                  group.primaryBarcode != null ||
                  group.needsIdentification) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    ...visibleVariants.take(3).map(
                          (variant) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.secondaryContainer
                                  .withAlpha(140),
                              borderRadius:
                                  BorderRadius.circular(tokens.radiusSm),
                            ),
                            child: Text(
                              variant,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        ),
                    if (visibleVariants.length > 3)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(tokens.radiusSm),
                        ),
                        child: Text(
                          '+${visibleVariants.length - 3} more',
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                    if (group.primaryBarcode != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(tokens.radiusSm),
                        ),
                        child: Text(
                          'UPC ${group.primaryBarcode}',
                          style: AppTheme.tabularStyle(
                              theme.textTheme.labelSmall),
                        ),
                      ),
                    if (group.needsIdentification)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: fin.warningContainer,
                          borderRadius: BorderRadius.circular(tokens.radiusSm),
                        ),
                        child: Text(
                          'Needs ID',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: fin.onWarningContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                money.format(group.totalSpent),
                style: AppTheme.tabularStyle(theme.textTheme.titleSmall)
                    .copyWith(fontWeight: FontWeight.bold),
              ),
              if (group.purchaseCount > 1)
                Text(
                  '~${money.format(group.averagePrice)} ea',
                  style: AppTheme.tabularStyle(theme.textTheme.labelSmall)
                      .copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
            ],
          ),
          children: [
            const Divider(height: 1),
            ...group.purchases.map((rec) => ListTile(
                  dense: true,
                  title: Text(
                    isCanonicalGroup
                        ? rec.item.description.trim()
                        : '${rec.storeName} • ${DateFormat.yMMMd().format(rec.purchaseDate)}',
                  ),
                  subtitle: Text(
                    isCanonicalGroup
                        ? '${rec.storeName} • ${DateFormat.yMMMd().format(rec.purchaseDate)}'
                            '${rec.metadata?.rawDescription != null && rec.metadata!.rawDescription!.trim().toLowerCase() != rec.item.description.trim().toLowerCase() ? ' (${rec.metadata!.rawDescription})' : ''}'
                        : (rec.metadata?.rawDescription != null &&
                                rec.metadata!.rawDescription!.trim().toLowerCase() !=
                                    rec.item.description.trim().toLowerCase()
                            ? 'Receipt text: ${rec.metadata!.rawDescription}'
                            : 'Group: ${rec.canonicalGroup}'),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        money.format(rec.item.amount),
                        style: AppTheme.tabularStyle(theme.textTheme.bodyMedium)
                            .copyWith(fontWeight: FontWeight.w600),
                      ),
                      IconButton(
                        tooltip: 'Move to item group',
                        icon:
                            const Icon(Icons.drive_file_move_outline, size: 18),
                        onPressed: () => _showAssignGroupDialog(
                          itemDescriptions: [rec.item.description],
                          currentGroup: rec.canonicalGroup,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Edit or scan UPC',
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: () => _editProductRecord(rec),
                      ),
                    ],
                  ),
                  onTap: rec.transaction != null
                      ? () => _openReceipt(rec.transaction!)
                      : () => _editProductRecord(rec),
                )),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _showAssignGroupDialog(
                      itemDescriptions: group.variants.isNotEmpty
                          ? group.variants
                          : [latest.item.description],
                      currentGroup: latest.canonicalGroup,
                    ),
                    icon: const Icon(Icons.drive_file_move_outline, size: 16),
                    label: const Text('Change Group'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _editProductRecord(latest),
                    icon: const Icon(Icons.qr_code_scanner, size: 16),
                    label: const Text('Edit / Scan UPC'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReceiptGroupCard(
    ThemeData theme,
    ReceiptProductsGroup group,
    NumberFormat money,
  ) {
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final tx = group.transaction;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SurfaceCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => _openReceipt(tx),
              borderRadius: BorderRadius.circular(tokens.radiusSm),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tx.merchantName,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          '${DateFormat.yMMMd().format(tx.date)} • ${group.items.length} item(s)',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    money.format(tx.amount),
                    style: AppTheme.tabularStyle(theme.textTheme.titleSmall)
                        .copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.chevron_right, size: 18),
                ],
              ),
            ),
            const Divider(height: 16),
            ...group.items.map((rec) => InkWell(
                  onTap: () => _editProductRecord(rec),
                  borderRadius: BorderRadius.circular(tokens.radiusSm),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                rec.item.description,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              Text(
                                rec.needsIdentification
                                    ? '${rec.canonicalGroup} • Needs ID • Tap to scan/edit'
                                    : rec.metadata?.barcode != null
                                        ? '${rec.canonicalGroup} • UPC ${rec.metadata!.barcode}'
                                        : 'Group: ${rec.canonicalGroup}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: rec.needsIdentification
                                      ? fin.warning
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          money.format(rec.item.amount),
                          style: AppTheme.tabularStyle(
                            theme.textTheme.bodyMedium,
                          ).copyWith(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                )),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyFiltered(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Icon(
            Icons.search_off,
            size: 40,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            'No matching products',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: () {
              _searchCtrl.clear();
              setState(() {
                _searchText = '';
                _filter = ProductCatalogFilter.all;
                _timeframe = ProductTimeframe.allTime;
              });
            },
            child: const Text('Clear filters'),
          ),
        ],
      ),
    );
  }

  String _sortLabel(ProductCatalogSort sort) {
    switch (sort) {
      case ProductCatalogSort.recent:
        return 'Recent';
      case ProductCatalogSort.mostSpent:
        return 'Most Spent';
      case ProductCatalogSort.mostBought:
        return 'Most Bought';
      case ProductCatalogSort.name:
        return 'A-Z';
    }
  }
}

class _AssignProductGroupDialog extends StatefulWidget {
  static const String resetSentinel = '__reset_auto_group__';

  final List<String> itemLabels;
  final String currentGroup;
  final List<String> suggestedGroups;
  final bool hasOverride;

  const _AssignProductGroupDialog({
    required this.itemLabels,
    required this.currentGroup,
    required this.suggestedGroups,
    required this.hasOverride,
  });

  @override
  State<_AssignProductGroupDialog> createState() =>
      _AssignProductGroupDialogState();
}

class _AssignProductGroupDialogState extends State<_AssignProductGroupDialog> {
  late final TextEditingController _groupCtrl;

  @override
  void initState() {
    super.initState();
    _groupCtrl = TextEditingController(text: widget.currentGroup);
  }

  @override
  void dispose() {
    _groupCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelPreview = widget.itemLabels.length == 1
        ? widget.itemLabels.first
        : '${widget.itemLabels.length} variant(s) in "${widget.currentGroup}"';

    return AlertDialog(
      title: const Text('Group Item Under Staple'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              labelPreview,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _groupCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Staple Group Name (e.g. Milk, Eggs)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Quick picks:',
              style: theme.textTheme.labelMedium,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: widget.suggestedGroups.take(12).map((g) {
                return ActionChip(
                  label: Text(g),
                  onPressed: () {
                    _groupCtrl.text = g;
                  },
                );
              }).toList(),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.hasOverride)
          TextButton(
            onPressed: () => Navigator.of(context).pop(
              _AssignProductGroupDialog.resetSentinel,
            ),
            child: const Text('Reset Auto'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final value = _groupCtrl.text.trim();
            if (value.isEmpty) return;
            Navigator.of(context).pop(value);
          },
          child: const Text('Save Group'),
        ),
      ],
    );
  }
}

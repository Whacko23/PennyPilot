import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar/isar.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/category_model.dart';
import 'package:pennypilot/src/helpers/icon_helper.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/providers/database_provider.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/empty_state.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';

final categoriesProvider = StreamProvider<List<CategoryModel>>((ref) async* {
  final isar = ref.watch(isarProvider);

  yield* isar.categoryModels
      .filter()
      .isActiveEqualTo(true)
      .watch(fireImmediately: true);
});

final merchantMappingsProvider =
    StreamProvider<List<MerchantCategoryMappingModel>>((ref) async* {
  final isar = ref.watch(isarProvider);

  yield* isar.merchantCategoryMappingModels
      .where()
      .sortByCreatedAtDesc()
      .watch(fireImmediately: true);
});

class CategoryManagementScreen extends ConsumerStatefulWidget {
  const CategoryManagementScreen({super.key});

  @override
  ConsumerState<CategoryManagementScreen> createState() =>
      _CategoryManagementScreenState();
}

class _CategoryManagementScreenState
    extends ConsumerState<CategoryManagementScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isIOS = AppTheme.isCupertinoPlatform(context);
    return Scaffold(
      appBar: AppBar(
        centerTitle: isIOS,
        title: const Text('Category Management'),
        actions: [
          if (isIOS)
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: _tabController.index == 0 ? 'Add Category' : 'Add Mapping',
              onPressed: () {
                if (_tabController.index == 0) {
                  _showAddCategoryDialog(context);
                } else {
                  _showAddMappingDialog(context);
                }
              },
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Categories', icon: Icon(Icons.category_outlined)),
            Tab(text: 'Merchant Mapping', icon: Icon(Icons.link)),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _CategoriesTab(onAddCategory: () => _showAddCategoryDialog(context)),
          _MerchantMappingTab(
              onAddMapping: () => _showAddMappingDialog(context)),
        ],
      ),
      floatingActionButton: isIOS
          ? null
          : FloatingActionButton.extended(
              onPressed: () {
                if (_tabController.index == 0) {
                  _showAddCategoryDialog(context);
                } else {
                  _showAddMappingDialog(context);
                }
              },
              icon: const Icon(Icons.add),
              label: Text(
                  _tabController.index == 0 ? 'Add Category' : 'Add Mapping'),
            ),
    );
  }

  Future<void> _showAddCategoryDialog(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final createdName = await AdaptiveDialog.show<String>(
      context: context,
      builder: (_) => const _AddCategoryDialog(),
    );
    if (createdName != null && mounted) {
      messenger.showSnackBar(
        SnackBar(content: Text('Category "$createdName" created')),
      );
    }
  }

  Future<void> _showAddMappingDialog(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final created = await AdaptiveDialog.show<bool>(
      context: context,
      builder: (_) => const _AddMappingDialog(),
    );
    if (created == true && mounted) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Mapping created')),
      );
    }
  }
}

class _AddCategoryDialog extends ConsumerStatefulWidget {
  const _AddCategoryDialog();

  @override
  ConsumerState<_AddCategoryDialog> createState() => _AddCategoryDialogState();
}

class _AddCategoryDialogState extends ConsumerState<_AddCategoryDialog> {
  final _nameController = TextEditingController();
  String _selectedIcon = 'category';
  String _selectedColor = '#0E6B5C';
  bool _isSaving = false;

  static const _iconKeys = [
    'category',
    'shopping_cart',
    'restaurant',
    'directions_car',
    'movie',
    'local_hospital',
    'flight',
    'home',
  ];

  static const _palette = [
    '#0E6B5C',
    '#2B4C7E',
    '#0277BD',
    '#D97706',
    '#B91C1C',
    '#6D28D9',
  ];

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    if (name.isEmpty || _isSaving) return;
    setState(() => _isSaving = true);
    try {
      final isar = ref.read(isarProvider);
      final maxOrder =
          await isar.categoryModels.where().sortByOrderDesc().limit(1).findFirst();

      final category = CategoryModel()
        ..name = name
        ..icon = _selectedIcon
        ..color = _selectedColor
        ..isSystem = false
        ..order = (maxOrder?.order ?? 0) + 1
        ..isActive = true
        ..transactionCount = 0
        ..createdAt = DateTime.now();

      await isar.writeTxn(() async {
        await isar.categoryModels.put(category);
      });

      if (mounted) Navigator.pop(context, name);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Add Category'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Category Name',
                hintText: 'e.g., Groceries',
              ),
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 16),
            Text('Select Icon', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _iconKeys.map((key) {
                final selected = _selectedIcon == key;
                return ChoiceChip(
                  label: Icon(
                    IconHelper.getIconData(key),
                    size: 20,
                    color: selected
                        ? theme.colorScheme.onSecondaryContainer
                        : theme.colorScheme.onSurface,
                  ),
                  selected: selected,
                  onSelected: (_) => setState(() => _selectedIcon = key),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Text('Select Color', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: _palette
                  .map(
                    (color) => InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => setState(() => _selectedColor = color),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: _parseHexColor(color),
                          shape: BoxShape.circle,
                          border: _selectedColor == color
                              ? Border.all(
                                  color: theme.colorScheme.onSurface,
                                  width: 2.5,
                                )
                              : null,
                        ),
                        child: _selectedColor == color
                            ? const Icon(Icons.check,
                                color: Colors.white, size: 18)
                            : null,
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _submit,
          child: const Text('Create'),
        ),
      ],
    );
  }
}

class _AddMappingDialog extends ConsumerStatefulWidget {
  const _AddMappingDialog();

  @override
  ConsumerState<_AddMappingDialog> createState() => _AddMappingDialogState();
}

class _AddMappingDialogState extends ConsumerState<_AddMappingDialog> {
  final _merchantController = TextEditingController();
  int? _selectedCategoryId;
  bool _isSaving = false;

  @override
  void dispose() {
    _merchantController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final merchant = _merchantController.text.trim();
    if (merchant.isEmpty || _selectedCategoryId == null || _isSaving) return;
    setState(() => _isSaving = true);
    try {
      final isar = ref.read(isarProvider);
      final mapping = MerchantCategoryMappingModel()
        ..merchantName = merchant
        ..categoryId = _selectedCategoryId!
        ..isAutomatic = false
        ..userConfirmed = true
        ..createdAt = DateTime.now();

      await isar.writeTxn(() async {
        await isar.merchantCategoryMappingModels.put(mapping);
      });

      if (mounted) Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(categoriesProvider);

    return AlertDialog(
      title: const Text('Add Merchant Mapping'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _merchantController,
            decoration: const InputDecoration(
              labelText: 'Merchant Name',
              hintText: 'e.g., Amazon',
            ),
            textCapitalization: TextCapitalization.words,
          ),
          const SizedBox(height: 16),
          categoriesAsync.when(
            data: (categories) => DropdownButtonFormField<int>(
              decoration: const InputDecoration(labelText: 'Category'),
              initialValue: _selectedCategoryId,
              items: categories.map((cat) {
                return DropdownMenuItem(
                  value: cat.id,
                  child: Row(
                    children: [
                      Icon(IconHelper.getIconData(cat.icon), size: 18),
                      const SizedBox(width: 8),
                      Text(cat.name),
                    ],
                  ),
                );
              }).toList(),
              onChanged: (value) => setState(() => _selectedCategoryId = value),
            ),
            loading: () => const CircularProgressIndicator.adaptive(),
            error: (_, _) => const Text('Error loading categories'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _submit,
          child: const Text('Create'),
        ),
      ],
    );
  }
}

Color _parseHexColor(String? hex) {
  if (hex == null || hex.isEmpty) return AppTheme.seedColor;
  final clean = hex.replaceFirst('#', '').trim();
  final parsed = int.tryParse(clean, radix: 16);
  if (parsed == null) return AppTheme.seedColor;
  return Color(clean.length <= 6 ? parsed + 0xFF000000 : parsed);
}

class _CategoriesTab extends ConsumerWidget {
  final VoidCallback onAddCategory;
  const _CategoriesTab({required this.onAddCategory});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categoriesAsync = ref.watch(categoriesProvider);
    final bottomPad = 96 + MediaQuery.paddingOf(context).bottom;

    return categoriesAsync.when(
      data: (categories) {
        if (categories.isEmpty) {
          return EmptyState(
            icon: Icons.category_outlined,
            title: 'No Categories Yet',
            message: 'Create custom categories to organize your transactions',
            action: AdaptiveButton(
              onPressed: onAddCategory,
              icon: Icons.add,
              label: 'Add Category',
            ),
          );
        }

        return ListView.separated(
          padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
          itemCount: categories.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) =>
              _CategoryCard(category: categories[index]),
        );
      },
      loading: () => const LoadingState(message: 'Loading categories...'),
      error: (error, stack) => ErrorState(
        title: 'Failed to Load',
        message: error.toString(),
        onRetry: () => ref.refresh(categoriesProvider),
      ),
    );
  }
}

class _CategoryCard extends ConsumerWidget {
  final CategoryModel category;

  const _CategoryCard({required this.category});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final color = _parseHexColor(category.color);

    return SurfaceCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: color.withAlpha(32),
            borderRadius: BorderRadius.circular(tokens.radiusControl),
          ),
          child: Icon(IconHelper.getIconData(category.icon), color: color),
        ),
        title: Text(category.name),
        subtitle: Text(
          '${category.transactionCount} transactions',
          style: theme.textTheme.bodySmall,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (category.isSystem)
              Chip(
                label: const Text('System'),
                labelStyle: theme.textTheme.labelSmall,
                padding: EdgeInsets.zero,
              ),
            if (!category.isSystem)
              IconButton(
                icon: Icon(Icons.delete_outline, color: fin.negative),
                tooltip: 'Delete category',
                onPressed: () async {
                  final ok = await AdaptiveDialog.confirm(
                    context,
                    title: 'Delete "${category.name}"?',
                    message: 'Existing transactions keep their label cleanly.',
                    confirmLabel: 'Delete',
                    destructive: true,
                  );
                  if (!ok) return;
                  final isar = ref.read(isarProvider);
                  await isar.writeTxn(() async {
                    await isar.categoryModels.delete(category.id);
                  });
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Category deleted')),
                    );
                  }
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _MerchantMappingTab extends ConsumerWidget {
  final VoidCallback onAddMapping;
  const _MerchantMappingTab({required this.onAddMapping});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mappingsAsync = ref.watch(merchantMappingsProvider);
    final bottomPad = 96 + MediaQuery.paddingOf(context).bottom;

    return mappingsAsync.when(
      data: (mappings) {
        if (mappings.isEmpty) {
          return EmptyState(
            icon: Icons.link,
            title: 'No Merchant Mappings',
            message: 'Map merchants to categories for automatic organization',
            action: AdaptiveButton(
              onPressed: onAddMapping,
              icon: Icons.add,
              label: 'Add Mapping',
            ),
          );
        }

        return ListView.separated(
          padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
          itemCount: mappings.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) =>
              _MerchantMappingCard(mapping: mappings[index]),
        );
      },
      loading: () => const LoadingState(message: 'Loading mappings...'),
      error: (error, stack) => ErrorState(
        title: 'Failed to Load',
        message: error.toString(),
        onRetry: () => ref.refresh(merchantMappingsProvider),
      ),
    );
  }
}

class _MerchantMappingCard extends ConsumerWidget {
  final MerchantCategoryMappingModel mapping;

  const _MerchantMappingCard({required this.mapping});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final fin = FinancialColors.of(context);

    return SurfaceCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        leading: const Icon(Icons.store_outlined),
        title: Text(mapping.merchantName),
        subtitle: Text(
          mapping.isAutomatic ? 'Automatic mapping' : 'Manual mapping',
          style: theme.textTheme.bodySmall,
        ),
        trailing: IconButton(
          icon: Icon(Icons.delete_outline, color: fin.negative),
          tooltip: 'Delete mapping',
          onPressed: () async {
            final isar = ref.read(isarProvider);
            await isar.writeTxn(() async {
              await isar.merchantCategoryMappingModels.delete(mapping.id);
            });
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Mapping deleted')),
              );
            }
          },
        ),
      ),
    );
  }
}

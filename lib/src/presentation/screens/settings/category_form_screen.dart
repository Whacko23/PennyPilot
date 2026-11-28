import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/category_model.dart';
import 'package:pennypilot/src/helpers/icon_helper.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/icon_picker.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';

class CategoryFormScreen extends ConsumerStatefulWidget {
  final CategoryModel? category;

  const CategoryFormScreen({super.key, this.category});

  @override
  ConsumerState<CategoryFormScreen> createState() => _CategoryFormScreenState();
}

class _CategoryFormScreenState extends ConsumerState<CategoryFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late String _name;
  late Color _color;
  late String _icon;

  @override
  void initState() {
    super.initState();
    _name = widget.category?.name ?? '';
    _color = _parseHexColor(widget.category?.color);
    _icon = widget.category?.icon ?? 'home';
  }

  Color _parseHexColor(String? hex) {
    if (hex == null || hex.isEmpty) return AppTheme.seedColor;
    final clean = hex.replaceFirst('#', '').trim();
    final parsed = int.tryParse(clean, radix: 16);
    if (parsed == null) return AppTheme.seedColor;
    return Color(clean.length <= 6 ? parsed + 0xFF000000 : parsed);
  }

  bool _isLoading = false;

  Future<void> _submit() async {
    if (_formKey.currentState!.validate()) {
      _formKey.currentState!.save();
      setState(() => _isLoading = true);

      try {
        final isar = ref.read(isarProvider);
        final hexColor =
            '#${(_color.r * 255).toInt().toRadixString(16).padLeft(2, '0')}${(_color.g * 255).toInt().toRadixString(16).padLeft(2, '0')}${(_color.b * 255).toInt().toRadixString(16).padLeft(2, '0')}'
                .toUpperCase();

        await isar.writeTxn(() async {
          if (widget.category == null) {
            final newCategory = CategoryModel()
              ..name = _name
              ..color = hexColor
              ..icon = _icon
              ..isSystem = false
              ..order = 0
              ..isActive = true
              ..transactionCount = 0
              ..createdAt = DateTime.now();
            await isar.categoryModels.put(newCategory);
          } else {
            final categoryToUpdate =
                await isar.categoryModels.get(widget.category!.id);
            if (categoryToUpdate != null) {
              categoryToUpdate.name = _name;
              categoryToUpdate.color = hexColor;
              categoryToUpdate.icon = _icon;
              categoryToUpdate.updatedAt = DateTime.now();
              await isar.categoryModels.put(categoryToUpdate);
            }
          }
        });

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Category saved')),
          );
          Navigator.of(context).pop();
        }
      } catch (e) {
        debugPrint('Save category failed: $e');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to save category: $e')),
          );
        }
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _pickIcon() async {
    await AdaptiveDialog.show<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Pick an Icon'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: IconPicker(
              onIconSelected: (iconName) {
                setState(() => _icon = iconName);
                Navigator.of(dialogCtx).pop();
              },
            ),
          ),
        ),
        actions: [
          AdaptiveButton(
            label: 'Cancel',
            variant: AdaptiveButtonVariant.text,
            onPressed: () => Navigator.of(dialogCtx).pop(),
          ),
        ],
      ),
    );
  }

  Future<void> _pickColor() async {
    await AdaptiveDialog.show<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Pick a Color'),
        content: SingleChildScrollView(
          child: ColorPicker(
            pickerColor: _color,
            onColorChanged: (color) => setState(() => _color = color),
          ),
        ),
        actions: [
          AdaptiveButton(
            label: 'Done',
            onPressed: () => Navigator.of(dialogCtx).pop(),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final bottomSafe = MediaQuery.paddingOf(context).bottom;

    return AdaptiveScaffold(
      appBar: AdaptiveAppBar(
        title: widget.category == null ? 'New Category' : 'Edit Category',
        actions: [
          if (_isLoading)
            Padding(
              padding: EdgeInsets.all(tokens.spaceSm),
              child: const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator.adaptive(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              icon: const Icon(Icons.check),
              tooltip: 'Save category',
              onPressed: _submit,
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          tokens.spaceMd,
          tokens.spaceMd,
          tokens.spaceMd,
          tokens.spaceLg + bottomSafe,
        ),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                initialValue: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Category Name',
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Please enter a name';
                  }
                  return null;
                },
                onSaved: (value) => _name = value!.trim(),
              ),
              SizedBox(height: tokens.spaceMd),
              SurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    ListTile(
                      title: const Text('Icon'),
                      subtitle: Text('Selected: $_icon'),
                      trailing: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: _color.withValues(alpha: 0.14),
                          borderRadius:
                              BorderRadius.circular(tokens.radiusControl),
                        ),
                        child: Icon(
                          IconHelper.getIconData(_icon),
                          color: _color,
                        ),
                      ),
                      onTap: _pickIcon,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      title: const Text('Category Color'),
                      subtitle: const Text('Tap to customize accent'),
                      trailing: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: _color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: theme.colorScheme.outlineVariant,
                          ),
                        ),
                      ),
                      onTap: _pickColor,
                    ),
                  ],
                ),
              ),
              SizedBox(height: tokens.spaceLg),
              AdaptiveButton(
                label: 'Save Category',
                isLoading: _isLoading,
                expanded: true,
                onPressed: _isLoading ? null : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

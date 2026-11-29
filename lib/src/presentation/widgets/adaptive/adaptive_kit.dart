import 'package:adaptive_platform_ui/adaptive_platform_ui.dart' as apu;
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';

/// Tracks open modal overlays so native iOS platform tab bars can suppress bleed-through.
class AdaptiveModalCoordinator {
  AdaptiveModalCoordinator._();

  static final ValueNotifier<int> openModalCount = ValueNotifier<int>(0);

  static Future<T?> track<T>(Future<T?> Function() action) async {
    openModalCount.value++;
    try {
      return await action();
    } finally {
      if (openModalCount.value > 0) {
        openModalCount.value--;
      }
    }
  }
}

bool _isIOSPlatform(BuildContext context) {
  final p = Theme.of(context).platform;
  return p == TargetPlatform.iOS || p == TargetPlatform.macOS;
}

bool _isNativeIOS26Runtime() {
  return !kIsWeb && apu.PlatformInfo.isIOS26OrHigher();
}

enum AdaptiveButtonVariant { primary, tonal, outlined, text, destructive }

class AdaptiveNavDestination {
  final String label;
  final IconData materialIcon;
  final IconData materialSelectedIcon;
  final String sfSymbol;
  final String sfSelectedSymbol;
  final int? badgeCount;

  const AdaptiveNavDestination({
    required this.label,
    required this.materialIcon,
    required this.materialSelectedIcon,
    required this.sfSymbol,
    required this.sfSelectedSymbol,
    this.badgeCount,
  });
}

class AdaptiveMenuItem<T> {
  final T value;
  final String label;
  final IconData materialIcon;
  final String? sfSymbol;
  final bool destructive;

  const AdaptiveMenuItem({
    required this.value,
    required this.label,
    required this.materialIcon,
    this.sfSymbol,
    this.destructive = false,
  });
}

class AdaptiveActionSheetOption<T> {
  final T value;
  final String label;
  final String? subtitle;
  final IconData icon;
  final bool destructive;

  const AdaptiveActionSheetOption({
    required this.value,
    required this.label,
    required this.icon,
    this.subtitle,
    this.destructive = false,
  });
}

/// Adaptive top app bar using platform conventions for title alignment,
/// navigation back affordance, and compact action slots.
class AdaptiveAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  final Widget? leading;
  final bool centerTitle;

  const AdaptiveAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.actions,
    this.leading,
    this.centerTitle = false,
  });

  @override
  Size get preferredSize =>
      Size.fromHeight(subtitle != null ? kToolbarHeight + 8 : kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isIOS = _isIOSPlatform(context);

    return AppBar(
      centerTitle: isIOS || centerTitle,
      leading: leading,
      title: subtitle == null
          ? Text(title)
          : Column(
              crossAxisAlignment: isIOS
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: theme.textTheme.titleMedium),
                Text(
                  subtitle!,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
      actions: actions,
    );
  }
}

/// Platform-adaptive bottom / side navigation bar:
/// - iOS 26+: native `UITabBar` with Liquid Glass & SF Symbols (`IOS26NativeTabBar`)
/// - iOS <26: translucent `CupertinoTabBar`
/// - Android compact (<600dp): Material 3 `NavigationBar`
/// - Android / iPad medium & expanded (>=600dp): `NavigationRail`
class AdaptiveNavigationBar extends StatelessWidget {
  final List<AdaptiveNavDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool hideWhenModalOpen;

  const AdaptiveNavigationBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    this.hideWhenModalOpen = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isIOS = _isIOSPlatform(context);

    if (isIOS && _isNativeIOS26Runtime()) {
      return ValueListenableBuilder<int>(
        valueListenable: AdaptiveModalCoordinator.openModalCount,
        builder: (context, modalCount, _) {
          return apu.IOS26NativeTabBar(
            destinations: destinations
                .map(
                  (d) => apu.AdaptiveNavigationDestination(
                    icon: d.sfSymbol,
                    selectedIcon: d.sfSelectedSymbol,
                    label: d.label,
                    badgeCount: d.badgeCount,
                  ),
                )
                .toList(),
            selectedIndex: selectedIndex,
            hidden: hideWhenModalOpen && modalCount > 0,
            tint: theme.colorScheme.primary,
            unselectedItemTint: theme.colorScheme.onSurfaceVariant,
            onTap: (i) {
              AppMotion.hapticSelection();
              onSelected(i);
            },
          );
        },
      );
    }

    if (isIOS) {
      return CupertinoTabBar(
        currentIndex: selectedIndex,
        activeColor: theme.colorScheme.primary,
        inactiveColor: theme.colorScheme.onSurfaceVariant,
        backgroundColor: theme.colorScheme.surface.withAlpha(235),
        onTap: (i) {
          AppMotion.hapticSelection();
          onSelected(i);
        },
        items: destinations
            .map(
              (d) => BottomNavigationBarItem(
                icon: Icon(d.materialIcon),
                activeIcon: Icon(d.materialSelectedIcon),
                label: d.label,
              ),
            )
            .toList(),
      );
    }

    return NavigationBar(
      selectedIndex: selectedIndex,
      onDestinationSelected: onSelected,
      destinations: destinations
          .map(
            (d) => NavigationDestination(
              icon: d.badgeCount != null && d.badgeCount! > 0
                  ? Badge.count(
                      count: d.badgeCount!,
                      child: Icon(d.materialIcon),
                    )
                  : Icon(d.materialIcon),
              selectedIcon: Icon(d.materialSelectedIcon),
              label: d.label,
            ),
          )
          .toList(),
    );
  }
}

/// Platform-adaptive top-level scaffold supporting responsive NavigationRail (>=600dp),
/// iOS 26+ native Liquid Glass bottom tab bar / CupertinoTabBar, and Android M3 NavigationBar + FAB.
class AdaptiveScaffold extends StatelessWidget {
  final PreferredSizeWidget? appBar;
  final Widget body;
  final List<AdaptiveNavDestination>? destinations;
  final int selectedIndex;
  final ValueChanged<int>? onDestinationSelected;
  final Widget? androidFloatingActionButton;
  final Widget? bottomBar;

  /// Returns a platform-idiomatic route (`CupertinoPageRoute` preserving edge-swipe
  /// back on Apple platforms; `MaterialPageRoute` using `PredictiveBackPageTransitionsBuilder`
  /// on Android).
  static Route<T> pageRoute<T>(
    BuildContext context, {
    required WidgetBuilder builder,
  }) {
    if (_isIOSPlatform(context)) {
      return CupertinoPageRoute<T>(builder: builder);
    }
    return MaterialPageRoute<T>(builder: builder);
  }

  const AdaptiveScaffold({
    super.key,
    this.appBar,
    required this.body,
    this.destinations,
    this.selectedIndex = 0,
    this.onDestinationSelected,
    this.androidFloatingActionButton,
    this.bottomBar,
  });

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 600;
    final isExpanded = width >= 840;
    final isIOS = _isIOSPlatform(context);
    final hasTabs =
        destinations != null &&
        destinations!.isNotEmpty &&
        onDestinationSelected != null;

    return Scaffold(
      appBar: appBar,
      body: hasTabs && isWide
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: selectedIndex,
                  onDestinationSelected: onDestinationSelected,
                  extended: isExpanded,
                  destinations: destinations!
                      .map(
                        (d) => NavigationRailDestination(
                          icon: Icon(d.materialIcon),
                          selectedIcon: Icon(d.materialSelectedIcon),
                          label: Text(d.label),
                        ),
                      )
                      .toList(),
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ],
            )
          : body,
      bottomNavigationBar:
          bottomBar ??
          (hasTabs && !isWide
              ? AdaptiveNavigationBar(
                  destinations: destinations!,
                  selectedIndex: selectedIndex,
                  onSelected: onDestinationSelected!,
                )
              : null),
      floatingActionButton: isIOS ? null : androidFloatingActionButton,
    );
  }
}

/// Platform-adaptive button honoring 44pt iOS / 48dp Android targets and
/// native iOS 26 UIKit glass/filled styling where supported.
class AdaptiveButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;
  final String? sfSymbol;
  final AdaptiveButtonVariant variant;
  final bool expanded;
  final bool isLoading;

  const AdaptiveButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.sfSymbol,
    this.variant = AdaptiveButtonVariant.primary,
    this.expanded = false,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final isIOS = _isIOSPlatform(context);
    final effectivePressed = isLoading ? null : onPressed;

    Widget buildControl() {
      // Note: IOS26Button title mode fixes width to minSize.width (64pt),
      // which wraps/clips text and non-expanded buttons; only use it when expanded
      // and non-text so text/compact buttons size cleanly to their label.
      if (isIOS &&
          _isNativeIOS26Runtime() &&
          expanded &&
          variant != AdaptiveButtonVariant.text &&
          !isLoading &&
          icon == null &&
          sfSymbol == null) {
        final iOSStyle = switch (variant) {
          AdaptiveButtonVariant.primary =>
            apu.AdaptiveButtonStyle.prominentGlass,
          AdaptiveButtonVariant.tonal => apu.AdaptiveButtonStyle.glass,
          AdaptiveButtonVariant.outlined => apu.AdaptiveButtonStyle.bordered,
          AdaptiveButtonVariant.text => apu.AdaptiveButtonStyle.plain,
          AdaptiveButtonVariant.destructive => apu.AdaptiveButtonStyle.filled,
        };
        return apu.AdaptiveButton(
          onPressed: effectivePressed,
          label: label,
          style: iOSStyle,
          color: variant == AdaptiveButtonVariant.destructive
              ? theme.colorScheme.error
              : theme.colorScheme.primary,
          textColor: switch (variant) {
            AdaptiveButtonVariant.primary => theme.colorScheme.onPrimary,
            AdaptiveButtonVariant.destructive => theme.colorScheme.onError,
            _ => theme.colorScheme.primary,
          },
          size: apu.AdaptiveButtonSize.large,
          enabled: effectivePressed != null,
          minSize: Size(64, tokens.minTouchTarget),
        );
      }

      if (isIOS) {
        final content = Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isLoading) ...[
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator.adaptive(strokeWidth: 2),
              ),
              const SizedBox(width: 8),
            ] else if (icon != null) ...[
              Icon(icon, size: 18),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        );

        final wrapped = switch (variant) {
          AdaptiveButtonVariant.primary => CupertinoButton.filled(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            minimumSize: Size(44, tokens.minTouchTarget),
            onPressed: effectivePressed == null
                ? null
                : () {
                    AppMotion.hapticLight();
                    effectivePressed();
                  },
            child: content,
          ),
          AdaptiveButtonVariant.destructive => CupertinoButton(
            color: theme.colorScheme.error,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            minimumSize: Size(44, tokens.minTouchTarget),
            onPressed: effectivePressed == null
                ? null
                : () {
                    AppMotion.hapticMedium();
                    effectivePressed();
                  },
            child: content,
          ),
          AdaptiveButtonVariant.tonal => CupertinoButton.tinted(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            minimumSize: Size(44, tokens.minTouchTarget),
            onPressed: effectivePressed,
            child: content,
          ),
          AdaptiveButtonVariant.outlined => OutlinedButton(
            onPressed: effectivePressed,
            child: content,
          ),
          AdaptiveButtonVariant.text => CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            minimumSize: Size(44, tokens.minTouchTarget),
            onPressed: effectivePressed,
            child: content,
          ),
        };
        return wrapped;
      }

      // Android Material 3 buttons
      final textWidget = Text(label);
      final leadingIcon = isLoading
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
            )
          : (icon != null ? Icon(icon, size: 18) : null);
      return switch (variant) {
        AdaptiveButtonVariant.primary =>
          leadingIcon != null
              ? FilledButton.icon(
                  onPressed: effectivePressed,
                  icon: leadingIcon,
                  label: textWidget,
                )
              : FilledButton(onPressed: effectivePressed, child: textWidget),
        AdaptiveButtonVariant.tonal =>
          leadingIcon != null
              ? FilledButton.tonalIcon(
                  onPressed: effectivePressed,
                  icon: leadingIcon,
                  label: textWidget,
                )
              : FilledButton.tonal(
                  onPressed: effectivePressed,
                  child: textWidget,
                ),
        AdaptiveButtonVariant.outlined =>
          leadingIcon != null
              ? OutlinedButton.icon(
                  onPressed: effectivePressed,
                  icon: leadingIcon,
                  label: textWidget,
                )
              : OutlinedButton(onPressed: effectivePressed, child: textWidget),
        AdaptiveButtonVariant.text =>
          leadingIcon != null
              ? TextButton.icon(
                  onPressed: effectivePressed,
                  icon: leadingIcon,
                  label: textWidget,
                )
              : TextButton(onPressed: effectivePressed, child: textWidget),
        AdaptiveButtonVariant.destructive =>
          leadingIcon != null
              ? FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.error,
                    foregroundColor: theme.colorScheme.onError,
                  ),
                  onPressed: effectivePressed,
                  icon: leadingIcon,
                  label: textWidget,
                )
              : FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.error,
                    foregroundColor: theme.colorScheme.onError,
                  ),
                  onPressed: effectivePressed,
                  child: textWidget,
                ),
      };
    }

    final ctrl = buildControl();
    return expanded ? SizedBox(width: double.infinity, child: ctrl) : ctrl;
  }
}

/// Platform-adaptive switch (`UISwitch` on iOS 26+, `CupertinoSwitch` on iOS <26,
/// Material 3 `Switch` on Android) with subtle haptic confirmation.
class AdaptiveSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;

  const AdaptiveSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final handler = onChanged == null
        ? null
        : (bool v) {
            AppMotion.hapticLight();
            onChanged!(v);
          };

    if (_isIOSPlatform(context)) {
      if (_isNativeIOS26Runtime()) {
        return apu.AdaptiveSwitch(
          value: value,
          onChanged: handler,
          activeColor: scheme.primary,
        );
      }
      return CupertinoSwitch(
        value: value,
        activeTrackColor: scheme.primary,
        onChanged: handler,
      );
    }

    return Switch(value: value, onChanged: handler);
  }
}

class AdaptiveSwitchTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final EdgeInsetsGeometry? contentPadding;

  const AdaptiveSwitchTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    required this.value,
    required this.onChanged,
    this.contentPadding,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding:
          contentPadding ??
          const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: leading,
      title: Text(title, style: theme.textTheme.bodyLarge),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
      trailing: AdaptiveSwitch(value: value, onChanged: onChanged),
      onTap: onChanged == null ? null : () => onChanged!(!value),
    );
  }
}

/// Platform-adaptive segmented control (`UISegmentedControl` on iOS 26+,
/// `CupertinoSlidingSegmentedControl` on iOS <26, Material 3 `SegmentedButton` on Android).
class AdaptiveSegmentedControl<T extends Object> extends StatelessWidget {
  final List<T> values;
  final Map<T, String> labels;
  final Map<T, IconData>? icons;
  final T selected;
  final ValueChanged<T> onChanged;

  const AdaptiveSegmentedControl({
    super.key,
    required this.values,
    required this.labels,
    this.icons,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final isIOS = _isIOSPlatform(context);
    final selectedIdx = values.indexOf(selected).clamp(0, values.length - 1);

    if (isIOS && _isNativeIOS26Runtime()) {
      return apu.AdaptiveSegmentedControl(
        labels: values.map((v) => labels[v] ?? '').toList(),
        selectedIndex: selectedIdx,
        height: 36,
        color: Theme.of(context).colorScheme.primary,
        onValueChanged: (idx) {
          AppMotion.hapticSelection();
          onChanged(values[idx]);
        },
      );
    }

    if (isIOS) {
      return SizedBox(
        width: double.infinity,
        child: CupertinoSlidingSegmentedControl<T>(
          groupValue: selected,
          children: {
            for (final v in values)
              v: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Text(
                  labels[v] ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          },
          onValueChanged: (v) {
            if (v != null) {
              AppMotion.hapticSelection();
              onChanged(v);
            }
          },
        ),
      );
    }

    return SegmentedButton<T>(
      showSelectedIcon: false,
      segments: values
          .map(
            (v) => ButtonSegment<T>(
              value: v,
              icon: icons?[v] != null ? Icon(icons![v], size: 16) : null,
              label: Text(
                labels[v] ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      selected: {selected},
      onSelectionChanged: (sel) {
        if (sel.isNotEmpty) {
          AppMotion.hapticSelection();
          onChanged(sel.first);
        }
      },
    );
  }
}

/// Platform-adaptive overflow / context menu (`UIMenu` on iOS 26+,
/// `CupertinoActionSheet` on iOS <26, Material `PopupMenuButton` on Android).
class AdaptiveMenu<T> extends StatelessWidget {
  final List<AdaptiveMenuItem<T>> items;
  final ValueChanged<T> onSelected;
  final IconData icon;
  final String tooltip;

  const AdaptiveMenu({
    super.key,
    required this.items,
    required this.onSelected,
    this.icon = Icons.more_vert,
    this.tooltip = 'More options',
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isIOS = _isIOSPlatform(context);

    if (isIOS) {
      return IconButton(
        tooltip: tooltip,
        icon: Icon(
          icon == Icons.more_vert ? CupertinoIcons.ellipsis_circle : icon,
        ),
        onPressed: () {
          showCupertinoModalPopup<void>(
            context: context,
            builder: (ctx) => CupertinoActionSheet(
              actions: items
                  .map(
                    (item) => CupertinoActionSheetAction(
                      isDestructiveAction: item.destructive,
                      onPressed: () {
                        Navigator.pop(ctx);
                        onSelected(item.value);
                      },
                      child: Text(item.label),
                    ),
                  )
                  .toList(),
              cancelButton: CupertinoActionSheetAction(
                isDefaultAction: true,
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
            ),
          );
        },
      );
    }

    return PopupMenuButton<T>(
      tooltip: tooltip,
      icon: Icon(icon),
      onSelected: onSelected,
      itemBuilder: (context) => items
          .map(
            (item) => PopupMenuItem<T>(
              value: item.value,
              child: Row(
                children: [
                  Icon(
                    item.materialIcon,
                    size: 20,
                    color: item.destructive
                        ? theme.colorScheme.error
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      item.label,
                      style: item.destructive
                          ? TextStyle(color: theme.colorScheme.error)
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
    );
  }
}

/// Platform-adaptive modal sheet container that coordinates native iOS platform-view
/// visibility, handles keyboard insets, and honors bottom safe areas.
class AdaptiveSheet {
  AdaptiveSheet._();

  static Future<T?> show<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool isScrollControlled = true,
    bool useRootNavigator = false,
  }) {
    return AdaptiveModalCoordinator.track(() {
      return showModalBottomSheet<T>(
        context: context,
        isScrollControlled: isScrollControlled,
        useSafeArea: true,
        useRootNavigator: useRootNavigator,
        showDragHandle: true,
        builder: builder,
      );
    });
  }

  static Future<T?> showActions<T>({
    required BuildContext context,
    required String title,
    String? message,
    required List<AdaptiveActionSheetOption<T>> options,
    String cancelLabel = 'Cancel',
  }) {
    final isIOS = _isIOSPlatform(context);
    return AdaptiveModalCoordinator.track(() {
      if (isIOS) {
        return showCupertinoModalPopup<T>(
          context: context,
          builder: (ctx) => CupertinoActionSheet(
            title: Text(title),
            message: message == null ? null : Text(message),
            actions: options
                .map(
                  (opt) => CupertinoActionSheetAction(
                    isDestructiveAction: opt.destructive,
                    onPressed: () => Navigator.pop(ctx, opt.value),
                    child: Text(opt.label),
                  ),
                )
                .toList(),
            cancelButton: CupertinoActionSheetAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(ctx),
              child: Text(cancelLabel),
            ),
          ),
        );
      }

      return showModalBottomSheet<T>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        builder: (ctx) {
          final theme = Theme.of(ctx);
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Text(title, style: theme.textTheme.titleMedium),
                  ),
                  if (message != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      child: Text(
                        message,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  ...options.map(
                    (opt) => ListTile(
                      leading: Icon(
                        opt.icon,
                        color: opt.destructive
                            ? theme.colorScheme.error
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                      title: Text(
                        opt.label,
                        style: opt.destructive
                            ? TextStyle(color: theme.colorScheme.error)
                            : null,
                      ),
                      subtitle: opt.subtitle == null
                          ? null
                          : Text(opt.subtitle!),
                      onTap: () => Navigator.pop(ctx, opt.value),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    });
  }
}

/// Platform-adaptive confirmation and alert dialogs respecting OS button order
/// (iOS Cancel leading / Confirm trailing; Material Dismiss left / Confirm right).
class AdaptiveDialog {
  AdaptiveDialog._();

  static Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Confirm',
    String cancelLabel = 'Cancel',
    bool destructive = false,
  }) async {
    final isIOS = _isIOSPlatform(context);
    final res = await AdaptiveModalCoordinator.track(() {
      return showAdaptiveDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog.adaptive(
          title: Text(title),
          content: Text(message),
          actions: [
            if (isIOS) ...[
              CupertinoDialogAction(
                isDefaultAction: !destructive,
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(cancelLabel),
              ),
              CupertinoDialogAction(
                isDestructiveAction: destructive,
                isDefaultAction: destructive,
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(confirmLabel),
              ),
            ] else ...[
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(cancelLabel),
              ),
              destructive
                  ? FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Theme.of(ctx).colorScheme.error,
                        foregroundColor: Theme.of(ctx).colorScheme.onError,
                      ),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(confirmLabel),
                    )
                  : FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(confirmLabel),
                    ),
            ],
          ],
        ),
      );
    });
    return res ?? false;
  }

  static Future<T?> show<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  }) {
    return AdaptiveModalCoordinator.track(() {
      return showAdaptiveDialog<T>(
        context: context,
        barrierDismissible: barrierDismissible,
        builder: builder,
      );
    });
  }
}

/// Platform-adaptive text field enforcing visible outline containers,
/// mobile tap-outside dismissal, and accessible field labels.
class AdaptiveTextField extends StatelessWidget {
  final TextEditingController? controller;
  final String label;
  final String? hint;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final String? prefixText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final TextCapitalization textCapitalization;
  final bool obscureText;
  final bool autofocus;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final int maxLines;
  final TextStyle? style;

  const AdaptiveTextField({
    super.key,
    this.controller,
    required this.label,
    this.hint,
    this.prefixIcon,
    this.suffixIcon,
    this.prefixText,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.textCapitalization = TextCapitalization.none,
    this.obscureText = false,
    this.autofocus = false,
    this.validator,
    this.onChanged,
    this.onSubmitted,
    this.maxLines = 1,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      autofocus: autofocus,
      obscureText: obscureText,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      autofillHints: autofillHints,
      textCapitalization: textCapitalization,
      maxLines: maxLines,
      style: style,
      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      onChanged: onChanged,
      onFieldSubmitted: onSubmitted,
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: prefixIcon,
        suffixIcon: suffixIcon,
        prefixText: prefixText,
      ),
    );
  }
}

/// Platform-adaptive date picker (Cupertino wheel sheet on iOS, Material dialog on Android).
class AdaptiveDatePicker {
  AdaptiveDatePicker._();

  static Future<DateTime?> show({
    required BuildContext context,
    required DateTime initialDate,
    DateTime? firstDate,
    DateTime? lastDate,
  }) async {
    final minDate = firstDate ?? DateTime(2000);
    final maxDate = lastDate ?? DateTime(2100);

    if (_isIOSPlatform(context)) {
      return AdaptiveModalCoordinator.track(() async {
        DateTime temp = initialDate;
        final confirmed = await showCupertinoModalPopup<bool>(
          context: context,
          builder: (ctx) {
            final theme = Theme.of(ctx);
            return Container(
              height: 300,
              color: theme.colorScheme.surface,
              child: SafeArea(
                top: false,
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        CupertinoButton(
                          child: const Text('Cancel'),
                          onPressed: () => Navigator.pop(ctx, false),
                        ),
                        CupertinoButton(
                          child: const Text('Done'),
                          onPressed: () => Navigator.pop(ctx, true),
                        ),
                      ],
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: CupertinoDatePicker(
                        mode: CupertinoDatePickerMode.date,
                        initialDateTime: initialDate,
                        minimumDate: minDate,
                        maximumDate: maxDate,
                        onDateTimeChanged: (d) => temp = d,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
        return confirmed == true ? temp : null;
      });
    }

    return AdaptiveModalCoordinator.track(() {
      return showDatePicker(
        context: context,
        initialDate: initialDate,
        firstDate: minDate,
        lastDate: maxDate,
      );
    });
  }
}

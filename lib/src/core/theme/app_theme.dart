import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pennypilot/src/core/theme/app_tokens.dart';

export 'package:pennypilot/src/core/theme/app_tokens.dart';

class AppTheme {
  // Editorial Ledger Ink: Deep Pine primary + Slate Navy secondary
  static const Color seedColor = Color(0xFF0E6B5C);
  static const Color secondaryColor = Color(0xFF2B4C7E);

  static bool isCupertinoPlatform(BuildContext context) {
    final p = Theme.of(context).platform;
    return p == TargetPlatform.iOS || p == TargetPlatform.macOS;
  }

  /// Ensures all Material 3 surfaceContainer* and text contrast roles remain
  /// strictly monotonic for the target brightness, preventing stale Android
  /// DynamicColor plugins from leaving light surfaces in dark mode.
  static ColorScheme normalizeColorScheme(
    ColorScheme? dynamicColorScheme, {
    required Brightness brightness,
    bool isOled = false,
  }) {
    final fallbackSeed = dynamicColorScheme?.primary ?? seedColor;
    final generated = ColorScheme.fromSeed(
      seedColor: fallbackSeed,
      secondary: dynamicColorScheme?.secondary ?? secondaryColor,
      brightness: brightness,
    );

    if (brightness == Brightness.light) {
      return generated.copyWith(
        primary: dynamicColorScheme?.primary ?? generated.primary,
        onPrimary: dynamicColorScheme?.onPrimary ?? generated.onPrimary,
        primaryContainer:
            dynamicColorScheme?.primaryContainer ?? generated.primaryContainer,
        onPrimaryContainer: dynamicColorScheme?.onPrimaryContainer ??
            generated.onPrimaryContainer,
        secondary: dynamicColorScheme?.secondary ?? generated.secondary,
        onSecondary: dynamicColorScheme?.onSecondary ?? generated.onSecondary,
        secondaryContainer: dynamicColorScheme?.secondaryContainer ??
            generated.secondaryContainer,
        onSecondaryContainer: dynamicColorScheme?.onSecondaryContainer ??
            generated.onSecondaryContainer,
        surface: const Color(0xFFF6F8F7),
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: const Color(0xFFF0F4F2),
        surfaceContainer: const Color(0xFFE9EEEC),
        surfaceContainerHigh: const Color(0xFFE1E8E5),
        surfaceContainerHighest: const Color(0xFFD8E0DD),
        onSurface: const Color(0xFF141A18),
        onSurfaceVariant: const Color(0xFF475450),
        outline: const Color(0xFF707D78),
        outlineVariant: const Color(0xFFC5CFCA),
      );
    }

    // Dark mode: rich slate-ink surfaces (never harsh black inversion unless OLED)
    if (isOled) {
      return generated.copyWith(
        primary: dynamicColorScheme?.primary ?? generated.primary,
        onPrimary: dynamicColorScheme?.onPrimary ?? generated.onPrimary,
        primaryContainer:
            dynamicColorScheme?.primaryContainer ?? generated.primaryContainer,
        onPrimaryContainer: dynamicColorScheme?.onPrimaryContainer ??
            generated.onPrimaryContainer,
        surface: Colors.black,
        surfaceContainerLowest: Colors.black,
        surfaceContainerLow: const Color(0xFF0B0F12),
        surfaceContainer: const Color(0xFF12181C),
        surfaceContainerHigh: const Color(0xFF192126),
        surfaceContainerHighest: const Color(0xFF222C32),
        onSurface: const Color(0xFFEDF2F4),
        onSurfaceVariant: const Color(0xFFA2B1BA),
        outline: const Color(0xFF5D6B73),
        outlineVariant: const Color(0xFF283238),
      );
    }

    return generated.copyWith(
      primary: dynamicColorScheme?.primary ?? generated.primary,
      onPrimary: dynamicColorScheme?.onPrimary ?? generated.onPrimary,
      primaryContainer:
          dynamicColorScheme?.primaryContainer ?? generated.primaryContainer,
      onPrimaryContainer: dynamicColorScheme?.onPrimaryContainer ??
          generated.onPrimaryContainer,
      surface: const Color(0xFF0F1417),
      surfaceContainerLowest: const Color(0xFF0B1012),
      surfaceContainerLow: const Color(0xFF161D21),
      surfaceContainer: const Color(0xFF1C2429),
      surfaceContainerHigh: const Color(0xFF232D33),
      surfaceContainerHighest: const Color(0xFF2C3840),
      onSurface: const Color(0xFFECF1F4),
      onSurfaceVariant: const Color(0xFFA3B3BD),
      outline: const Color(0xFF6B7B85),
      outlineVariant: const Color(0xFF2F3A42),
    );
  }

  /// Generate light theme with optional harmonized Android Dynamic Color.
  static ThemeData lightTheme(
    ColorScheme? dynamicColorScheme, {
    TargetPlatform? platformOverride,
  }) {
    final scheme = normalizeColorScheme(
      dynamicColorScheme,
      brightness: Brightness.light,
    );
    return _buildTheme(
      scheme: scheme,
      brightness: Brightness.light,
      isOled: false,
      platformOverride: platformOverride,
    );
  }

  /// Generate dark theme with optional harmonized Android Dynamic Color and OLED mode.
  static ThemeData darkTheme(
    ColorScheme? dynamicColorScheme, {
    bool isOled = false,
    TargetPlatform? platformOverride,
  }) {
    final scheme = normalizeColorScheme(
      dynamicColorScheme,
      brightness: Brightness.dark,
      isOled: isOled,
    );
    return _buildTheme(
      scheme: scheme,
      brightness: Brightness.dark,
      isOled: isOled,
      platformOverride: platformOverride,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme scheme,
    required Brightness brightness,
    required bool isOled,
    TargetPlatform? platformOverride,
  }) {
    final targetPlatform = platformOverride ?? defaultTargetPlatform;
    final isCupertino = targetPlatform == TargetPlatform.iOS ||
        targetPlatform == TargetPlatform.macOS;
    final tokens = isCupertino ? AppTokens.cupertino : AppTokens.material;
    final finColors = brightness == Brightness.dark
        ? FinancialColors.dark(scheme, isOled: isOled)
        : FinancialColors.light(scheme);

    return ThemeData(
      useMaterial3: true,
      platform: platformOverride,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      textTheme: _buildTextTheme(scheme, brightness),
      extensions: [tokens, finColors],
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        centerTitle: isCupertino,
        elevation: 0,
        scrolledUnderElevation: isCupertino ? 0 : 1,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: isCupertino ? Colors.transparent : scheme.surfaceTint,
        systemOverlayStyle: brightness == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: finColors.surfaceCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusCard),
          side: BorderSide(color: finColors.hairlineBorder),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          minimumSize: Size(64, tokens.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.radiusControl),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: Size(64, tokens.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.radiusControl),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: Size(64, tokens.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          side: BorderSide(color: scheme.outline.withAlpha(140)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.radiusControl),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: Size(44, isCupertino ? 44 : 40),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.radiusSm),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: brightness == Brightness.dark
            ? scheme.surfaceContainer
            : scheme.surfaceContainerLowest,
        labelStyle: TextStyle(color: scheme.onSurfaceVariant),
        hintStyle: TextStyle(color: scheme.onSurfaceVariant.withAlpha(170)),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(tokens.radiusControl),
          borderSide: BorderSide(color: scheme.outline.withAlpha(140)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(tokens.radiusControl),
          borderSide: BorderSide(color: scheme.outline.withAlpha(140)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(tokens.radiusControl),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(tokens.radiusControl),
          borderSide: BorderSide(color: scheme.error, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(tokens.radiusControl),
          borderSide: BorderSide(color: scheme.error, width: 2),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusSm),
        ),
        side: BorderSide(color: finColors.hairlineBorder),
        backgroundColor: scheme.surfaceContainerLow,
        selectedColor: scheme.secondaryContainer,
        labelStyle: TextStyle(color: scheme.onSurface),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusControl),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusSheet),
        ),
        elevation: 2,
        backgroundColor: scheme.surfaceContainerHigh,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(tokens.radiusSheet),
          ),
        ),
        backgroundColor: scheme.surface,
        showDragHandle: true,
        elevation: 0,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        elevation: 0,
        backgroundColor: scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.secondaryContainer,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: scheme.onSecondaryContainer,
            );
          }
          return TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: scheme.onSurfaceVariant,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        indicatorColor: scheme.secondaryContainer,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 1,
        highlightElevation: 2,
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusCard),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: Size(tokens.minTouchTarget, tokens.minTouchTarget),
          padding: const EdgeInsets.all(10),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: finColors.hairlineBorder,
        thickness: 1,
        space: 1,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.onPrimary;
          }
          return scheme.outline;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.primary;
          }
          return scheme.surfaceContainerHigh;
        }),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusControl),
        ),
      ),
    );
  }

  /// Matching CupertinoThemeData derived cleanly from Material ColorScheme.
  static CupertinoThemeData cupertinoTheme(
    ColorScheme scheme,
    Brightness brightness,
  ) {
    return CupertinoThemeData(
      brightness: brightness,
      primaryColor: scheme.primary,
      primaryContrastingColor: scheme.onPrimary,
      scaffoldBackgroundColor: scheme.surface,
      barBackgroundColor: scheme.surface.withAlpha(235),
      textTheme: CupertinoTextThemeData(
        primaryColor: scheme.primary,
        textStyle: TextStyle(
          fontSize: 16,
          height: 1.4,
          color: scheme.onSurface,
        ),
        navTitleTextStyle: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
        navLargeTitleTextStyle: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          color: scheme.onSurface,
        ),
      ),
    );
  }

  /// Intentional 5-step typographic scale built on native system font families
  /// (San Francisco on iOS/macOS, Roboto on Android) for immediate startup and native feel.
  static TextTheme _buildTextTheme(ColorScheme scheme, Brightness brightness) {
    final base = brightness == Brightness.light
        ? Typography.material2021().black
        : Typography.material2021().white;

    final display = TextStyle(
      fontSize: 28,
      height: 34 / 28,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.5,
      color: scheme.onSurface,
    );
    final titleLg = TextStyle(
      fontSize: 20,
      height: 26 / 20,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
      color: scheme.onSurface,
    );
    final titleMd = TextStyle(
      fontSize: 16,
      height: 22 / 16,
      fontWeight: FontWeight.w600,
      color: scheme.onSurface,
    );
    final body = TextStyle(
      fontSize: 15,
      height: 22 / 15,
      fontWeight: FontWeight.w400,
      color: scheme.onSurface,
    );
    final label = TextStyle(
      fontSize: 12,
      height: 16 / 12,
      fontWeight: FontWeight.w600,
      color: scheme.onSurfaceVariant,
    );

    return base.copyWith(
      displayLarge: display.copyWith(fontSize: 32, height: 38 / 32),
      displayMedium: display,
      displaySmall: display.copyWith(fontSize: 24, height: 30 / 24),
      headlineLarge: display,
      headlineMedium: display.copyWith(fontSize: 24, height: 30 / 24),
      headlineSmall: titleLg,
      titleLarge: titleLg,
      titleMedium: titleMd,
      titleSmall: body.copyWith(fontWeight: FontWeight.w600),
      bodyLarge: body.copyWith(fontSize: 16, height: 24 / 16),
      bodyMedium: body,
      bodySmall: label.copyWith(fontWeight: FontWeight.w400),
      labelLarge: body.copyWith(fontWeight: FontWeight.w600),
      labelMedium: label,
      labelSmall: label,
    );
  }

  /// Apply tabular numerals to any existing TextStyle so amounts align vertically.
  static TextStyle tabularStyle(
    TextStyle? base, {
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
  }) {
    return (base ?? const TextStyle()).copyWith(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  /// Monospaced / tabular text style for financial currency values.
  static TextStyle monospaceAmount(
    BuildContext context, {
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
  }) {
    final theme = Theme.of(context);
    return tabularStyle(
      theme.textTheme.bodyLarge,
      fontSize: fontSize ?? 16,
      fontWeight: fontWeight ?? FontWeight.w600,
      color: color ?? theme.colorScheme.onSurface,
    );
  }

  /// Confidence level semantic color backed by FinancialColors tokens.
  static Color getConfidenceColor(BuildContext context, String confidence) {
    final fin = FinancialColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    switch (confidence.toLowerCase()) {
      case 'high':
        return fin.positive;
      case 'medium':
        return fin.warning;
      case 'low':
        return scheme.outline;
      default:
        return scheme.onSurfaceVariant;
    }
  }

  /// Lifecycle state semantic color backed by FinancialColors tokens.
  static Color getLifecycleColor(BuildContext context, String state) {
    final fin = FinancialColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    switch (state.toLowerCase()) {
      case 'active':
        return fin.positive;
      case 'trial':
        return fin.transfer;
      case 'paused':
        return fin.warning;
      case 'ended':
      case 'cancelled':
        return scheme.outline;
      default:
        return scheme.onSurfaceVariant;
    }
  }
}

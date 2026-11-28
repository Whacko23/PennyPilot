import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shared spacing, corner radius, touch target, and motion tokens across PennyPilot.
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    this.spaceXs = 4,
    this.spaceSm = 8,
    this.spaceMd = 12,
    this.spaceLg = 16,
    this.spaceXl = 24,
    this.spaceXxl = 32,
    this.radiusSm = 8,
    this.radiusControl = 12,
    this.radiusCard = 16,
    this.radiusSheet = 24,
    this.minTouchTarget = 48,
  });

  final double spaceXs;
  final double spaceSm;
  final double spaceMd;
  final double spaceLg;
  final double spaceXl;
  final double spaceXxl;

  final double radiusSm;
  final double radiusControl;
  final double radiusCard;
  final double radiusSheet;

  final double minTouchTarget;

  static const AppTokens material = AppTokens(minTouchTarget: 48);
  static const AppTokens cupertino = AppTokens(
    radiusCard: 14,
    radiusControl: 10,
    minTouchTarget: 44,
  );

  static AppTokens of(BuildContext context) {
    final ext = Theme.of(context).extension<AppTokens>();
    if (ext != null) return ext;
    final platform = Theme.of(context).platform;
    return (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS)
        ? cupertino
        : material;
  }

  @override
  AppTokens copyWith({
    double? spaceXs,
    double? spaceSm,
    double? spaceMd,
    double? spaceLg,
    double? spaceXl,
    double? spaceXxl,
    double? radiusSm,
    double? radiusControl,
    double? radiusCard,
    double? radiusSheet,
    double? minTouchTarget,
  }) {
    return AppTokens(
      spaceXs: spaceXs ?? this.spaceXs,
      spaceSm: spaceSm ?? this.spaceSm,
      spaceMd: spaceMd ?? this.spaceMd,
      spaceLg: spaceLg ?? this.spaceLg,
      spaceXl: spaceXl ?? this.spaceXl,
      spaceXxl: spaceXxl ?? this.spaceXxl,
      radiusSm: radiusSm ?? this.radiusSm,
      radiusControl: radiusControl ?? this.radiusControl,
      radiusCard: radiusCard ?? this.radiusCard,
      radiusSheet: radiusSheet ?? this.radiusSheet,
      minTouchTarget: minTouchTarget ?? this.minTouchTarget,
    );
  }

  @override
  AppTokens lerp(covariant AppTokens? other, double t) {
    if (other == null) return this;
    return t < 0.5 ? this : other;
  }
}

/// Semantic color roles for financial ledgers, budgets, warnings, and containers.
@immutable
class FinancialColors extends ThemeExtension<FinancialColors> {
  const FinancialColors({
    required this.positive,
    required this.positiveContainer,
    required this.onPositiveContainer,
    required this.warning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.negative,
    required this.negativeContainer,
    required this.onNegativeContainer,
    required this.transfer,
    required this.transferContainer,
    required this.onTransferContainer,
    required this.surfaceCard,
    required this.surfaceCardElevated,
    required this.hairlineBorder,
  });

  final Color positive;
  final Color positiveContainer;
  final Color onPositiveContainer;

  final Color warning;
  final Color warningContainer;
  final Color onWarningContainer;

  final Color negative;
  final Color negativeContainer;
  final Color onNegativeContainer;

  final Color transfer;
  final Color transferContainer;
  final Color onTransferContainer;

  final Color surfaceCard;
  final Color surfaceCardElevated;
  final Color hairlineBorder;

  factory FinancialColors.light(ColorScheme scheme) {
    return FinancialColors(
      positive: const Color(0xFF116D45),
      positiveContainer: const Color(0xFFDDF3E8),
      onPositiveContainer: const Color(0xFF0A472C),
      warning: const Color(0xFF9A5B00),
      warningContainer: const Color(0xFFFEF0D1),
      onWarningContainer: const Color(0xFF5C3400),
      negative: scheme.error,
      negativeContainer: scheme.errorContainer,
      onNegativeContainer: scheme.onErrorContainer,
      transfer: const Color(0xFF1E4F8F),
      transferContainer: const Color(0xFFE0ECFA),
      onTransferContainer: const Color(0xFF12325C),
      surfaceCard: scheme.surfaceContainerLowest,
      surfaceCardElevated: scheme.surfaceContainerLow,
      hairlineBorder: scheme.outlineVariant.withAlpha(115),
    );
  }

  factory FinancialColors.dark(ColorScheme scheme, {bool isOled = false}) {
    return FinancialColors(
      positive: const Color(0xFF6EE7B7),
      positiveContainer: const Color(0xFF103828),
      onPositiveContainer: const Color(0xFFB7F4D8),
      warning: const Color(0xFFFBBF24),
      warningContainer: const Color(0xFF3A2906),
      onWarningContainer: const Color(0xFFFDE68A),
      negative: scheme.error,
      negativeContainer: scheme.errorContainer,
      onNegativeContainer: scheme.onErrorContainer,
      transfer: const Color(0xFF93C5FD),
      transferContainer: const Color(0xFF172C47),
      onTransferContainer: const Color(0xFFDBEAFE),
      surfaceCard: isOled
          ? const Color(0xFF0B0F12)
          : scheme.surfaceContainerLow,
      surfaceCardElevated: isOled
          ? const Color(0xFF141B20)
          : scheme.surfaceContainer,
      hairlineBorder: scheme.outlineVariant.withAlpha(isOled ? 120 : 88),
    );
  }

  static FinancialColors of(BuildContext context) {
    final ext = Theme.of(context).extension<FinancialColors>();
    if (ext != null) return ext;
    final theme = Theme.of(context);
    return theme.brightness == Brightness.dark
        ? FinancialColors.dark(theme.colorScheme)
        : FinancialColors.light(theme.colorScheme);
  }

  @override
  FinancialColors copyWith({
    Color? positive,
    Color? positiveContainer,
    Color? onPositiveContainer,
    Color? warning,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? negative,
    Color? negativeContainer,
    Color? onNegativeContainer,
    Color? transfer,
    Color? transferContainer,
    Color? onTransferContainer,
    Color? surfaceCard,
    Color? surfaceCardElevated,
    Color? hairlineBorder,
  }) {
    return FinancialColors(
      positive: positive ?? this.positive,
      positiveContainer: positiveContainer ?? this.positiveContainer,
      onPositiveContainer: onPositiveContainer ?? this.onPositiveContainer,
      warning: warning ?? this.warning,
      warningContainer: warningContainer ?? this.warningContainer,
      onWarningContainer: onWarningContainer ?? this.onWarningContainer,
      negative: negative ?? this.negative,
      negativeContainer: negativeContainer ?? this.negativeContainer,
      onNegativeContainer: onNegativeContainer ?? this.onNegativeContainer,
      transfer: transfer ?? this.transfer,
      transferContainer: transferContainer ?? this.transferContainer,
      onTransferContainer: onTransferContainer ?? this.onTransferContainer,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceCardElevated: surfaceCardElevated ?? this.surfaceCardElevated,
      hairlineBorder: hairlineBorder ?? this.hairlineBorder,
    );
  }

  @override
  FinancialColors lerp(covariant FinancialColors? other, double t) {
    if (other == null) return this;
    return FinancialColors(
      positive: Color.lerp(positive, other.positive, t)!,
      positiveContainer: Color.lerp(
        positiveContainer,
        other.positiveContainer,
        t,
      )!,
      onPositiveContainer: Color.lerp(
        onPositiveContainer,
        other.onPositiveContainer,
        t,
      )!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningContainer: Color.lerp(
        warningContainer,
        other.warningContainer,
        t,
      )!,
      onWarningContainer: Color.lerp(
        onWarningContainer,
        other.onWarningContainer,
        t,
      )!,
      negative: Color.lerp(negative, other.negative, t)!,
      negativeContainer: Color.lerp(
        negativeContainer,
        other.negativeContainer,
        t,
      )!,
      onNegativeContainer: Color.lerp(
        onNegativeContainer,
        other.onNegativeContainer,
        t,
      )!,
      transfer: Color.lerp(transfer, other.transfer, t)!,
      transferContainer: Color.lerp(
        transferContainer,
        other.transferContainer,
        t,
      )!,
      onTransferContainer: Color.lerp(
        onTransferContainer,
        other.onTransferContainer,
        t,
      )!,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t)!,
      surfaceCardElevated: Color.lerp(
        surfaceCardElevated,
        other.surfaceCardElevated,
        t,
      )!,
      hairlineBorder: Color.lerp(hairlineBorder, other.hairlineBorder, t)!,
    );
  }
}

/// Centralized motion & haptic helpers respecting Reduced Motion preferences.
class AppMotion {
  AppMotion._();

  static const Duration fast = Duration(milliseconds: 160);
  static const Duration standard = Duration(milliseconds: 240);
  static const Curve easeOut = Curves.easeOutCubic;

  static Duration duration(BuildContext context, [Duration base = standard]) {
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
      return Duration.zero;
    }
    return base;
  }

  static Future<void> hapticSelection() async {
    if (kIsWeb) return;
    await HapticFeedback.selectionClick();
  }

  static Future<void> hapticLight() async {
    if (kIsWeb) return;
    await HapticFeedback.lightImpact();
  }

  static Future<void> hapticMedium() async {
    if (kIsWeb) return;
    await HapticFeedback.mediumImpact();
  }
}

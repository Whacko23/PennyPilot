import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/backup_provider.dart';
import 'package:pennypilot/src/presentation/providers/budget_provider.dart';
import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/providers/theme_provider.dart';
import 'package:pennypilot/src/presentation/screens/budgets/budgets_screen.dart';
import 'package:pennypilot/src/presentation/screens/settings/backup_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/add_transaction_sheet.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/services/backup_service.dart';
import 'package:pennypilot/src/services/budget_service.dart';
import 'package:pennypilot/src/services/currency_api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'AppTheme.normalizeColorScheme preserves dark surface hierarchy against broken dynamic colors',
    () {
      // Simulate broken Android dynamic dark ColorScheme with overly bright surfaceContainerHigh.
      final brokenDynamic =
          ColorScheme.fromSeed(
            seedColor: Colors.indigo,
            brightness: Brightness.dark,
          ).copyWith(
            surfaceContainerHigh: Colors.white,
            surfaceContainer: Colors.grey.shade200,
          );

      final dark = AppTheme.darkTheme(brokenDynamic);
      expect(
        dark.colorScheme.surfaceContainerHigh.computeLuminance(),
        lessThan(0.1),
      );
      expect(
        dark.colorScheme.surfaceContainer.computeLuminance(),
        lessThan(0.1),
      );
      expect(dark.colorScheme.onSurface.computeLuminance(), greaterThan(0.7));

      final oled = AppTheme.darkTheme(brokenDynamic, isOled: true);
      expect(oled.colorScheme.surface, Colors.black);
      expect(
        oled.extension<FinancialColors>()!.surfaceCard,
        const Color(0xFF0B0F12),
      );

      final light = AppTheme.lightTheme(null);
      expect(light.colorScheme.surface.computeLuminance(), greaterThan(0.8));
      expect(light.extension<FinancialColors>(), isNotNull);
      expect(light.extension<AppTokens>()?.minTouchTarget, 48);
    },
  );

  testWidgets(
    'AdaptiveNavigationBar renders Material NavigationBar on Android and CupertinoTabBar on iOS fallback',
    (tester) async {
      const destinations = [
        AdaptiveNavDestination(
          label: 'Overview',
          materialIcon: Icons.home_outlined,
          materialSelectedIcon: Icons.home,
          sfSymbol: 'house',
          sfSelectedSymbol: 'house.fill',
        ),
        AdaptiveNavDestination(
          label: 'Ledger',
          materialIcon: Icons.list_alt_outlined,
          materialSelectedIcon: Icons.list_alt,
          sfSymbol: 'list.bullet',
          sfSelectedSymbol: 'list.bullet',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('nav-android'),
          theme: AppTheme.lightTheme(
            null,
            platformOverride: TargetPlatform.android,
          ),
          home: Scaffold(
            bottomNavigationBar: AdaptiveNavigationBar(
              destinations: destinations,
              selectedIndex: 0,
              onSelected: (_) {},
            ),
          ),
        ),
      );
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(CupertinoTabBar), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('nav-ios'),
          theme: AppTheme.lightTheme(
            null,
            platformOverride: TargetPlatform.iOS,
          ),
          home: Scaffold(
            bottomNavigationBar: AdaptiveNavigationBar(
              destinations: destinations,
              selectedIndex: 0,
              onSelected: (_) {},
            ),
          ),
        ),
      );
      expect(find.byType(CupertinoTabBar), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AdaptiveSwitch, AdaptiveSegmentedControl, and AdaptiveDialog follow platform idioms',
    (tester) async {
      var switchVal = false;
      var segVal = 'a';

      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('controls-ios'),
          theme: AppTheme.lightTheme(
            null,
            platformOverride: TargetPlatform.iOS,
          ),
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: Column(
                children: [
                  AdaptiveSwitch(
                    value: switchVal,
                    onChanged: (v) => setState(() => switchVal = v),
                  ),
                  AdaptiveSegmentedControl<String>(
                    values: const ['a', 'b'],
                    labels: const {'a': 'One', 'b': 'Two'},
                    selected: segVal,
                    onChanged: (v) => setState(() => segVal = v),
                  ),
                  AdaptiveButton(
                    label: 'Ask',
                    onPressed: () {
                      AdaptiveDialog.confirm(
                        context,
                        title: 'Delete Item?',
                        message: 'Cannot undo.',
                        confirmLabel: 'Delete',
                        destructive: true,
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.byType(CupertinoSwitch), findsOneWidget);
      expect(
        find.byType(CupertinoSlidingSegmentedControl<String>),
        findsOneWidget,
      );

      await tester.tap(find.text('Ask'));
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoDialogAction), findsNWidgets(2));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('controls-android'),
          theme: AppTheme.lightTheme(
            null,
            platformOverride: TargetPlatform.android,
          ),
          home: Scaffold(
            body: Column(
              children: [
                AdaptiveSwitch(value: false, onChanged: (_) {}),
                AdaptiveSegmentedControl<String>(
                  values: const ['a', 'b'],
                  labels: const {'a': 'One', 'b': 'Two'},
                  selected: 'a',
                  onChanged: (_) {},
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.byType(Switch), findsOneWidget);
      expect(find.byType(SegmentedButton<String>), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'BudgetsScreen and AddTransactionSheet tolerate 2.0x text scale without overflow',
    (tester) async {
      SharedPreferences.setMockInitialValues({'currency_code': 'USD'});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('budgets-2x'),
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            categoriesProvider.overrideWith((_) => Stream.value(const [])),
            safeToSpendProvider.overrideWith(
              (_) async => SafeToSpendResult(
                isBudgetSet: true,
                dailySafeAmount: 42.5,
                remainingMonthly: 850,
                totalLimit: 1500,
                spentSoFar: 650,
              ),
            ),
            budgetStatusesProvider.overrideWith((_) async => const []),
            exchangeRatesProvider.overrideWith(
              (_) => Stream.value(CurrencyApiService.fallbackRates),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme(null),
            darkTheme: AppTheme.darkTheme(null),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
              child: const BudgetsScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('addtx-2x'),
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            exchangeRatesProvider.overrideWith(
              (_) => Stream.value(CurrencyApiService.fallbackRates),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme(null),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
              child: const Scaffold(body: AddTransactionSheet()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'BackupScreen renders local status card, export, restore, and verify actions',
    (tester) async {
      final fakeBackup = _FakeBackupService(
        lastInfo: BackupLastInfo(
          exportedAt: DateTime(2026, 11, 27, 23, 30),
          encrypted: true,
          summary: '12 tx • 3 receipt photo(s)',
          locationLabel: 'Saved to Files (pennypilot_encrypted.json)',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [backupServiceProvider.overrideWithValue(fakeBackup)],
          child: MaterialApp(
            theme: AppTheme.lightTheme(null),
            home: const BackupScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Last Local Backup'), findsOneWidget);
      expect(find.textContaining('12 tx • 3 receipt photo(s)'), findsOneWidget);
      expect(find.text('Export Passphrase-Encrypted Backup'), findsOneWidget);
      expect(find.text('Restore Backup (JSON or Encrypted)'), findsOneWidget);
      expect(find.text('Verify Saved Backup File'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

class _FakeBackupService extends Fake implements BackupService {
  final BackupLastInfo? lastInfo;
  _FakeBackupService({this.lastInfo});

  @override
  BackupLastInfo? getLastBackupInfo() => lastInfo;
}

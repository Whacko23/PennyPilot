import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/category_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/providers/theme_provider.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/navigation_provider.dart';
import 'package:pennypilot/src/presentation/screens/transactions/add_transaction_sheet.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';

class PennyPilotApp extends ConsumerStatefulWidget {
  const PennyPilotApp({super.key});

  @override
  ConsumerState<PennyPilotApp> createState() => _PennyPilotAppState();
}

class _PennyPilotAppState extends ConsumerState<PennyPilotApp> {
  bool _showingPopup = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        ref.read(walletTapServiceProvider).initialize();
      }
    });
  }

  Future<void> _processPendingWalletTap() async {
    if (_showingPopup || !mounted) return;
    final walletService = ref.read(walletTapServiceProvider);
    final payload = walletService.consumeNextPending();
    if (payload == null) return;

    final ctx = rootNavigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;

    final isar = ref.read(isarProvider);
    final accountsService = ref.read(accountsDebtServiceProvider);
    final merchantService = ref.read(merchantNormalizationServiceProvider);
    final catService = ref.read(categorizationServiceProvider);
    await merchantService.initializeDefaultRules();
    await catService.initializeDefaultCategories();

    final parsedKind = payload.kindName == 'income'
        ? TransactionKind.income
        : payload.kindName == 'transfer'
            ? TransactionKind.transfer
            : TransactionKind.expense;

    final normalizedMerchant = payload.merchant.isNotEmpty
        ? await merchantService.normalizeMerchantName(payload.merchant)
        : 'Wallet Purchase';
    final matchedCatId = await catService.categorizeMerchant(normalizedMerchant);
    String? catName = payload.categoryHint;
    if (catName == null && matchedCatId != null) {
      final cat = await isar.categoryModels.get(matchedCatId);
      catName = cat?.name;
    }
    final resolvedCategory =
        catName ?? _inferWalletCategory(normalizedMerchant, parsedKind);

    final matchedAccount = (payload.cardHint != null &&
            payload.cardHint!.trim().isNotEmpty)
        ? accountsService.findBestMatch(query: payload.cardHint!)
        : null;

    if ((payload.autosave || walletService.autoSaveEnabled) &&
        payload.amount != null &&
        payload.amount! > 0) {
      final baseCurrency =
          payload.currency ?? ref.read(appStateProvider).currencyCode;
      final tx = TransactionModel()
        ..kind = parsedKind
        ..origin = TransactionOrigin.manual
        ..merchantName = normalizedMerchant
        ..rawMerchantName = payload.merchant
        ..amount = payload.amount!
        ..date = DateTime.now()
        ..category = resolvedCategory
        ..categoryId = matchedCatId
        ..accountId = matchedAccount?.id
        ..currency = baseCurrency
        ..hasLineItems = false
        ..userVerified = true
        ..extractionConfidence = ConfidenceLevel.high
        ..notes = 'Auto-logged via ${payload.sourceDisplayLabel}'
        ..createdAt = DateTime.now()
        ..updatedAt = DateTime.now();

      await isar.writeTxn(() async {
        await isar.transactionModels.put(tx);
      });
      if (matchedAccount != null) {
        await accountsService.applyTransactionToAccounts(
          kind: parsedKind,
          amount: payload.amount!,
          accountId: matchedAccount.id,
        );
      }
      if (ctx.mounted) {
        final sym = CurrencyInfo.getSymbol(baseCurrency);
        ScaffoldMessenger.of(ctx)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'Logged $sym${payload.amount!.toStringAsFixed(2)} at $normalizedMerchant (${payload.sourceDisplayLabel})',
              ),
            ),
          );
      }
      if (walletService.hasPending) {
        await _processPendingWalletTap();
      }
      return;
    }

    if (!ctx.mounted) return;
    _showingPopup = true;
    try {
      await AdaptiveSheet.show<void>(
        context: ctx,
        builder: (_) => AddTransactionSheet(
          initialAmount: payload.amount,
          initialMerchant: normalizedMerchant,
          initialCurrency: payload.currency,
          initialKind: parsedKind,
          initialCategory: resolvedCategory,
          initialAccountId: matchedAccount?.id,
          sourceBadge: payload.sourceDisplayLabel,
        ),
      );
    } finally {
      _showingPopup = false;
      if (mounted && walletService.hasPending) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _processPendingWalletTap();
        });
      }
    }
  }

  String _inferWalletCategory(String merchant, TransactionKind kind) {
    if (kind == TransactionKind.transfer) return 'Account Transfer';
    if (kind == TransactionKind.income) return 'Other';
    final m = merchant.toLowerCase();
    if (RegExp(r'chipotle|starbucks|coffee|cafe|pizza|burger|restaurant|diner|taco|panera|doordash|ubereats|grubhub').hasMatch(m)) {
      return 'Food & Dining';
    }
    if (RegExp(r'uber|lyft|shell|chevron|exxon|gas|fuel|parking|transit|metro').hasMatch(m)) {
      return 'Transportation';
    }
    if (RegExp(r'target|walmart|amazon|costco|best buy|apple|ikea|trader joe|whole foods|kroger|safeway').hasMatch(m)) {
      return 'Shopping';
    }
    if (RegExp(r'cvs|walgreens|pharmacy|clinic|hospital|dental|health').hasMatch(m)) {
      return 'Healthcare';
    }
    return 'Other';
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final themeState = ref.watch(themeModeProvider);
    final walletTap = ref.watch(walletTapServiceProvider);

    if (walletTap.hasPending && !_showingPopup) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _processPendingWalletTap();
      });
    }

    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        final lightTheme = AppTheme.lightTheme(lightDynamic);
        final darkTheme =
            AppTheme.darkTheme(darkDynamic, isOled: themeState.isOledMode);

        return MaterialApp.router(
          title: 'PennyPilot',
          debugShowCheckedModeBanner: false,
          theme: lightTheme,
          darkTheme: darkTheme,
          themeMode: themeState.mode,
          routerConfig: router,
          builder: (context, child) {
            final theme = Theme.of(context);
            final widgetChild = child ?? const SizedBox.shrink();
            if (AppTheme.isCupertinoPlatform(context)) {
              return CupertinoTheme(
                data: AppTheme.cupertinoTheme(
                  theme.colorScheme,
                  theme.brightness,
                ),
                child: widgetChild,
              );
            }
            return widgetChild;
          },
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
        );
      },
    );
  }
}

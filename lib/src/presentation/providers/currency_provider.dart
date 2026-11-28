import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pennypilot/src/presentation/providers/privacy_provider.dart';
import 'package:pennypilot/src/presentation/providers/theme_provider.dart';
import 'package:pennypilot/src/services/currency_api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final currencyApiServiceProvider = Provider<CurrencyApiService>((ref) {
  SharedPreferences? prefs;
  try {
    prefs = ref.watch(sharedPreferencesProvider);
  } catch (_) {}
  return CurrencyApiService(prefs);
});

final exchangeRatesProvider = StreamProvider<Map<String, dynamic>>((ref) async* {
  final currencyApiService = ref.watch(currencyApiServiceProvider);
  final localOnly = ref.watch(isLocalOnlyModeProvider);
  yield currencyApiService.loadCachedOrFallback();
  if (!localOnly) {
    final fresh = await currencyApiService.fetchLiveRatesIfAvailable();
    if (fresh != null) {
      yield fresh;
    }
  }
});

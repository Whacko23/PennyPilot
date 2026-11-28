import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CurrencyApiService {
  static const String _apiUrl = 'https://open.er-api.com/v6/latest/USD';
  static const String _cacheKey = 'cached_exchange_rates_v1';
  static const Duration _defaultTimeout = Duration(seconds: 4);

  /// Offline baseline rates relative to USD so conversion and manual entry
  /// continue functioning seamlessly without network access or in Local-Only Mode.
  static const Map<String, double> fallbackRates = {
    'USD': 1.0,
    'EUR': 0.92,
    'GBP': 0.79,
    'CAD': 1.38,
    'AUD': 1.53,
    'JPY': 154.0,
    'CHF': 0.88,
    'CNY': 7.25,
    'INR': 84.0,
    'MXN': 20.1,
    'BRL': 5.8,
    'KRW': 1395.0,
    'SGD': 1.34,
    'NZD': 1.69,
    'SEK': 10.9,
    'NOK': 11.0,
    'DKK': 6.86,
    'PLN': 4.05,
    'TRY': 34.5,
    'ZAR': 18.1,
  };

  final SharedPreferences? _prefs;
  final _logger = Logger('CurrencyApiService');

  CurrencyApiService([this._prefs]);

  Future<Map<String, dynamic>> getExchangeRates({
    bool localOnly = false,
    Duration timeout = _defaultTimeout,
  }) async {
    if (localOnly) {
      return loadCachedOrFallback();
    }

    final live = await fetchLiveRatesIfAvailable(timeout: timeout);
    return live ?? loadCachedOrFallback();
  }

  Future<Map<String, dynamic>?> fetchLiveRatesIfAvailable({
    Duration timeout = _defaultTimeout,
  }) async {
    try {
      final response = await http.get(Uri.parse(_apiUrl)).timeout(timeout);
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data is Map && data['result'] == 'success' && data['rates'] is Map) {
          final rates = Map<String, dynamic>.from(data['rates'] as Map);
          rates.putIfAbsent('USD', () => 1.0);
          if (data['time_last_update_utc'] is String) {
            rates['last_updated_utc'] = data['time_last_update_utc'];
          }
          await _saveCache(rates);
          return rates;
        }
      }
      _logger.warning(
        'Exchange rate request fell back to local rates (HTTP ${response.statusCode})',
      );
    } catch (e) {
      _logger.info('Using cached/offline exchange rates: $e');
    }

    return null;
  }

  Map<String, dynamic> loadCachedOrFallback() {
    final raw = _prefs?.getString(_cacheKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = json.decode(raw);
        if (decoded is Map) {
          final map = Map<String, dynamic>.from(decoded);
          map.putIfAbsent('USD', () => 1.0);
          return map;
        }
      } catch (_) {}
    }
    return {
      ...fallbackRates,
      'last_updated_utc': 'Offline reference rates',
    };
  }

  /// Converts [amount] from [fromCurrency] to [toCurrency] using [rates]
  /// (or cached/offline fallback rates when omitted).
  static double convertAmount(
    double amount, {
    required String fromCurrency,
    required String toCurrency,
    Map<String, dynamic>? rates,
  }) {
    final from = fromCurrency.trim().toUpperCase();
    final to = toCurrency.trim().toUpperCase();
    if (from.isEmpty || to.isEmpty || from == to) return amount;

    final table = rates ?? fallbackRates;
    final rawFrom = table[from] ?? fallbackRates[from];
    final rawTo = table[to] ?? fallbackRates[to];
    final fromRate = rawFrom is num ? rawFrom.toDouble() : null;
    final toRate = rawTo is num ? rawTo.toDouble() : null;
    if (fromRate == null || fromRate <= 0 || toRate == null || toRate <= 0) {
      return amount;
    }
    return amount / fromRate * toRate;
  }

  /// Synchronous conversion helper backed by this service's cached or offline rates.
  double convertToTarget(
    double amount, {
    required String fromCurrency,
    required String toCurrency,
  }) {
    return convertAmount(
      amount,
      fromCurrency: fromCurrency,
      toCurrency: toCurrency,
      rates: loadCachedOrFallback(),
    );
  }

  Future<void> _saveCache(Map<String, dynamic> rates) async {
    try {
      await _prefs?.setString(_cacheKey, json.encode(rates));
    } catch (_) {}
  }
}

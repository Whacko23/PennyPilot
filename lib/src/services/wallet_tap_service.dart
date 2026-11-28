import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class WalletTapPayload {
  final double? amount;
  final String merchant;
  final String? cardHint;
  final String? currency;
  final String kindName;
  final String? categoryHint;
  final String source;
  final bool autosave;
  final String rawUri;
  final DateTime receivedAt;

  const WalletTapPayload({
    required this.amount,
    required this.merchant,
    this.cardHint,
    this.currency,
    this.kindName = 'expense',
    this.categoryHint,
    this.source = 'apple_pay',
    this.autosave = false,
    required this.rawUri,
    required this.receivedAt,
  });

  String get sourceDisplayLabel {
    switch (source.toLowerCase()) {
      case 'apple_pay':
      case 'applepay':
      case 'ios_shortcut':
        return 'Apple Pay Shortcut';
      case 'google_wallet':
      case 'googlepay':
      case 'google_pay':
        return 'Google Wallet Tap';
      case 'samsung_wallet':
      case 'samsung_pay':
        return 'Samsung Wallet Tap';
      default:
        return 'Quick Tap Shortcut';
    }
  }
}

class AndroidWalletStatus {
  final bool notificationAccessGranted;
  final bool postNotificationsGranted;
  final bool overlayGranted;

  const AndroidWalletStatus({
    required this.notificationAccessGranted,
    required this.postNotificationsGranted,
    required this.overlayGranted,
  });
}

/// Coordinates deep links (`pennypilot://quick-add?...`) from iOS Apple Pay
/// Shortcuts & Android Google Wallet / automation triggers into live in-app
/// confirmation popups or hands-free logging without linking any bank app.
class WalletTapService extends ChangeNotifier {
  static const MethodChannel _channel = MethodChannel('pennypilot/wallet_tap');

  static const String prefAutoSaveKey = 'wallet_tap_autosave_v1';
  static const String prefAndroidEnabledKey = 'wallet_tap_android_enabled_v1';
  static const String prefAndroidAutoOpenKey = 'wallet_tap_android_auto_open_v1';
  static const String prefIncludeSamsungKey = 'wallet_tap_include_samsung_v1';

  static const String appleShortcutTemplate =
      'pennypilot://quick-add?amount=AMOUNT&merchant=MERCHANT&card=CARD&source=apple_pay';
  static const String googleTemplate =
      'pennypilot://quick-add?amount=AMOUNT&merchant=MERCHANT&card=CARD&source=google_wallet';

  final SharedPreferences? _prefs;
  final Queue<WalletTapPayload> _pendingQueue = Queue<WalletTapPayload>();
  final List<WalletTapPayload> _recentHistory = [];
  String? _lastUri;
  DateTime? _lastUriAt;
  bool _initialized = false;

  WalletTapService([this._prefs]);

  bool get autoSaveEnabled => _prefs?.getBool(prefAutoSaveKey) ?? false;
  bool get androidAutoCaptureEnabled =>
      _prefs?.getBool(prefAndroidEnabledKey) ?? false;
  bool get androidAutoOpenOverlayEnabled =>
      _prefs?.getBool(prefAndroidAutoOpenKey) ?? false;
  bool get includeSamsungWallet =>
      _prefs?.getBool(prefIncludeSamsungKey) ?? false;

  List<WalletTapPayload> get recentHistory => List.unmodifiable(_recentHistory);
  bool get hasPending => _pendingQueue.isNotEmpty;

  WalletTapPayload? consumeNextPending() {
    if (_pendingQueue.isEmpty) return null;
    return _pendingQueue.removeFirst();
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onWalletTapLink') {
        final raw = call.arguments?.toString();
        if (raw != null && raw.isNotEmpty) {
          handleIncomingUrlString(raw);
        }
      }
    });

    try {
      final initial = await _channel.invokeMethod<String>('getInitialLink');
      if (initial != null && initial.isNotEmpty) {
        handleIncomingUrlString(initial);
      }
    } catch (_) {
      // Safe no-op in widget tests or unsupported platforms
    }
  }

  Future<void> setAutoSaveEnabled(bool enabled) async {
    await _prefs?.setBool(prefAutoSaveKey, enabled);
    notifyListeners();
  }

  Future<void> setAndroidAutoCaptureEnabled(bool enabled) async {
    await _prefs?.setBool(prefAndroidEnabledKey, enabled);
    notifyListeners();
  }

  Future<void> setAndroidAutoOpenOverlayEnabled(bool enabled) async {
    await _prefs?.setBool(prefAndroidAutoOpenKey, enabled);
    notifyListeners();
  }

  Future<void> setIncludeSamsungWallet(bool enabled) async {
    await _prefs?.setBool(prefIncludeSamsungKey, enabled);
    notifyListeners();
  }

  /// Parses `pennypilot://quick-add?...` (or `/quick-add?...`) URLs.
  static WalletTapPayload? parseUri(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    final path = uri.path.toLowerCase();

    final isWalletRoute =
        (scheme == 'pennypilot' &&
            (host == 'quick-add' ||
                host == 'add' ||
                path.contains('quick-add'))) ||
        path == '/quick-add' ||
        path == '/wallet-tap';
    if (!isWalletRoute) return null;

    final q = uri.queryParameters;
    final rawAmt = (q['amount'] ?? q['amt'] ?? '').trim();
    final amount = _parseFlexibleAmount(rawAmt);

    final merchant = (q['merchant'] ?? q['payee'] ?? q['merchantName'] ?? '')
        .trim();
    final card = (q['card'] ?? q['account'] ?? q['pass'] ?? q['last4'] ?? '')
        .trim();
    final currency = (q['currency'] ?? q['curr'] ?? '').trim().toUpperCase();
    final kind = (q['kind'] ?? 'expense').trim().toLowerCase();
    final category = (q['category'] ?? '').trim();
    final source = (q['source'] ??
            ((!kIsWeb && Platform.isIOS) ? 'apple_pay' : 'google_wallet'))
        .trim();
    final autosaveRaw = (q['autosave'] ?? q['silent'] ?? '').trim().toLowerCase();
    final autosave =
        autosaveRaw == '1' || autosaveRaw == 'true' || autosaveRaw == 'yes';

    if ((amount == null || amount <= 0) && merchant.isEmpty) {
      return null;
    }

    return WalletTapPayload(
      amount: amount,
      merchant: merchant.isNotEmpty ? merchant : 'Wallet Purchase',
      cardHint: card.isNotEmpty ? card : null,
      currency: currency.isNotEmpty ? currency : null,
      kindName: kind.isNotEmpty ? kind : 'expense',
      categoryHint: category.isNotEmpty ? category : null,
      source: source,
      autosave: autosave,
      rawUri: uri.toString(),
      receivedAt: DateTime.now(),
    );
  }

  static double? _parseFlexibleAmount(String raw) {
    if (raw.isEmpty) return null;
    var cleaned = raw.replaceAll(RegExp(r'[^0-9.,]'), '');
    if (cleaned.isEmpty) return null;
    if (cleaned.contains(',') && !cleaned.contains('.')) {
      final parts = cleaned.split(',');
      if (parts.length == 2 && parts[1].length <= 2) {
        cleaned = '${parts[0]}.${parts[1]}';
      } else {
        cleaned = cleaned.replaceAll(',', '');
      }
    } else {
      cleaned = cleaned.replaceAll(',', '');
    }
    final value = double.tryParse(cleaned);
    if (value == null || value <= 0) return null;
    return value;
  }

  static Uri buildQuickAddUri({
    required double amount,
    required String merchant,
    String? card,
    String? currency,
    String source = 'apple_pay',
    bool autosave = false,
  }) {
    return Uri(
      scheme: 'pennypilot',
      host: 'quick-add',
      queryParameters: {
        'amount': amount.toStringAsFixed(2),
        'merchant': merchant,
        if (card != null && card.trim().isNotEmpty) 'card': card.trim(),
        if (currency != null && currency.trim().isNotEmpty)
          'currency': currency.trim().toUpperCase(),
        'source': source,
        if (autosave) 'autosave': '1',
      },
    );
  }

  bool handleIncomingUrlString(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return false;
    final payload = parseUri(uri);
    if (payload == null) return false;

    final now = DateTime.now();
    if (_lastUri == payload.rawUri &&
        _lastUriAt != null &&
        now.difference(_lastUriAt!).inSeconds < 3) {
      return false;
    }
    _lastUri = payload.rawUri;
    _lastUriAt = now;

    _pendingQueue.add(payload);
    _recentHistory.insert(0, payload);
    if (_recentHistory.length > 20) {
      _recentHistory.removeLast();
    }
    notifyListeners();
    return true;
  }

  /// Triggers an in-app test popup immediately (useful for testing Apple Pay
  /// Shortcut & Google Wallet workflows on any device).
  void triggerSimulatedTap({
    double amount = 14.25,
    String merchant = 'Chipotle',
    String? cardHint,
    String source = 'apple_pay',
  }) {
    final uri = buildQuickAddUri(
      amount: amount,
      merchant: merchant,
      card: cardHint,
      source: source,
    );
    handleIncomingUrlString(uri.toString());
  }

  Future<AndroidWalletStatus> getAndroidStatus() async {
    if (kIsWeb || !Platform.isAndroid) {
      return const AndroidWalletStatus(
        notificationAccessGranted: false,
        postNotificationsGranted: false,
        overlayGranted: false,
      );
    }
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>('getAndroidStatus');
      return AndroidWalletStatus(
        notificationAccessGranted: map?['notificationAccessGranted'] == true,
        postNotificationsGranted: map?['postNotificationsGranted'] == true,
        overlayGranted: map?['overlayGranted'] == true,
      );
    } catch (_) {
      return const AndroidWalletStatus(
        notificationAccessGranted: false,
        postNotificationsGranted: false,
        overlayGranted: false,
      );
    }
  }

  Future<void> openAndroidNotificationAccessSettings() async {
    if (kIsWeb || !Platform.isAndroid) return;
    await _channel.invokeMethod('openNotificationListenerSettings');
  }

  Future<void> requestAndroidNotificationPermission() async {
    if (kIsWeb || !Platform.isAndroid) return;
    await _channel.invokeMethod('requestPostNotifications');
  }

  Future<void> openAndroidOverlaySettings() async {
    if (kIsWeb || !Platform.isAndroid) return;
    await _channel.invokeMethod('openOverlaySettings');
  }

  /// Exercises the native Android notification + deep-link pipeline directly.
  Future<bool> testAndroidWalletNotification({
    double amount = 18.75,
    String merchant = "Trader Joe's",
    String card = 'Visa 1234',
  }) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>(
        'simulateGoogleWalletNotification',
        {
          'amount': amount.toStringAsFixed(2),
          'merchant': merchant,
          'card': card,
        },
      );
      return res == true;
    } catch (_) {
      return false;
    }
  }
}

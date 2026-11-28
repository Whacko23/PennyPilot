package com.example.pennypilot

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

class WalletNotificationListenerService : NotificationListenerService() {

    companion object {
        private const val CHANNEL_ID = "pennypilot_wallet_tap"
        private const val FLUTTER_PREFS = "FlutterSharedPreferences"
        private const val KEY_ANDROID_ENABLED = "flutter.wallet_tap_android_enabled_v1"
        private const val KEY_ANDROID_AUTO_OPEN = "flutter.wallet_tap_android_auto_open_v1"
        private const val KEY_INCLUDE_SAMSUNG = "flutter.wallet_tap_include_samsung_v1"

        private val GOOGLE_WALLET_PACKAGES = setOf(
            "com.google.android.apps.walletnfcrel",
            "com.google.android.apps.nbu.paisa.user"
        )
        private const val SAMSUNG_WALLET_PACKAGE = "com.samsung.android.spay"

        private var lastFingerprint: String? = null
        private var lastDispatchedAt: Long = 0L

        data class ParsedWalletTap(
            val amount: String,
            val merchant: String,
            val cardHint: String?,
            val currency: String?
        )

        fun parseWalletNotificationText(titleRaw: String?, bodyRaw: String?): ParsedWalletTap? {
            val title = titleRaw?.trim() ?: ""
            val body = bodyRaw?.trim() ?: ""
            val combined = "$title\n$body".trim()
            if (combined.isEmpty()) return null

            val amountRegex = Regex(
                """([\$€£])\s*(\d{1,3}(?:,\d{3})*(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)|(\d{1,3}(?:,\d{3})*(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)\s*(USD|EUR|GBP|CAD|AUD)""",
                RegexOption.IGNORE_CASE
            )
            val amtMatch = amountRegex.find(combined) ?: return null
            val symbol = amtMatch.groupValues[1]
            val digits = (amtMatch.groupValues[2].ifEmpty { amtMatch.groupValues[3] })
                .replace(",", "")
            val parsedAmt = digits.toDoubleOrNull() ?: return null
            if (parsedAmt <= 0.0) return null

            val explicitCode = amtMatch.groupValues[4].uppercase().ifEmpty {
                when (symbol) {
                    "€" -> "EUR"
                    "£" -> "GBP"
                    else -> ""
                }
            }.ifEmpty { null }

            val genericTitles = setOf(
                "google wallet",
                "google pay",
                "samsung wallet",
                "samsung pay",
                "payment completed",
                "tap to pay"
            )
            var merchant = ""
            if (title.isNotEmpty() &&
                !title.lowercase().let { t -> genericTitles.any { t == it || t.startsWith(it) } } &&
                !title.trimStart().startsWith("$") &&
                !title.trimStart().startsWith("€") &&
                !title.trimStart().startsWith("£")
            ) {
                merchant = title
                    .replace(Regex("""\s*[•\-–]\s*[\$€£].*$"""), "")
                    .trim()
            }

            if (merchant.isEmpty()) {
                val atMatch = Regex(
                    """\b(?:at|to)\s+(.+?)(?:\s+(?:with|using|on)\b|\s*[•\|]|$)""",
                    RegexOption.IGNORE_CASE
                ).find(combined)
                if (atMatch != null) {
                    merchant = atMatch.groupValues[1].trim()
                }
            }
            if (merchant.isEmpty()) {
                merchant = "Wallet Purchase"
            }

            val cardMatch = Regex(
                """(?:visa|mastercard|amex|discover|card|••••|••|\*{2,4})[\s\-]*([A-Za-z0-9]{2,20})""",
                RegexOption.IGNORE_CASE
            ).find(combined)
            val cardHint = cardMatch?.value?.trim()

            return ParsedWalletTap(
                amount = String.format(java.util.Locale.US, "%.2f", parsedAmt),
                merchant = merchant,
                cardHint = cardHint,
                currency = explicitCode
            )
        }

        @Synchronized
        fun dispatchCapturedTap(
            context: Context,
            amount: String,
            merchant: String,
            cardHint: String?,
            currency: String?,
            source: String,
            forceAutoOpenCheck: Boolean = true
        ): Boolean {
            val now = System.currentTimeMillis()
            val fingerprint = "${merchant.lowercase()}|$amount|$source"
            if (lastFingerprint == fingerprint && (now - lastDispatchedAt) < 15_000L) {
                return false
            }
            lastFingerprint = fingerprint
            lastDispatchedAt = now

            val builder = Uri.Builder()
                .scheme("pennypilot")
                .authority("quick-add")
                .appendQueryParameter("amount", amount)
                .appendQueryParameter("merchant", merchant)
                .appendQueryParameter("source", source)
            if (!cardHint.isNullOrBlank()) {
                builder.appendQueryParameter("card", cardHint)
            }
            if (!currency.isNullOrBlank()) {
                builder.appendQueryParameter("currency", currency)
            }
            val deepLinkUri = builder.build()

            val launchIntent = Intent(Intent.ACTION_VIEW, deepLinkUri, context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }

            val pendingIntent = PendingIntent.getActivity(
                context,
                (now % Int.MAX_VALUE).toInt(),
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "Wallet Tap Popups",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Instant confirmation prompts when tapping with Google Wallet"
                }
                nm.createNotificationChannel(channel)
            }

            val displaySymbol = when (currency) {
                "EUR" -> "€"
                "GBP" -> "£"
                else -> "$"
            }
            val notifBuilder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH)
            }

            val notif = notifBuilder
                .setSmallIcon(android.R.drawable.ic_input_add)
                .setContentTitle("Log $displaySymbol$amount at $merchant")
                .setContentText("Tap to confirm & save in PennyPilot${if (!cardHint.isNullOrBlank()) " • $cardHint" else ""}")
                .setContentIntent(pendingIntent)
                .setAutoCancel(true)
                .build()

            nm.notify((now % 100000).toInt(), notif)

            if (forceAutoOpenCheck) {
                val prefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
                val wantsAutoOpen = prefs.getBoolean(KEY_ANDROID_AUTO_OPEN, false)
                if (wantsAutoOpen && Settings.canDrawOverlays(context)) {
                    try {
                        context.startActivity(launchIntent)
                    } catch (_: Exception) {
                        // Heads-up notification remains available cleanly
                    }
                }
            }
            return true
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        val prefs = getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_ANDROID_ENABLED, false)) return

        val includeSamsung = prefs.getBoolean(KEY_INCLUDE_SAMSUNG, false)
        val source = when {
            GOOGLE_WALLET_PACKAGES.contains(pkg) -> "google_wallet"
            includeSamsung && pkg == SAMSUNG_WALLET_PACKAGE -> "samsung_wallet"
            else -> return
        }

        val extras = sbn.notification?.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()
        val body = listOfNotNull(bigText, text).joinToString("\n").trim()

        val parsed = parseWalletNotificationText(title, body) ?: return
        dispatchCapturedTap(
            context = applicationContext,
            amount = parsed.amount,
            merchant = parsed.merchant,
            cardHint = parsed.cardHint,
            currency = parsed.currency,
            source = source
        )
    }
}

package com.example.pennypilot

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.provider.Settings
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import kotlin.math.min

class MainActivity : FlutterActivity() {
    private val channelName = "pennypilot/pdf_renderer"
    private val walletChannelName = "pennypilot/wallet_tap"
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var walletChannel: MethodChannel? = null
    private var initialWalletLink: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT < 35) {
            @Suppress("DEPRECATION")
            window.statusBarColor = Color.TRANSPARENT
            @Suppress("DEPRECATION")
            window.navigationBarColor = Color.TRANSPARENT
        }
        captureDeepLinkFromIntent(intent, notifyFlutter = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureDeepLinkFromIntent(intent, notifyFlutter = true)
    }

    private fun captureDeepLinkFromIntent(intent: Intent?, notifyFlutter: Boolean) {
        val data = intent?.data ?: return
        if (data.scheme?.lowercase() != "pennypilot") return
        val raw = data.toString()
        if (notifyFlutter && walletChannel != null) {
            mainHandler.post {
                walletChannel?.invokeMethod("onWalletTapLink", raw)
            }
        } else {
            initialWalletLink = raw
        }
    }

    private fun isNotificationListenerEnabled(): Boolean {
        val enabledListeners = Settings.Secure.getString(
            contentResolver,
            "enabled_notification_listeners"
        ) ?: return false
        val expected = "${packageName}/${WalletNotificationListenerService::class.java.name}"
        val shortName = "${packageName}/.WalletNotificationListenerService"
        return enabledListeners.split(':').any { entry ->
            entry == expected || entry == shortName || entry.contains("$packageName/")
        }
    }

    private fun areNotificationsAllowed(): Boolean {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val appEnabled = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            nm.areNotificationsEnabled()
        } else {
            true
        }
        val runtimeGranted = if (Build.VERSION.SDK_INT >= 33) {
            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
        return appEnabled && runtimeGranted
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        walletChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, walletChannelName)
        walletChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialLink" -> {
                    result.success(initialWalletLink)
                    initialWalletLink = null
                }
                "getAndroidStatus" -> {
                    result.success(
                        mapOf(
                            "notificationAccessGranted" to isNotificationListenerEnabled(),
                            "postNotificationsGranted" to areNotificationsAllowed(),
                            "overlayGranted" to Settings.canDrawOverlays(this)
                        )
                    )
                }
                "openNotificationListenerSettings" -> {
                    startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                    result.success(true)
                }
                "openOverlaySettings" -> {
                    startActivity(
                        Intent(
                            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                            Uri.parse("package:$packageName")
                        )
                    )
                    result.success(true)
                }
                "requestPostNotifications" -> {
                    if (Build.VERSION.SDK_INT >= 33) {
                        requestPermissions(
                            arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),
                            4001
                        )
                    }
                    result.success(true)
                }
                "simulateGoogleWalletNotification" -> {
                    val amount = call.argument<String>("amount") ?: "18.75"
                    val merchant = call.argument<String>("merchant") ?: "Trader Joe's"
                    val card = call.argument<String>("card") ?: "Visa 1234"
                    WalletNotificationListenerService.dispatchCapturedTap(
                        context = applicationContext,
                        amount = amount,
                        merchant = merchant,
                        cardHint = card,
                        currency = null,
                        source = "google_wallet",
                        forceAutoOpenCheck = false
                    )
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "renderPdfPages") {
                    val path = call.argument<String>("path")
                    val maxPages = call.argument<Int>("maxPages") ?: 10
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing PDF file path.", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        try {
                            val rendered = renderPdfToPngs(path, maxPages)
                            mainHandler.post { result.success(rendered) }
                        } catch (e: Exception) {
                            mainHandler.post {
                                result.error("PDF_RENDER_ERROR", e.message ?: "Failed to render PDF", null)
                            }
                        }
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun renderPdfToPngs(pdfPath: String, maxPages: Int): List<String> {
        val inputFile = File(pdfPath)
        if (!inputFile.exists()) {
            throw IllegalArgumentException("PDF file does not exist.")
        }

        val pfd = ParcelFileDescriptor.open(inputFile, ParcelFileDescriptor.MODE_READ_ONLY)
        val renderer = PdfRenderer(pfd)
        val outPaths = mutableListOf<String>()

        try {
            val pageCount = min(renderer.pageCount, maxPages)
            val stamp = System.currentTimeMillis()
            for (i in 0 until pageCount) {
                val page = renderer.openPage(i)
                try {
                    val targetWidth = min(page.width * 2, 1800)
                    val scale = targetWidth.toFloat() / page.width.toFloat().coerceAtLeast(1f)
                    val targetHeight = (page.height * scale).toInt().coerceAtLeast(1)

                    val bitmap = Bitmap.createBitmap(
                        targetWidth.coerceAtLeast(1),
                        targetHeight,
                        Bitmap.Config.ARGB_8888
                    )
                    try {
                        val canvas = Canvas(bitmap)
                        canvas.drawColor(Color.WHITE)
                        page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)

                        val outFile = File(cacheDir, "statement_${stamp}_page_$i.png")
                        FileOutputStream(outFile).use { fos ->
                            bitmap.compress(Bitmap.CompressFormat.PNG, 95, fos)
                        }
                        outPaths.add(outFile.absolutePath)
                    } finally {
                        bitmap.recycle()
                    }
                } finally {
                    page.close()
                }
            }
        } finally {
            renderer.close()
            pfd.close()
        }

        return outPaths
    }

    override fun onDestroy() {
        executor.shutdown()
        super.onDestroy()
    }
}

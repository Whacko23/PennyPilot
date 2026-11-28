package com.example.pennypilot

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import kotlin.math.min

class MainActivity : FlutterActivity() {
    private val channelName = "pennypilot/pdf_renderer"
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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

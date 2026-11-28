import Flutter
import PDFKit
import UIKit
#if canImport(workmanager_apple)
import workmanager_apple
#endif

@main
@objc class AppDelegate: FlutterAppDelegate {
  private static let pdfChannelName = "pennypilot/pdf_renderer"
  private static let walletTapChannelName = "pennypilot/wallet_tap"
  private static let maxRenderedWidth: CGFloat = 1800

  private var walletTapChannel: FlutterMethodChannel?
  private var initialWalletLink: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let url = launchOptions?[.url] as? URL,
       url.scheme?.lowercased() == "pennypilot" {
      initialWalletLink = url.absoluteString
    }
    GeneratedPluginRegistrant.register(with: self)
    configureWorkmanager()
    configureWalletTapChannel()
    configurePdfRendererChannel()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if url.scheme?.lowercased() == "pennypilot" {
      let urlString = url.absoluteString
      if walletTapChannel == nil {
        initialWalletLink = urlString
      } else {
        walletTapChannel?.invokeMethod("onWalletTapLink", arguments: urlString)
      }
      return true
    }
    return super.application(app, open: url, options: options)
  }

  private func configureWalletTapChannel() {
    guard let messenger = registrar(forPlugin: "PennyPilotWalletTap")?.messenger()
      ?? (window?.rootViewController as? FlutterViewController)?.binaryMessenger
    else {
      return
    }

    let channel = FlutterMethodChannel(
      name: Self.walletTapChannelName,
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "getInitialLink" {
        result(self?.initialWalletLink)
        self?.initialWalletLink = nil
        return
      }
      result(FlutterMethodNotImplemented)
    }
    walletTapChannel = channel
  }

  private func configureWorkmanager() {
    #if canImport(workmanager_apple)
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    let halfDaySeconds = NSNumber(value: 12 * 60 * 60)
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "subscription-intelligence",
      frequency: halfDaySeconds
    )
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "1",
      frequency: halfDaySeconds
    )
    #endif
  }

  private func configurePdfRendererChannel() {
    guard let messenger = registrar(forPlugin: "PennyPilotPdfRenderer")?.messenger()
      ?? (window?.rootViewController as? FlutterViewController)?.binaryMessenger
    else {
      return
    }

    let channel = FlutterMethodChannel(
      name: Self.pdfChannelName,
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "renderPdfPages" else {
        result(FlutterMethodNotImplemented)
        return
      }
      Self.handleRenderPdfPages(call: call, result: result)
    }
  }

  private static func handleRenderPdfPages(
    call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    guard let args = call.arguments as? [String: Any],
      let pdfPath = args["path"] as? String,
      !pdfPath.isEmpty
    else {
      result(
        FlutterError(
          code: "INVALID_ARGS",
          message: "Missing PDF path",
          details: nil
        )
      )
      return
    }

    let maxPages = max(1, (args["maxPages"] as? NSNumber)?.intValue ?? 10)
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        let renderedPaths = try renderPdfPages(atPath: pdfPath, maxPages: maxPages)
        DispatchQueue.main.async {
          result(renderedPaths)
        }
      } catch {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "PDF_RENDER_ERROR",
              message: error.localizedDescription,
              details: nil
            )
          )
        }
      }
    }
  }

  private static func renderPdfPages(
    atPath pdfPath: String,
    maxPages: Int
  ) throws -> [String] {
    let fileUrl = URL(fileURLWithPath: pdfPath)
    guard FileManager.default.fileExists(atPath: fileUrl.path),
      let document = PDFDocument(url: fileUrl)
    else {
      throw NSError(
        domain: "PennyPilotPdfRenderer",
        code: 1,
        userInfo: [NSLocalizedDescriptionKey: "Unable to open PDF statement at path."]
      )
    }

    let count = min(document.pageCount, maxPages)
    let tempDir = FileManager.default.temporaryDirectory
    let stamp = Int64(Date().timeIntervalSince1970 * 1000)
    var renderedPaths: [String] = []
    renderedPaths.reserveCapacity(count)

    for index in 0..<count {
      guard let page = document.page(at: index) else {
        continue
      }
      if let outputPath = try autoreleasepool(invoking: { () -> String? in
        try renderPage(page, index: index, stamp: stamp, outputDirectory: tempDir)
      }) {
        renderedPaths.append(outputPath)
      }
    }

    return renderedPaths
  }

  private static func renderPage(
    _ page: PDFPage,
    index: Int,
    stamp: Int64,
    outputDirectory: URL
  ) throws -> String? {
    let bounds = page.bounds(for: .mediaBox)
    guard bounds.width > 0, bounds.height > 0 else {
      return nil
    }

    let targetWidth = min(bounds.width * 2.0, maxRenderedWidth)
    let scale = targetWidth / bounds.width
    let targetSize = CGSize(
      width: max(1.0, targetWidth.rounded()),
      height: max(1.0, (bounds.height * scale).rounded())
    )

    let format = UIGraphicsImageRendererFormat()
    format.scale = 1.0
    format.opaque = true
    let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
    let image = renderer.image { context in
      UIColor.white.setFill()
      context.fill(CGRect(origin: .zero, size: targetSize))
      context.cgContext.saveGState()
      context.cgContext.translateBy(x: 0, y: targetSize.height)
      context.cgContext.scaleBy(x: scale, y: -scale)
      context.cgContext.translateBy(x: -bounds.origin.x, y: -bounds.origin.y)
      page.draw(with: .mediaBox, to: context.cgContext)
      context.cgContext.restoreGState()
    }

    guard let pngData = image.pngData() else {
      return nil
    }
    let outputFile = outputDirectory.appendingPathComponent(
      "statement_\(stamp)_page_\(index).png"
    )
    try pngData.write(to: outputFile, options: .atomic)
    return outputFile.path
  }
}

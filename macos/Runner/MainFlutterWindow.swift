import Cocoa
import StoreKit
import Security
import FlutterMacOS
import WebKit
import CryptoKit
import UniformTypeIdentifiers

class LibraryRootFlutterViewController: FlutterViewController {
  private var purchaseBridge: AnyObject?
  private var recordedAudio: RecordedBibleAudioBridge?
  private var journalFilesChannel: FlutterMethodChannel?
  private var journalPrintChannel: FlutterMethodChannel?
  private var journalWebPrintJob: JournalWebPrintJob?
  private var journalPDFReviewChannel: FlutterMethodChannel?
  private var activePDFReview: JournalPDFReview?
  private var pdfReaderFiles: [String: JournalPDFHistory.ScopedFile] = [:]
  private let recentPDFs = JournalPDFHistory()
  private var richClipboardChannel: FlutterMethodChannel?
  private var libraryRootChannel: FlutterMethodChannel?
  private var securityScopedURLs: [URL] = []

  override func viewDidLoad() {
    super.viewDidLoad()
    if #available(macOS 12.0, *) {
      purchaseBridge = StudyBiblePurchaseBridge(messenger: engine.binaryMessenger)
    }
    recordedAudio = RecordedBibleAudioBridge(messenger: engine.binaryMessenger)
    let clipboard = FlutterMethodChannel(name: "studybible/rich_clipboard", binaryMessenger: engine.binaryMessenger)
    clipboard.setMethodCallHandler { call, result in
      if call.method == "writeImage" {
        guard let args = call.arguments as? [String: Any], let bytes = args["bytes"] as? FlutterStandardTypedData,
          let image = NSImage(data: bytes.data) else {
          result(FlutterError(code:"invalid_image",message:"Could not read image",details:nil)); return
        }
        NSPasteboard.general.clearContents()
        result(NSPasteboard.general.writeObjects([image]) ? nil : FlutterError(code:"clipboard_failed",message:"Could not copy image",details:nil)); return
      }
      if call.method == "readImage" {
        let objects = NSPasteboard.general.readObjects(forClasses:[NSImage.self],options:nil)
        guard let image = objects?.first as? NSImage, let tiff = image.tiffRepresentation,
          let bitmap = NSBitmapImageRep(data:tiff), let png = bitmap.representation(using:.png,properties:[:]) else {result(nil); return}
        result(FlutterStandardTypedData(bytes:png)); return
      }
      if call.method == "readHtml" {
        result(NSPasteboard.general.string(forType: .html))
        return
      }
      guard call.method == "write" else { result(FlutterMethodNotImplemented); return }
      guard let args = call.arguments as? [String: Any], let text = args["text"] as? String,
        let html = args["html"] as? String else {
        result(FlutterError(code: "invalid_arguments", message: "Missing clipboard text or HTML", details: nil)); return
      }
      let item = NSPasteboardItem()
      // A flattened picture group carries a real PNG (plus TIFF for older
      // AppKit readers) and no placeholder text.
      if let png = (args["png"] as? FlutterStandardTypedData)?.data {
        item.setData(png, forType: .png)
        if let tiff = NSImage(data: png)?.tiffRepresentation { item.setData(tiff, forType: .tiff) }
      }
      if !text.isEmpty { item.setString(text, forType: .string) }
      item.setString(html, forType: .html)
      NSPasteboard.general.clearContents()
      result(NSPasteboard.general.writeObjects([item]) ? nil : FlutterError(code: "clipboard_failed", message: "Could not copy study", details: nil))
    }
    richClipboardChannel = clipboard

    let journalFiles = JournalFiles(recentPDFs: recentPDFs)
    let journalFilesChannel = FlutterMethodChannel(name: "studybible/journal_files", binaryMessenger: engine.binaryMessenger)
    journalFilesChannel.setMethodCallHandler(journalFiles.handle)
    self.journalFilesChannel = journalFilesChannel

    let journalPrint = FlutterMethodChannel(name: "studybible/journal_print", binaryMessenger: engine.binaryMessenger)
    journalPrint.setMethodCallHandler { [weak self] call, result in
      let savingPDF = call.method == "pdfBytes"
      guard savingPDF || call.method == "printHtml",
        let args = call.arguments as? [String: Any],
        let html = args["html"] as? String, let data = html.data(using: .utf8) else {
        result(FlutterMethodNotImplemented); return
      }
      let title = args["title"] as? String ?? "Journal"
      let page = JournalPrintPageSetup(args: args)
      if args["webLayout"] as? String == "true" {
        guard let self, self.journalWebPrintJob == nil else {
          result(FlutterError(code: "journal_print_busy", message: "Wait for the current Journal print job.", details: nil))
          return
        }
        let job = JournalWebPrintJob(
          title: title,
          savingPDF: savingPDF,
          page: page,
          presentingWindow: self.view.window
        ) { [weak self] response in
          self?.journalWebPrintJob = nil
          result(response)
        }
        self.journalWebPrintJob = job
        job.start(html: html)
        return
      }
      let output = savingPDF ? FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString).appendingPathExtension("pdf") : nil
      defer {
        if let output { try? FileManager.default.removeItem(at: output) }
      }
      do {
        let content = try NSAttributedString(data: data, options: [
          .documentType: NSAttributedString.DocumentType.html,
          .characterEncoding: String.Encoding.utf8.rawValue
        ], documentAttributes: nil)
        let info = output.map {
          NSPrintInfo(dictionary: [
            .jobDisposition: NSPrintInfo.JobDisposition.save,
            .jobSavingURL: $0,
          ])
        } ?? (NSPrintInfo.shared.copy() as! NSPrintInfo)
        page.apply(to: info, savingPDF: savingPDF)
        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let frame = NSRect(x: 0, y: 0, width: width, height: 1)
        let view: NSTextView
        if savingPDF {
          let paginatedView = JournalPDFTextView(frame: frame)
          paginatedView.pageHeight = info.paperSize.height - info.topMargin - info.bottomMargin
          view = paginatedView
        } else {
          view = NSTextView(frame: frame)
        }
        view.textStorage?.setAttributedString(content)
        view.isVerticallyResizable = true
        view.textContainer?.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        view.sizeToFit()
        let operation = NSPrintOperation(view: view, printInfo: info)
        operation.jobTitle = title
        operation.showsPrintPanel = !savingPDF
        operation.showsProgressPanel = !savingPDF
        let completed = operation.run()
        if let output {
          guard completed else {
            result(FlutterError(code: "journal_pdf_failed", message: "Could not create the PDF.", details: nil))
            return
          }
          result(FlutterStandardTypedData(bytes: try Data(contentsOf: output)))
        } else {
          result(nil)
        }
      } catch {
        result(FlutterError(code: "journal_print_failed", message: error.localizedDescription, details: nil))
      }
    }
    journalPrintChannel = journalPrint

    let pdfReview = FlutterMethodChannel(name: "studybible/pdf_review", binaryMessenger: engine.binaryMessenger)
    pdfReview.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(FlutterMethodNotImplemented); return }
      if call.method == "closeReader" {
        if let lease = call.arguments as? String { self.pdfReaderFiles.removeValue(forKey: lease) }
        result(nil)
        return
      }
      if call.method == "recentFiles" {
        result(recentPDFs.entries.map { entry -> [String: Any] in
          var file: [String: Any] = ["path": entry.path, "name": entry.name]
          if let lastUsed = entry.lastUsed { file["lastUsed"] = Int64(lastUsed.timeIntervalSince1970 * 1000) }
          return file
        })
        return
      }
      guard ["review", "extractJournalText", "openReader"].contains(call.method),
        let args = call.arguments as? [String: Any] else {
        result(FlutterMethodNotImplemented)
        return
      }
      if call.method == "review", let activePDFReview {
        recentPDFs.pendingOpen = nil
        activePDFReview.bringToFront()
        result(nil)
        return
      }
      let source = (args["path"] as? String).map { URL(fileURLWithPath: $0) }
      let pending = recentPDFs.takePendingOpen(for: source)
      let recent: JournalPDFHistory.Entry?
      if let path = args["recentPath"] as? String {
        guard let entry = recentPDFs.entries.first(where: { $0.path == path }) else {
          result(FlutterError(code: "pdf_recent_unavailable",
            message: "This PDF is no longer in Recent PDFs. Choose it again from Files.", details: nil))
          return
        }
        recent = entry
      } else {
        recent = pending
      }
      let scopedFile: JournalPDFHistory.ScopedFile?
      do {
        scopedFile = try recent.map(JournalPDFHistory.ScopedFile.init)
      } catch {
        result(FlutterError(code: "pdf_recent_unavailable",
          message: "Couldn’t reopen \(recent?.name ?? "this PDF"). Choose it again from Files.", details: nil))
        return
      }
      let url = scopedFile?.url ?? source
      if call.method == "openReader" {
        guard let url, FileManager.default.isReadableFile(atPath: url.path) else {
          result(FlutterError(code: "pdf_unreadable", message: "Could not open this PDF. Choose it again from Files.", details: nil))
          return
        }
        let lease = UUID().uuidString
        if let scopedFile { self.pdfReaderFiles[lease] = scopedFile }
        recentPDFs.remember(url, replacing: recent)
        result(["path": url.path, "lease": lease, "title": url.deletingPathExtension().lastPathComponent])
        return
      }
      if call.method == "extractJournalText" {
        guard let url else {
          result(FlutterError(code: "pdf_unreadable", message: "Could not open this PDF.", details: nil))
          return
        }
        DispatchQueue.global(qos: .userInitiated).async { [recentPDFs, scopedFile] in
          do {
            let pages = try withExtendedLifetime(scopedFile) { try JournalPDFTextImport.pages(at: url) }
            DispatchQueue.main.async { [scopedFile] in
              withExtendedLifetime(scopedFile) { recentPDFs.remember(url, replacing: recent) }
              result(["pages": pages, "path": url.path])
            }
          } catch {
            DispatchQueue.main.async {
              result(FlutterError(code: "pdf_unreadable", message: error.localizedDescription, details: nil))
            }
          }
        }
        return
      }
      guard let review = JournalPDFReview(
        bytes: (args["bytes"] as? FlutterStandardTypedData)?.data,
        url: url,
        title: scopedFile?.url.deletingPathExtension().lastPathComponent ?? args["title"] as? String ?? "PDF",
        allowInsert: args["allowInsert"] as? Bool ?? false,
        saveName: args["saveName"] as? String ?? "PDF.pdf",
        saveDirectory: (args["saveDirectory"] as? String).map { URL(fileURLWithPath: $0, isDirectory: true) },
        onSave: { [recentPDFs] destination in recentPDFs.remember(destination) },
        result: { [weak self, scopedFile] value in
          self?.activePDFReview = nil
          var response = value as? [String: Any] ?? [:]
          if response["filePath"] == nil, let url { response["filePath"] = url.path }
          withExtendedLifetime(scopedFile) { result(response.isEmpty ? nil : response) }
        }
      ) else {
        result(FlutterError(code: "pdf_unreadable", message: "Choose a readable PDF without a password.", details: nil))
        return
      }
      activePDFReview = review
      if let url { recentPDFs.remember(url, replacing: recent) }
      review.present(from: view.window, dark: args["dark"] as? Bool == true,
        fromJournal: args["fromJournal"] as? Bool == true)
    }
    journalPDFReviewChannel = pdfReview

    let channel = FlutterMethodChannel(
      name: "studybible/library_root",
      binaryMessenger: engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] (call: FlutterMethodCall, result: @escaping FlutterResult) in
      switch call.method {
      case "pickFolder":
        self?.pickFolder(result: result)
      case "activateBookmark":
        self?.activateBookmark(call.arguments, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    libraryRootChannel = channel
  }

  private func pickFolder(result: @escaping FlutterResult) {
    DispatchQueue.main.async { [weak self] in
      guard self != nil else {
        result(nil)
        return
      }
      NSApp.activate(ignoringOtherApps: true)
      let panel = NSOpenPanel()
      panel.canChooseDirectories = true
      panel.canChooseFiles = false
      panel.allowsMultipleSelection = false
      panel.canCreateDirectories = false
      panel.prompt = "Choose Folder"
      let response = panel.runModal()
      guard response == .OK, let url = panel.url else {
        result(nil)
        return
      }
      do {
        let bookmark = try url.bookmarkData(
          options: [.withSecurityScope],
          includingResourceValuesForKeys: nil,
          relativeTo: nil
        )
        result([
          "path": url.path,
          "bookmark": bookmark.base64EncodedString(),
        ])
      } catch {
        result(FlutterError(
          code: "bookmark_failed",
          message: error.localizedDescription,
          details: nil
        ))
      }
    }
  }

  private func activateBookmark(_ arguments: Any?, result: @escaping FlutterResult) {
    guard
      let args = arguments as? [String: Any],
      let bookmarkString = args["bookmark"] as? String,
      let bookmarkData = Data(base64Encoded: bookmarkString)
    else {
      result(nil)
      return
    }

    var isStale = false
    do {
      let url = try URL(
        resolvingBookmarkData: bookmarkData,
        options: [.withSecurityScope],
        relativeTo: nil,
        bookmarkDataIsStale: &isStale
      )
      if url.startAccessingSecurityScopedResource() {
        securityScopedURLs.append(url)
      }
      result(url.path)
    } catch {
      result(FlutterError(
        code: "bookmark_activate_failed",
        message: error.localizedDescription,
        details: nil
      ))
    }
  }
}

class MainFlutterWindow: NSWindow {
  override var title: String {
    get { super.title }
    set {
      #if DEBUG
      let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
      super.title = "Biblical Heritage — Beta \(build) — In Testing — Not Final"
      #else
      super.title = "Biblical Heritage"
      #endif
    }
  }

  /// While a right-click menu is open over a web page (the Journal's writing
  /// page), macOS can pass on trackpad scroll events whose phase Flutter
  /// does not handle, such as "stationary", and the Flutter engine stops the
  /// app on them ("Received gesture event with unexpected phase"). Those
  /// events carry no movement, so they are dropped here.
  override func sendEvent(_ event: NSEvent) {
    if event.type == .scrollWheel, event.momentumPhase.isEmpty,
       !event.phase.isEmpty,
       ![.began, .mayBegin, .changed, .ended, .cancelled].contains(event.phase) {
      return
    }
    super.sendEvent(event)
  }

  override func awakeFromNib() {
    let flutterViewController = LibraryRootFlutterViewController()
    self.contentViewController = flutterViewController

    // Persist the user's window size and monitor instead of re-centering every
    // launch. On the first launch with no saved frame, prefer a desktop external
    // display; an attached iPad remains available through the Window menu.
    self.contentMinSize = NSSize(width: 900, height: 700)
    let frameName = NSWindow.FrameAutosaveName("BiblicalHeritageMainWindow")
    let restored = setFrameUsingName(frameName)
    let visible = NSScreen.screens.contains { screen in
      let overlap = screen.visibleFrame.intersection(frame)
      return overlap.width >= 100 && overlap.height >= 100
    }
    if !restored || !visible {
      let desktopExternal = NSScreen.screens.first { screen in
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
        return CGDisplayIsBuiltin(CGDirectDisplayID(number.uint32Value)) == 0
          && !screen.localizedName.localizedCaseInsensitiveContains("iPad")
      }
      if let target = desktopExternal ?? NSScreen.main ?? NSScreen.screens.first {
        let area = target.visibleFrame
        let size = NSSize(width: min(1024, area.width), height: min(820, area.height))
        setFrame(NSRect(
          x: area.midX - size.width / 2,
          y: area.midY - size.height / 2,
          width: size.width, height: size.height
        ), display: false)
      }
    }
    setFrameAutosaveName(frameName)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
    self.title = "Biblical Heritage"
  }
}

// Permanent access uses only StoreKit-verified transactions. No code or brand
// name grants ownership; discounted/free offers redeem the same product.
@available(iOS 15.0, macOS 12.0, *)
@MainActor
final class StudyBiblePurchaseBridge {
  static let unlockID = "studybible_full_access"
  static let trialID = "studybible_trial_14_days"
  private let channel: FlutterMethodChannel
  private var updates: Task<Void, Never>?
  private var expiryTimer: Timer?
  private var enabled = false
  var accessChanged: ((Bool) -> Void)?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "studybible/purchases", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(FlutterMethodNotImplemented); return }
      Task { @MainActor in
        do {
          switch call.method {
          case "initialize":
            self.enabled = true
            if (call.arguments as? [String: Any])?["existingCustomer"] as? Bool == true {
              try self.writeSecure("legacy", value: "yes")
            }
            result(try await self.snapshot())
          case "refresh": result(try await self.snapshot())
          case "restore":
            try await AppStore.sync()
            result(try await self.snapshot())
          case "products":
            let products = try await Product.products(for: [Self.unlockID, Self.trialID])
            result(products.map { ["id": $0.id, "price": $0.displayPrice, "name": $0.displayName] })
          case "purchase":
            let id = (call.arguments as? [String: Any])?["id"] as? String ?? ""
            guard [Self.unlockID, Self.trialID].contains(id),
                  let product = try await Product.products(for: [id]).first else {
              throw PurchaseFailure.unavailable
            }
            switch try await product.purchase() {
            case .success(let verification):
              guard case .verified(let transaction) = verification else { throw PurchaseFailure.unverified }
              await transaction.finish()
              result(["outcome": "purchased", "access": try await self.snapshot()])
            case .pending: result(["outcome": "pending"])
            case .userCancelled: result(["outcome": "cancelled"])
            @unknown default: throw PurchaseFailure.unavailable
            }
          case "redeem":
            #if os(iOS)
            SKPaymentQueue.default().presentCodeRedemptionSheet()
            #else
            NSWorkspace.shared.open(URL(string: "https://apps.apple.com/redeem?ctx=offercodes&id=6760154157")!)
            #endif
            result(nil)
          default: result(FlutterMethodNotImplemented)
          }
        } catch {
          result(FlutterError(code: "purchase_failed", message: error.localizedDescription, details: nil))
        }
      }
    }
    updates = Task { [weak self] in
      for await update in Transaction.updates {
        guard let self else { return }
        guard case .verified(let transaction) = update,
              [Self.unlockID, Self.trialID].contains(transaction.productID) else { continue }
        // Notify first; a failed refresh remains eligible for StoreKit redelivery.
        if let access = try? await self.snapshot() {
          self.channel.invokeMethod("accessChanged", arguments: access)
          await transaction.finish()
        }
      }
    }
  }

  private func snapshot() async throws -> [String: Any] {
    var paid = false
    var trialStart: Date?
    for await verification in Transaction.currentEntitlements {
      guard case .verified(let transaction) = verification,
            transaction.revocationDate == nil, !transaction.isUpgraded else { continue }
      if transaction.productID == Self.unlockID { paid = true }
      if transaction.productID == Self.trialID, transaction.ownershipType == .purchased {
        trialStart = min(trialStart ?? transaction.originalPurchaseDate, transaction.originalPurchaseDate)
      }
    }
    var legacy = readSecure("legacy") == "yes"
    if !legacy {
      if #available(iOS 16.0, macOS 13.0, *),
         let verification = try? await AppTransaction.shared,
         case .verified(let app) = verification,
         app.environment == .production,
         app.bundleID == Bundle.main.bundleIdentifier {
        #if os(iOS)
        // Last free builds predate the payment release. StoreKit uses the
        // original build number on iOS; sandbox receipts never qualify here.
        let old = Int(app.originalAppVersion).map { (1...144).contains($0) } ?? false
        #else
        let old = ["1.0", "1.0.0", "1.0.1"].contains(app.originalAppVersion)
        #endif
        if old { try writeSecure("legacy", value: "yes"); legacy = true }
      }
    }
    // A high-water clock survives reinstall and prevents clock rollback from
    // extending a redeemed trial. StoreKit retains its original purchase date.
    let now = max(Date().timeIntervalSince1970, Double(readSecure("lastSeen") ?? "0") ?? 0)
    try writeSecure("lastSeen", value: String(now))
    let end = trialStart?.addingTimeInterval(14 * 24 * 60 * 60)
    let allowed = paid || legacy || (end.map { now < $0.timeIntervalSince1970 } ?? false)
    expiryTimer?.invalidate()
    if !paid && !legacy, let end, end.timeIntervalSince1970 > now {
      expiryTimer = Timer.scheduledTimer(withTimeInterval: end.timeIntervalSince1970 - now, repeats: false) { [weak self] _ in
        Task { @MainActor in
          guard let self, let access = try? await self.snapshot() else { return }
          self.channel.invokeMethod("accessChanged", arguments: access)
        }
      }
    }
    if enabled { accessChanged?(allowed) }
    var value: [String: Any] = ["paid": paid, "legacy": legacy, "allowed": allowed,
                              "trialStarted": trialStart != nil, "checkedAt": now * 1000]
    if let end { value["trialEndsAt"] = end.timeIntervalSince1970 * 1000 }
    return value
  }

  private func secureQuery(_ key: String) -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: "studybible.purchase-access.v1",
     kSecAttrAccount as String: key]
  }
  private func readSecure(_ key: String) -> String? {
    var query = secureQuery(key)
    query[kSecReturnData as String] = true
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
          let data = item as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }
  private func writeSecure(_ key: String, value: String) throws {
    let query = secureQuery(key)
    let attributes: [String: Any] = [kSecValueData as String: Data(value.utf8)]
    var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    if status == errSecItemNotFound {
      var addition = query.merging(attributes) { _, new in new }
      addition[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
      status = SecItemAdd(addition as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw PurchaseFailure.storage }
  }
  enum PurchaseFailure: LocalizedError {
    case unavailable, unverified, storage
    var errorDescription: String? {
      switch self {
      case .unavailable: return "This purchase is not available from the App Store yet. Please try again later."
      case .unverified: return "Apple could not verify this purchase. Try Restore Purchases."
      case .storage: return "Access could not be saved securely. Please unlock your device and try again."
      }
    }
  }
  deinit { updates?.cancel(); expiryTimer?.invalidate() }
}

final class JournalPDFTextView: NSTextView {
  var pageHeight: CGFloat = 696
  private var pages: [NSRect] = []

  override func knowsPageRange(_ range: NSRangePointer) -> Bool {
    guard let layoutManager, let textContainer else { return false }
    layoutManager.ensureLayout(for: textContainer)
    pages.removeAll(keepingCapacity: true)
    var top = bounds.minY
    var bottom = top
    let glyphs = NSRange(location: 0, length: layoutManager.numberOfGlyphs)
    layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, _, _ in
      if used.maxY - top > self.pageHeight && used.minY > top {
        self.pages.append(NSRect(x: 0, y: top, width: self.bounds.width, height: used.minY - top))
        top = used.minY
      }
      bottom = used.maxY
    }
    pages.append(NSRect(x: 0, y: top, width: bounds.width, height: max(1, bottom - top)))
    range.pointee = NSRange(location: 1, length: pages.count)
    return true
  }

  override func rectForPage(_ page: Int) -> NSRect {
    pages[page - 1]
  }
}

private struct JournalPrintPageSetup {
  private let paper: NSSize?
  private let landscape: Bool
  private let margin: CGFloat

  init(args: [String: Any]) {
    if let width = args["pageWidth"] as? Double,
       let height = args["pageHeight"] as? Double,
       (400...1300).contains(width), (400...1300).contains(height) {
      paper = NSSize(width: min(width, height), height: max(width, height))
    } else {
      paper = nil
    }
    landscape = args["landscape"] as? Bool ?? false
    let requested = args["pageMargin"] as? Double ?? 48
    margin = (0...144).contains(requested) ? CGFloat(requested) : 48
  }

  func apply(to info: NSPrintInfo, savingPDF: Bool) {
    if let paper {
      info.orientation = .portrait
      info.paperSize = paper
      if landscape { info.orientation = .landscape }
    } else if savingPDF {
      info.paperSize = NSSize(width: 612, height: 792)
    }
    info.topMargin = margin
    info.bottomMargin = margin
    info.leftMargin = margin
    info.rightMargin = margin
    info.isHorizontallyCentered = false
    info.isVerticallyCentered = false
  }

  var webFrame: NSRect {
    guard let paper else { return NSRect(x: 0, y: 0, width: 688, height: 928) }
    let width = landscape ? paper.height : paper.width
    let height = landscape ? paper.width : paper.height
    return NSRect(x: 0, y: 0, width: (width - 2 * margin) * 4 / 3,
                  height: (height - 2 * margin) * 4 / 3)
  }
}

@MainActor
private final class JournalWebPrintJob: NSObject, WKNavigationDelegate {
  private let title: String
  private let output: URL?
  private let page: JournalPrintPageSetup
  private weak var presentingWindow: NSWindow?
  private var completion: FlutterResult?
  private let renderingWindow: NSWindow
  private let webView: WKWebView

  init(title: String, savingPDF: Bool, page: JournalPrintPageSetup,
       presentingWindow: NSWindow?, completion: @escaping FlutterResult) {
    self.title = title
    self.page = page
    self.presentingWindow = presentingWindow
    self.completion = completion
    output = savingPDF ? FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString).appendingPathExtension("pdf") : nil
    let frame = page.webFrame
    renderingWindow = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    configuration.defaultWebpagePreferences.allowsContentJavaScript = false
    webView = WKWebView(frame: frame, configuration: configuration)
    super.init()
    renderingWindow.contentView = webView
    webView.navigationDelegate = self
  }

  func start(html: String) {
    webView.loadHTMLString(html, baseURL: nil)
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard completion != nil else { return }
    let info = output.map {
      NSPrintInfo(dictionary: [.jobDisposition: NSPrintInfo.JobDisposition.save, .jobSavingURL: $0])
    } ?? (NSPrintInfo.shared.copy() as! NSPrintInfo)
    page.apply(to: info, savingPDF: output != nil)
    let operation = webView.printOperation(with: info)
    operation.jobTitle = title
    operation.showsPrintPanel = output == nil
    operation.showsProgressPanel = output == nil
    operation.canSpawnSeparateThread = true
    operation.runModal(
      for: output == nil ? (presentingWindow ?? renderingWindow) : renderingWindow,
      delegate: self,
      didRun: #selector(didPrint(_:success:contextInfo:)),
      contextInfo: nil
    )
  }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    fail(error.localizedDescription)
  }

  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    fail(error.localizedDescription)
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    fail("The Journal print layout could not load.")
  }

  @objc private func didPrint(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
    guard let output else {
      finish(nil)
      return
    }
    guard success else {
      fail("Could not create the PDF.")
      return
    }
    do {
      finish(FlutterStandardTypedData(bytes: try Data(contentsOf: output)))
    } catch {
      fail(error.localizedDescription)
    }
  }

  private func fail(_ message: String) {
    finish(FlutterError(code: "journal_web_print_failed", message: message, details: nil))
  }

  private func finish(_ response: Any?) {
    guard let completion else { return }
    self.completion = nil
    if let output { try? FileManager.default.removeItem(at: output) }
    completion(response)
  }
}

// The native pickers grant access to the selected document. Keep the bookmark
// with the Journal note so a subsequent save can update it after a relaunch.
private final class JournalFiles {
  private let recentPDFs: JournalPDFHistory
  private let queue = DispatchQueue(label: "studybible.journal_files")
  private static let wordLimit = 50 * 1024 * 1024
  private static let pdfLimit = 100 * 1024 * 1024

  init(recentPDFs: JournalPDFHistory) { self.recentPDFs = recentPDFs }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "open", "openWordOrPdf", "chooseOriginalDocument":
      let extensions: [String]
      if let ext = args["extension"] as? String, ["docx", "pdf", "html", "htm", "rtf", "txt"].contains(ext) {
        extensions = [ext]
      } else {
        extensions = call.method == "open" ? ["docx", "pdf", "html", "htm", "rtf", "txt", "journal", "json"] : ["docx", "pdf", "html", "htm", "rtf", "txt"]
      }
      let panel = NSOpenPanel()
      panel.allowedContentTypes = extensions.compactMap { UTType(filenameExtension: $0) }
      panel.prompt = call.method == "chooseOriginalDocument" ? "Select" : "Open"
      panel.directoryURL = Self.directory(args)
      recentPDFs.pendingOpen = nil
      let recentPicker = call.method != "chooseOriginalDocument" && extensions.contains("pdf")
        ? JournalPDFHistory.Picker(panel: panel, entries: recentPDFs.entries) : nil
      panel.begin { response in
        if let recent = recentPicker?.selection {
          self.recentPDFs.pendingOpen = recent
          result(["path": recent.path])
          return
        }
        guard response == .OK, let url = panel.url else { result(nil); return }
        let selectingOriginal = call.method == "chooseOriginalDocument"
        let isWord = ["docx", "html", "htm", "rtf", "txt"].contains(url.pathExtension.lowercased())
        guard selectingOriginal || isWord else { result(["path": url.path]); return }
        self.perform(result) {
          let bytes = try Self.coordinate(url) { try Self.read($0) }
          let original = try? Self.reference(url, bytes: bytes)
          if selectingOriginal {
            guard let original else { throw CocoaError(.fileReadNoPermission) }
            return original
          }
          var picked: [String: Any] = ["path": url.path, "bytes": FlutterStandardTypedData(bytes: bytes)]
          if let original { picked["original"] = original }
          return picked
        }
      }
    case "saveDocument":
      guard let name = args["name"] as? String,
            let type = UTType(filenameExtension: (name as NSString).pathExtension.lowercased()),
            let bytes = (args["bytes"] as? FlutterStandardTypedData)?.data else {
        result(FlutterMethodNotImplemented)
        return
      }
      let panel = NSSavePanel()
      panel.title = "Save Document"
      panel.nameFieldStringValue = name
      panel.allowedContentTypes = [type]
      panel.directoryURL = Self.directory(args)
      panel.begin { response in
        guard response == .OK, let url = panel.url else { result(nil); return }
        self.perform({ value in
          if !(value is FlutterError) { self.recentPDFs.remember(url) }
          result(value)
        }) {
          try Self.coordinate(url, writing: .forReplacing) { try bytes.write(to: $0, options: .atomic) }
          if let original = try? Self.reference(url, bytes: bytes) {
            return ["original": original]
          }
          return ["pending": [
            "name": url.lastPathComponent, "path": url.path,
            "fingerprint": Self.fingerprint(bytes), "needsSelection": true,
          ]]
        }
      }
    case "replaceOriginalDocument":
      perform(result) {
        guard let original = args["original"] as? [String: String],
              let encoded = original["bookmark"], let bookmark = Data(base64Encoded: encoded),
              let bytes = (args["bytes"] as? FlutterStandardTypedData)?.data else {
          throw CocoaError(.fileWriteNoPermission)
        }
        var stale = false
        let url = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
                          relativeTo: nil, bookmarkDataIsStale: &stale)
        guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileWriteNoPermission) }
        defer { url.stopAccessingSecurityScopedResource() }
        guard url.lastPathComponent == original["name"] else { throw CocoaError(.fileWriteNoPermission) }
        // Providers may keep a placeholder until a coordinated read asks for
        // content. Read before taking the writer's lock, then fingerprint again
        // under that lock so intervening edits cannot be overwritten.
        do {
          try Self.coordinate(url) { target in
            let input = try FileHandle(forReadingFrom: target)
            defer { try? input.close() }
            _ = try input.read(upToCount: 1)
          }
        } catch {
          let accessError = error as NSError
          NSLog("Journal could not read the linked file (%@ %ld)", accessError.domain, accessError.code)
          return FlutterError(code: "journal_original_unavailable",
            message: "Journal couldn’t open the current version of the linked file. Download it in Finder, then try Save again.",
            details: nil)
        }

        let matches = try Self.coordinate(url, writing: []) { target in
          let current = try Self.read(target)
          guard Self.fingerprint(current) == original["fingerprint"] else { return false }
          if current != bytes { try bytes.write(to: target, options: .atomic) }
          return true
        }
        guard matches else {
          return FlutterError(code: "journal_original_changed",
            message: "The original changed since you opened or saved it. Open the latest file or use Save As.",
            details: nil)
        }
        return (try? Self.reference(url, bytes: bytes)) ??
          original.merging(["fingerprint": Self.fingerprint(bytes)]) { _, newest in newest }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func perform(_ result: @escaping FlutterResult, _ work: @escaping () throws -> Any) {
    queue.async {
      let value: Any
      do {
        value = try work()
      } catch {
        value = FlutterError(code: "journal_file_access", message: error.localizedDescription, details: nil)
      }
      DispatchQueue.main.async { result(value) }
    }
  }

  private static func directory(_ args: [String: Any]) -> URL? {
    (args["directory"] as? String).map { URL(fileURLWithPath: $0, isDirectory: true) }
  }

  private static func coordinate<T>(_ url: URL,
                                    writing: NSFileCoordinator.WritingOptions? = nil,
                                    _ work: (URL) throws -> T) throws -> T {
    var coordinationError: NSError?
    var outcome: Result<T, Error>?
    let coordinator = NSFileCoordinator()
    let accessor: (URL) -> Void = { target in outcome = Result { try work(target) } }
    if let writing {
      coordinator.coordinate(writingItemAt: url, options: writing, error: &coordinationError, byAccessor: accessor)
    } else {
      coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError, byAccessor: accessor)
    }
    if let coordinationError { throw coordinationError }
    guard let outcome else { throw CocoaError(.fileReadUnknown) }
    return try outcome.get()
  }

  private static func read(_ url: URL) throws -> Data {
    let limit = url.pathExtension.lowercased() == "pdf" ? pdfLimit : wordLimit
    let metadata = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard metadata.isRegularFile == true, (metadata.fileSize ?? 0) <= limit else {
      throw CocoaError(.fileReadTooLarge)
    }
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    let bytes = try file.read(upToCount: limit + 1) ?? Data()
    guard bytes.count <= limit else { throw CocoaError(.fileReadTooLarge) }
    return bytes
  }

  private static func fingerprint(_ bytes: Data) -> String {
    Data(SHA256.hash(data: bytes)).base64EncodedString()
  }

  private static func reference(_ url: URL, bytes: Data) throws -> [String: String] {
    let bookmark = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    return [
      "name": url.lastPathComponent, "path": url.path,
      "bookmark": bookmark.base64EncodedString(), "fingerprint": fingerprint(bytes),
    ]
  }
}

import Flutter
import StoreKit
import Security
import CoreMotion
import UIKit
import UniformTypeIdentifiers
import QuickLook
import CryptoKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var purchaseBridge: AnyObject?
  private var richClipboardChannel: FlutterMethodChannel?
  private var libraryRootBridge: LibraryRootFolderBridge?
  private var journalFilesBridge: JournalFilesBridge?
  private var readerTiltMotionBridge: ReaderTiltMotionBridge?
  private var narrationThermalBridge: NarrationThermalBridge?
  private var narrationMediaBridge: NarrationMediaBridge?
  private let watchRemoteBridge = WatchRemoteBridge()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if #available(iOS 15.0, *), let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "StudyBiblePurchaseBridge") {
      let purchases = StudyBiblePurchaseBridge(messenger: registrar.messenger())
      purchases.accessChanged = { [weak self] allowed in self?.watchRemoteBridge.setPurchaseAccess(allowed) }
      purchaseBridge = purchases
      if WatchRemoteBridge.requiresPurchaseAccess { purchases.startAccessChecks() }
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PublisherContent") {
      let channel = FlutterMethodChannel(name: "studybible/publisher_content", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { call, result in
        guard call.method == "paths" else { result(FlutterMethodNotImplemented); return }
        do {
          let files = FileManager.default
          var store = try files.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true).appendingPathComponent("PublisherContent-v1")
          try files.createDirectory(at: store, withIntermediateDirectories: true)
          var values = URLResourceValues()
          values.isExcludedFromBackup = true
          try store.setResourceValues(values)
          let key = FlutterDartProject.lookupKey(forAsset: "assets/publisher_delivery.json")
          guard let index = Bundle.main.url(forResource: key, withExtension: nil) else {
            result(FlutterError(code: "publisher_index", message: "Missing offline library index", details: nil)); return
          }
          result(["store": store.path, "assets": index.deletingLastPathComponent().deletingLastPathComponent().path])
        } catch { result(FlutterError(code: "publisher_store", message: error.localizedDescription, details: nil)) }
      }
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "RichClipboardBridge") {
      let clipboard = FlutterMethodChannel(name: "studybible/rich_clipboard", binaryMessenger: registrar.messenger())
      clipboard.setMethodCallHandler { call, result in
        if call.method == "writeImage" {
          guard let args = call.arguments as? [String:Any],let bytes = args["bytes"] as? FlutterStandardTypedData,
            let image = UIImage(data:bytes.data) else {result(FlutterError(code:"invalid_image",message:"Could not read image",details:nil)); return}
          UIPasteboard.general.image = image
          result(nil); return
        }
        if call.method == "readImage" {
          if let png = UIPasteboard.general.image?.pngData() {result(FlutterStandardTypedData(bytes:png))} else {result(nil)}
          return
        }
        if call.method == "readHtml" {
          let data = UIPasteboard.general.data(forPasteboardType: UTType.html.identifier)
          result(data.flatMap { String(data: $0, encoding: .utf8) })
          return
        }
        guard call.method == "write" else { result(FlutterMethodNotImplemented); return }
        guard let args = call.arguments as? [String: Any], let text = args["text"] as? String,
          let html = args["html"] as? String else {
          result(FlutterError(code: "invalid_arguments", message: "Missing clipboard text or HTML", details: nil)); return
        }
        var item: [String: Any] = [UTType.html.identifier: Data(html.utf8)]
        // A flattened picture group carries a real PNG and no placeholder text.
        if let png = (args["png"] as? FlutterStandardTypedData)?.data { item[UTType.png.identifier] = png }
        if !text.isEmpty { item[UTType.utf8PlainText.identifier] = text }
        UIPasteboard.general.items = [item]
        result(nil)
      }
      richClipboardChannel = clipboard
    }

    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "NarrationThermalBridge") {
      narrationThermalBridge = NarrationThermalBridge(registrar: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "LibraryRootFolderBridge"
    ) {
      libraryRootBridge = LibraryRootFolderBridge(registrar: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "JournalFilesBridge") {
      let files = JournalFilesBridge(registrar: registrar)
      registrar.addSceneDelegate(files)
      journalFilesBridge = files
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ReaderTiltMotionBridge") {
      readerTiltMotionBridge = ReaderTiltMotionBridge(registrar: registrar)
    }
    // After plugin registration, so its audio session wins over audioplayers'.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "NarrationMediaBridge") {
      let media = NarrationMediaBridge(registrar: registrar)
      narrationMediaBridge = media
      media.nativeCommandHandler = { [weak self] command in
        self?.watchRemoteBridge.handleMediaCommand(command) ?? false
      }
      watchRemoteBridge.nativePlaybackChanged = { [weak media] active in
        media?.setNativePlaybackActive(active)
      }
      media.setNativePlaybackActive(watchRemoteBridge.hasNativePlayback)
      watchRemoteBridge.attach(messenger: registrar.messenger())
    }
  }
}

final class ReaderTiltMotionBridge: NSObject, FlutterStreamHandler {
  private let manager = CMMotionManager()
  private var sink: FlutterEventSink?

  init(registrar: FlutterPluginRegistrar) {
    super.init()
    FlutterEventChannel(
      name: "studybible/reader_tilt_motion",
      binaryMessenger: registrar.messenger()
    ).setStreamHandler(self)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    guard manager.isDeviceMotionAvailable else {
      return FlutterError(code: "motion_unavailable", message: "Device motion is unavailable.", details: nil)
    }
    sink = events
    manager.deviceMotionUpdateInterval = 1.0 / 60.0
    manager.startDeviceMotionUpdates(using: .xArbitraryCorrectedZVertical, to: .main) { [weak self] motion, error in
      if let error = error {
        self?.sink?(FlutterError(code: "motion_error", message: error.localizedDescription, details: nil))
        return
      }
      guard let motion = motion else { return }
      let interfaceOrientation = UIApplication.shared.connectedScenes
        .compactMap { ($0 as? UIWindowScene)?.interfaceOrientation }
        .first ?? .portrait
      let orientation: String
      switch interfaceOrientation {
      case .portraitUpsideDown:
        orientation = "portraitUpsideDown"
      case .landscapeLeft:
        orientation = "landscapeLeft"
      case .landscapeRight:
        orientation = "landscapeRight"
      default:
        orientation = "portrait"
      }
      self?.sink?([
        "attitudePitch": motion.attitude.pitch,
        "attitudeRoll": motion.attitude.roll,
        "orientation": orientation,
      ])
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    manager.stopDeviceMotionUpdates()
    sink = nil
    return nil
  }
}

final class LibraryRootFolderBridge: NSObject, UIDocumentPickerDelegate {
  private enum PendingSelectionKind {
    case folder
    case scannedHtmlFile
    case importFileCopies
    case importZipCopy
    case importPackageCopies
    case importCollectionCopy
    case importFolderCopies

    var requestLabel: String {
      switch self {
      case .folder:
        return "folder"
      case .scannedHtmlFile:
        return "scanned HTML file"
      case .importFileCopies:
        return "import file copy"
      case .importZipCopy:
        return "Pioneer ZIP import copy"
      case .importPackageCopies:
        return "studybook import copy"
      case .importCollectionCopy:
        return "study collection import copy"
      case .importFolderCopies:
        return "import folder copy"
      }
    }
  }

  private let channel: FlutterMethodChannel
  private var pendingResult: FlutterResult?
  private var pendingSelectionKind: PendingSelectionKind?
  private var securityScopedURLs: [URL] = []

  init(registrar: FlutterPluginRegistrar) {
    channel = FlutterMethodChannel(
      name: "studybible/library_root",
      binaryMessenger: registrar.messenger()
    )
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "pickFolder":
        self?.pickFolder(result: result)
      case "pickScannedHtmlFile":
        self?.pickScannedHtmlFile(result: result)
      case "pickImportFiles":
        self?.pickImportFiles(call.arguments, result: result)
      case "pickImportFolders":
        self?.pickImportFolders(result: result)
      case "activateBookmark":
        self?.activateBookmark(call.arguments, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func pickImportFolders(result: @escaping FlutterResult) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, let presenter = Self.topViewController() else {
        result(FlutterError(code: "folder_picker_unavailable", message: "Unable to present the book folder picker on iOS.", details: nil))
        return
      }
      let picker: UIDocumentPickerViewController
      if #available(iOS 14.0, *) {
        // UIKit asserts when a folder content type is combined with
        // asCopy=true. Open the selected directory under temporary
        // security-scoped access; Dart immediately copies its package
        // children into app-managed storage.
        picker = UIDocumentPickerViewController(
          forOpeningContentTypes: [.folder],
          asCopy: false
        )
      } else {
        picker = UIDocumentPickerViewController(
          documentTypes: ["public.folder"],
          in: .open
        )
      }
      picker.delegate = self
      // iOS Files providers reliably return the directory the user is
      // currently viewing when this is a single-folder request. Asking for
      // multiple folders makes package folders navigation targets in
      // providers such as OneDrive, leaving no usable selection action.
      picker.allowsMultipleSelection = false
      picker.modalPresentationStyle = .formSheet
      self.pendingSelectionKind = .importFolderCopies
      self.pendingResult = result
      presenter.present(picker, animated: true)
    }
  }

  private func pickFolder(result: @escaping FlutterResult) {
    presentPicker(
      kind: .folder,
      documentTypeIdentifiers: ["public.folder"],
      result: result
    )
  }

  private func pickScannedHtmlFile(result: @escaping FlutterResult) {
    presentPicker(
      kind: .scannedHtmlFile,
      documentTypeIdentifiers: ["public.html"],
      result: result
    )
  }

  private func pickImportFiles(_ arguments: Any?, result: @escaping FlutterResult) {
    let args = arguments as? [String: Any]
    let kind = (args?["kind"] as? String) ?? "html"
    DispatchQueue.main.async { [weak self] in
      print("StudyBible2: iOS import file picker requested (kind=\(kind)).")
      guard let self = self, let presenter = Self.topViewController() else {
        result(
          FlutterError(
            code: "file_picker_unavailable",
            message: "Unable to present the CaptureClipper file picker on iOS.",
            details: nil
          )
        )
        return
      }

      let picker: UIDocumentPickerViewController
      if kind == "pioneerZip" {
        if #available(iOS 14.0, *) {
          // Google Drive may advertise a ZIP as public.zip-archive,
          // public.archive, public.data, or a provider-specific dynamic type.
          // Include the broad fallbacks so Files can enable the document;
          // Dart still requires the selected filename to end in .zip.
          var contentTypes: [UTType] = [.zip, .archive, .data, .item]
          if let extensionType = UTType(filenameExtension: "zip"),
             !contentTypes.contains(extensionType) {
            contentTypes.append(extensionType)
          }
          picker = UIDocumentPickerViewController(
            forOpeningContentTypes: contentTypes,
            asCopy: true
          )
        } else {
          picker = UIDocumentPickerViewController(
            documentTypes: ["public.zip-archive", "public.archive", "public.data", "public.item"],
            in: .import
          )
        }
      } else if kind == "collection" || kind == "bookPackage" || kind == "pioneerPackage" {
        if #available(iOS 14.0, *) {
          // Ask to open one file, with the broad public.item type plus the
          // well-known zip archive type (a .studybook package is literally
          // a ZIP archive under a custom extension). Some cloud providers
          // (OneDrive observed) gray out files they can't confidently type
          // when only the fully generic public.item type is requested for
          // in-place opening; explicitly recognizing .zip lets the provider
          // resolve the file's underlying format. Restricting capability
          // negotiation to a custom package UTI or using the legacy
          // `.import` controller can make OneDrive fail while enumerating
          // the provider before a file is selected.
          picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [.zip, .item],
            asCopy: false
          )
        } else {
          picker = UIDocumentPickerViewController(
            documentTypes: ["public.item"],
            in: .import
          )
        }
      } else if #available(iOS 14.0, *) {
        var contentTypes: [UTType]
        if kind == "assets" {
          contentTypes = [.html, .image, .plainText, .json]
          contentTypes.append(
            contentsOf: ["json", "htm", "html", "css", "txt", "jpg", "jpeg", "png", "gif", "webp"]
              .compactMap { UTType(filenameExtension: $0) }
          )
        } else {
          contentTypes = [.html]
          contentTypes.append(
            contentsOf: ["htm", "html"].compactMap { UTType(filenameExtension: $0) }
          )
        }
        // asCopy hands the app readable local copies; the OneDrive originals
        // are never opened in place, moved, or modified.
        picker = UIDocumentPickerViewController(
          forOpeningContentTypes: contentTypes,
          asCopy: true
        )
      } else {
        let documentTypes: [String]
        switch kind {
        case "assets":
          documentTypes = ["public.json", "public.html", "public.image", "public.text", "public.data"]
        default:
          documentTypes = ["public.html"]
        }
        picker = UIDocumentPickerViewController(
          documentTypes: documentTypes,
          in: .import
        )
      }
      picker.delegate = self
      // OneDrive and Google Drive on the physical iPad disable their entire
      // provider location when multi-document selection is required. A
      // single copied-document request preserves provider navigation; users
      // can repeat the import action for additional books.
      picker.allowsMultipleSelection =
        kind != "pioneerZip" && kind != "collection" && kind != "bookPackage" && kind != "pioneerPackage"
      picker.modalPresentationStyle = .formSheet
      self.pendingSelectionKind =
        kind == "pioneerZip"
          ? .importZipCopy
          : kind == "collection"
          ? .importCollectionCopy
          : (kind == "bookPackage" || kind == "pioneerPackage")
            ? .importPackageCopies
            : .importFileCopies
      self.pendingResult = result
      let isPioneerPackageKind =
        kind == "collection" || kind == "bookPackage" || kind == "pioneerPackage"
      let loggedContentTypes =
        kind == "pioneerZip"
          ? "[public.zip-archive, public.archive, public.data, public.item]"
          : isPioneerPackageKind ? "[public.item]" : "[content-specific]"
      let loggedCopyMode = isPioneerPackageKind ? "open-then-copy-locally" : "asCopy=true"
      let loggedMultipleSelection = !isPioneerPackageKind && kind != "pioneerZip"
      print(
        "StudyBible2: presenting copied-document picker. "
          + "kind=\(kind) contentTypes=\(loggedContentTypes) "
          + "copyMode=\(loggedCopyMode) "
          + "allowsMultipleSelection=\(loggedMultipleSelection) filesOnly=true."
      )
      presenter.present(picker, animated: true)
      print("StudyBible2: copied-document picker presentation requested successfully.")
    }
  }

  private func presentPicker(
    kind: PendingSelectionKind,
    documentTypeIdentifiers: [String],
    result: @escaping FlutterResult
  ) {
    DispatchQueue.main.async { [weak self] in
      print(
        "StudyBible2: iOS \(kind.requestLabel) picker requested. "
          + "contentTypes=\(documentTypeIdentifiers) mode=open asCopy=false. "
          + "Note: providers that do not support folder access grants are shown "
          + "faded by iOS; the app receives no callback for faded locations."
      )
      guard let self = self else {
        result(
          FlutterError(
            code: "folder_picker_unavailable",
            message: "Unable to present the CaptureClipper picker on iOS.",
            details: nil
          )
        )
        return
      }

      guard let presenter = Self.topViewController() else {
        result(
          FlutterError(
            code: "folder_picker_unavailable",
            message: "Unable to present the CaptureClipper picker on iOS.",
            details: nil
          )
        )
        return
      }

      let picker: UIDocumentPickerViewController
      if #available(iOS 14.0, *) {
        let contentTypes = documentTypeIdentifiers.compactMap { UTType($0) }
        picker = UIDocumentPickerViewController(
          forOpeningContentTypes: contentTypes,
          asCopy: false
        )
      } else {
        picker = UIDocumentPickerViewController(
          documentTypes: documentTypeIdentifiers,
          in: .open
        )
      }
      picker.delegate = self
      picker.allowsMultipleSelection = false
      picker.modalPresentationStyle = .formSheet
      self.pendingSelectionKind = kind
      self.pendingResult = result
      presenter.present(picker, animated: true)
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
        options: [],
        relativeTo: nil,
        bookmarkDataIsStale: &isStale
      )
      if url.startAccessingSecurityScopedResource() {
        securityScopedURLs.append(url)
      }
      result(url.path)
    } catch {
      result(
        FlutterError(
          code: "bookmark_activate_failed",
          message: error.localizedDescription,
          details: nil
        )
      )
    }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let selectionKind = pendingSelectionKind ?? .folder
    if selectionKind == .importFileCopies || selectionKind == .importZipCopy || selectionKind == .importPackageCopies || selectionKind == .importCollectionCopy || selectionKind == .importFolderCopies {
      guard !urls.isEmpty else {
        print("StudyBible2: iOS import file picker returned no selection.")
        finish(
          FlutterError(
            code: "file_picker_empty",
            message: "No files were returned by the Files picker.",
            details: nil
          )
        )
        return
      }
      if selectionKind == .importPackageCopies {
        let invalidNames = urls
          .map { $0.lastPathComponent }
          .filter {
            let lower = $0.lowercased()
            // Some export/backup tools append a redundant .zip suffix on
            // top of .studybook (e.g. "Book.studybook.zip"); a .studybook
            // package is itself a ZIP archive, so accept that variant too.
            return !lower.hasSuffix(".studybook") && !lower.hasSuffix(".studybook.zip")
          }
        if !invalidNames.isEmpty {
          print("StudyBible2: rejected non-studybook copied selection(s): \(invalidNames).")
          finish(
            FlutterError(
              code: "invalid_studybook_selection",
              message: "Choose an individual book package, not a collection file.",
              details: invalidNames
            )
          )
          return
        }
      }
      if selectionKind == .importZipCopy {
        let invalidNames = urls
          .map { $0.lastPathComponent }
          .filter { !$0.lowercased().hasSuffix(".zip") }
        if !invalidNames.isEmpty {
          finish(
            FlutterError(
              code: "invalid_pioneer_zip_selection",
              message: "Choose the Pioneer Library ZIP file you downloaded.",
              details: invalidNames
            )
          )
          return
        }
      }
      if selectionKind == .importCollectionCopy {
        // A .studycollection file is itself a ZIP archive, so a user who
        // downloaded or renamed it as a plain .zip shouldn't be blocked here;
        // the Dart-side inspect() validates the actual archive contents.
        let invalidNames = urls.map { $0.lastPathComponent }.filter {
          let lower = $0.lowercased()
          return !lower.hasSuffix(".studycollection") && !lower.hasSuffix(".zip")
        }
        if !invalidNames.isEmpty {
          finish(FlutterError(code: "invalid_studycollection_selection", message: "That is an individual book package. Choose Pioneers.studycollection to check the full collection.", details: invalidNames))
          return
        }
      }
      var returnedPaths: [String] = []
      for url in urls {
        let startedAccessing = url.startAccessingSecurityScopedResource()
        print(
          "StudyBible2: iOS import picker selection at \(url.path). "
            + "securityScopedAccess=\(startedAccessing ? "started" : "not needed")."
        )
        if selectionKind == .importPackageCopies || selectionKind == .importCollectionCopy {
          do {
            let caches = try FileManager.default.url(
              for: .cachesDirectory,
              in: .userDomainMask,
              appropriateFor: nil,
              create: true
            )
            let inbox = caches.appendingPathComponent("FilesProviderImports", isDirectory: true)
            try FileManager.default.createDirectory(
              at: inbox,
              withIntermediateDirectories: true
            )
            let localURL = inbox.appendingPathComponent(
              "\(UUID().uuidString)-\(url.lastPathComponent)",
              isDirectory: false
            )
            var coordinationError: NSError?
            var coordinatedCopyError: Error?
            var copied = false
            NSFileCoordinator().coordinate(
              readingItemAt: url,
              options: [],
              error: &coordinationError
            ) { coordinatedURL in
              do {
                try FileManager.default.copyItem(at: coordinatedURL, to: localURL)
                copied = true
              } catch {
                coordinatedCopyError = error
              }
            }
            if let error = coordinationError ?? coordinatedCopyError as NSError? {
              throw error
            }
            if !copied {
              throw NSError(
                domain: "StudyBibleFileProviderImport",
                code: 1,
                userInfo: [
                  NSLocalizedDescriptionKey: "OneDrive did not make the selected package available for copying."
                ]
              )
            }
            returnedPaths.append(localURL.path)
          } catch {
            if startedAccessing { url.stopAccessingSecurityScopedResource() }
            finish(
              FlutterError(
                code: "provider_file_copy_failed",
                message: "The selected package could not be copied into StudyBible storage.",
                details: error.localizedDescription
              )
            )
            return
          }
          if startedAccessing { url.stopAccessingSecurityScopedResource() }
        } else {
          returnedPaths.append(url.path)
          if startedAccessing {
            securityScopedURLs.append(url)
          }
        }
      }
      finish(["paths": returnedPaths])
      return
    }
    guard let url = urls.first else {
      print("StudyBible2: iOS \(selectionKind.requestLabel) picker returned no selection.")
      finish(
        FlutterError(
          code: "folder_picker_empty",
          message:
            "OneDrive did not grant folder access. Open the Files app, confirm OneDrive is enabled and signed in, then select the CloudFiles folder inside OneDrive. If folder access is still unavailable, use Pick Scanned HTML File.",
          details: nil
        )
      )
      return
    }

    do {
      let selectedIsDirectory = (try? url.resourceValues(
        forKeys: [.isDirectoryKey]
      ).isDirectory) ?? false
      var selectedTypeIdentifier = "(unknown)"
      if #available(iOS 14.0, *) {
        selectedTypeIdentifier = (try? url.resourceValues(
          forKeys: [.contentTypeKey]
        ).contentType?.identifier) ?? "(unknown)"
      }
      print(
        "StudyBible2: iOS \(selectionKind.requestLabel) picker selected \(url.path). "
          + "selectedItemIsFolder=\(selectedIsDirectory) "
          + "typeIdentifier=\(selectedTypeIdentifier) "
          + "providerUbiquitous=\((try? url.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem) ?? false)."
      )
      let returnedURL: URL
      switch selectionKind {
      case .folder:
        returnedURL = url
      case .scannedHtmlFile:
        returnedURL = selectedIsDirectory ? url : url.deletingLastPathComponent()
      case .importFileCopies, .importZipCopy, .importPackageCopies, .importCollectionCopy, .importFolderCopies:
        // Handled by the early return above; kept for switch exhaustiveness.
        returnedURL = url
      }
      let returnedIsDirectory = (try? returnedURL.resourceValues(
        forKeys: [.isDirectoryKey]
      ).isDirectory) ?? false
      print(
        "StudyBible2: iOS picker returning \(returnedURL.path). returnedIsFolder=\(returnedIsDirectory)."
      )
      let bookmark = try returnedURL.bookmarkData(
        options: [.minimalBookmark],
        includingResourceValuesForKeys: nil,
        relativeTo: nil
      )
      print("StudyBible2: iOS picker bookmark created for \(returnedURL.path).")
      let startedAccessing = returnedURL.startAccessingSecurityScopedResource()
      print(
        "StudyBible2: iOS picker security-scoped access \(startedAccessing ? "started" : "not started") for \(returnedURL.path)."
      )
      if startedAccessing {
        securityScopedURLs.append(returnedURL)
      }
      finish([
        "path": returnedURL.path,
        "bookmark": bookmark.base64EncodedString(),
      ])
    } catch {
      finish(
        FlutterError(
          code: "bookmark_failed",
          message:
            "OneDrive did not grant folder access. Open the Files app, confirm OneDrive is enabled and signed in, then select the CloudFiles folder inside OneDrive. If folder access is still unavailable, use Pick Scanned HTML File.\n\n\(error.localizedDescription)",
          details: nil
        )
      )
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let selectionKind = pendingSelectionKind ?? .folder
    print("StudyBible2: iOS \(selectionKind.requestLabel) picker cancelled.")
    finish(nil)
  }

  private func finish(_ value: Any?) {
    let result = pendingResult
    pendingResult = nil
    pendingSelectionKind = nil
    result?(value)
  }

  fileprivate static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let keyWindow = scenes
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
    var topViewController = keyWindow?.rootViewController
    while let presented = topViewController?.presentedViewController {
      topViewController = presented
    }
    return topViewController
  }
}

private final class JournalManagedDocument: UIDocument {
  var bytes = Data()
  override func load(fromContents contents: Any, ofType typeName: String?) throws {
    guard let data = contents as? Data, data.count <= 100 * 1024 * 1024 else {
      throw CocoaError(.fileReadTooLarge)
    }
    bytes = data
  }
  override func contents(forType typeName: String) throws -> Any { bytes }
}

final class JournalFilesBridge: NSObject, UIDocumentPickerDelegate,
  UIAdaptivePresentationControllerDelegate, QLPreviewControllerDataSource,
  FlutterSceneLifeCycleDelegate, FlutterStreamHandler {
  private let channel: FlutterMethodChannel
  private let wordImportQueue = DispatchQueue(label: "studybible.journal.word-import", qos: .userInitiated)
  private var wordImportSink: FlutterEventSink?
  private var pendingWordImports: [[String: Any]] = []
  private let openingLocationKey = "journal.files.openingLocation"
  private var choosingOpeningFolder = false
  private var choosingWordOriginal = false
  private static let maxWordBytes = 20 * 1024 * 1024
  private static let maxPdfBytes = 100 * 1024 * 1024
  private var pickerLocationScope: URL?
  private var importCopyDirectory: URL?
  private var pickerResult: FlutterResult?
  private weak var activePicker: UIDocumentPickerViewController?
  private var backupExportSource: URL?
  private var exportFile: URL?
  private var exportDocumentBytes: Data?
  private var savedDocumentScope: URL?
  private var savedDocument: JournalManagedDocument?
  private var previewURL: URL?

  init(registrar: FlutterPluginRegistrar) {
    channel = FlutterMethodChannel(name: "studybible/journal_files", binaryMessenger: registrar.messenger())
    super.init()
    FlutterEventChannel(
      name: "studybible/journal_word_import",
      binaryMessenger: registrar.messenger()
    ).setStreamHandler(self)
    channel.setMethodCallHandler { [weak self] call, result in
      DispatchQueue.main.async {
        guard let self = self else {
          result(FlutterError(code: "journal_files_unavailable", message: "Could not open Files.", details: nil))
          return
        }
        self.handle(call, result: result)
      }
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let presenter = LibraryRootFolderBridge.topViewController(),
          presenter.viewIfLoaded?.window != nil else {
      result(FlutterError(code: "journal_files_unavailable", message: "Could not open Files. Try again.", details: nil))
      return
    }
    if presenter.isBeingDismissed, let transition = presenter.transitionCoordinator {
      if transition.animate(alongsideTransition: nil, completion: { [self] _ in
        handle(call, result: result)
      }) { return }
    }
    guard pickerResult == nil else {
      result(FlutterError(code: "journal_files_busy", message: "Finish the open Files dialog first.", details: nil))
      return
    }
    switch call.method {
    case "printPdf":
      // A Journal document already rendered as PDF goes to the iOS print sheet.
      guard let bytes = (call.arguments as? [String: Any])?["bytes"] as? FlutterStandardTypedData,
            !bytes.data.isEmpty else {
        result(FlutterError(code: "journal_print_empty", message: "There was nothing to print.", details: nil))
        return
      }
      let printer = UIPrintInteractionController.shared
      let info = UIPrintInfo.printInfo()
      info.outputType = .general
      info.jobName = ((call.arguments as? [String: Any])?["title"] as? String) ?? "Journal"
      printer.printInfo = info
      printer.printingItem = bytes.data
      if UIDevice.current.userInterfaceIdiom == .pad, let view = presenter.view {
        printer.present(from: CGRect(x: view.bounds.midX, y: view.bounds.minY + 60, width: 1, height: 1),
                        in: view, animated: true, completionHandler: nil)
      } else {
        printer.present(animated: true, completionHandler: nil)
      }
      result(nil)
    case "open":
      let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: false)
      present(picker, from: presenter, result: result)
    case "chooseOpeningFolder":
      choosingOpeningFolder = true
      let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
      present(picker, from: presenter, result: result)
    case "openWordOrPdf", "chooseWordOriginal", "chooseOriginalDocument":
      guard let word = UTType("org.openxmlformats.wordprocessingml.document") else {
        result(FlutterError(code: "journal_word_type_unavailable", message: "Could not open the Word and PDF picker.", details: nil))
        return
      }
      choosingWordOriginal = call.method != "openWordOrPdf"
      let ext = (call.arguments as? [String: Any])?["extension"] as? String
      let types: [UTType]
      if call.method == "chooseWordOriginal" || ext == "docx" {
        types = [word]
      } else if ext == "pdf" {
        types = [.pdf]
      } else if ext == "html" || ext == "htm" {
        types = [.html]
      } else if ext == "rtf" {
        types = [.rtf]
      } else if ext == "txt" {
        types = [.plainText]
      } else {
        types = [word, .pdf, .html, .rtf, .plainText]
      }
      let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
      present(picker, from: presenter, result: result)
    case "replaceOriginalDocument":
      replaceOriginalDocument(call.arguments, result: result)
    case "saveBackupArchive":
      guard let file = validatedBackupExportSource(call.arguments) else {
        result(FlutterError(code: "backup_invalid_export", message: "Could not prepare the backup ZIP.", details: nil))
        return
      }
      backupExportSource = file
      let picker = UIDocumentPickerViewController(url: file, in: .moveToService)
      present(picker, from: presenter, result: result, useJournalLocation: false)
    case "save", "saveDocument":
      guard let args = call.arguments as? [String: Any],
            let name = args["name"] as? String,
            let bytes = args["bytes"] as? FlutterStandardTypedData,
            !name.isEmpty, name == (name as NSString).lastPathComponent,
            name != ".", name != ".." else {
        result(FlutterError(code: "journal_invalid_export", message: "Could not prepare the document copy.", details: nil))
        return
      }
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
      let file = directory.appendingPathComponent(name)
      do {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        try bytes.data.write(to: file, options: .atomic)
      } catch {
        try? FileManager.default.removeItem(at: directory)
        result(FlutterError(code: "journal_export_failed", message: "Could not prepare the document copy.", details: nil))
        return
      }
      exportFile = file
      exportDocumentBytes = call.method == "saveDocument" ? bytes.data : nil
      // Only the explicitly chosen Create action uses a staged transfer.
      // Replacing a file uses an open-in-place picker and a coordinated write.
      let picker: UIDocumentPickerViewController
      if call.method == "saveDocument" {
        // Explicit move mode also supports older third-party provider extensions.
        picker = UIDocumentPickerViewController(url: file, in: .moveToService)
      } else {
        picker = UIDocumentPickerViewController(forExporting: [file], asCopy: false)
      }
      present(picker, from: presenter, result: result)
    case "preview":
      guard let path = call.arguments as? String else {
        result(FlutterError(code: "journal_invalid_file", message: "Could not read the selected file.", details: nil))
        return
      }
      let file = URL(fileURLWithPath: path)
      guard QLPreviewController.canPreview(file as NSURL) else {
        result(FlutterError(code: "journal_preview_unavailable", message: "iOS cannot preview this file type.", details: nil))
        return
      }
      previewURL = file
      let preview = QLPreviewController()
      preview.dataSource = self
      presenter.present(preview, animated: true) { result(nil) }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func validatedBackupExportSource(_ argument: Any?) -> URL? {
    guard let path = argument as? String, path.hasPrefix("/") else { return nil }
    let manager = FileManager.default
    let privateRoots = [manager.temporaryDirectory] +
      manager.urls(for: .cachesDirectory, in: .userDomainMask)
    let file = URL(fileURLWithPath: path).resolvingSymlinksInPath()
    let directory = file.deletingLastPathComponent()
    let parent = directory.deletingLastPathComponent().path
    guard privateRoots.contains(where: { $0.resolvingSymlinksInPath().path == parent }),
          directory.lastPathComponent.hasPrefix("studybible_backup_export_"),
          file.lastPathComponent.hasPrefix("BiblicalHeritage_Backup_"),
          file.pathExtension == "zip",
          let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
          values.isRegularFile == true, (values.fileSize ?? 0) > 0 else {
      return nil
    }
    return file
  }

  private func present(_ picker: UIDocumentPickerViewController, from presenter: UIViewController,
                       result: @escaping FlutterResult, useJournalLocation: Bool = true) {
    pickerResult = result
    activePicker = picker
    if useJournalLocation { restoreOpeningLocation(for: picker) }
    picker.shouldShowFileExtensions = true
    picker.delegate = self
    picker.presentationController?.delegate = self
    presenter.present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard controller === activePicker else { return }
    activePicker = nil
    if let source = backupExportSource {
      guard let destination = urls.first, destination.isFileURL,
            !destination.resolvingSymlinksInPath().path.hasPrefix(
              source.deletingLastPathComponent().path + "/"
            ) else {
        finishPicker(FlutterError(
          code: "backup_export_failed", message: "Files did not return a backup destination.", details: nil
        ))
        return
      }
      // The picker provides a receipt even for destinations the app cannot read.
      finishPicker(destination.path)
      return
    }
    guard exportFile != nil else {
      guard let selection = urls.first else {
        finishPicker(nil)
        return
      }
      if choosingOpeningFolder {
        let scoped = selection.startAccessingSecurityScopedResource()
        defer { if scoped { selection.stopAccessingSecurityScopedResource() } }
        do {
          try rememberOpeningLocation(selection, isFolder: true)
          finishPicker(selection.lastPathComponent)
        } catch {
          finishPicker(FlutterError(code: "journal_folder_unavailable",
                                    message: "Files could not remember this folder. Try selecting it again.",
                                    details: nil))
        }
      } else {
        copyJournalImport(selection)
      }
      return
    }
    guard let destination = urls.first else {
      finishPicker(FlutterError(
        code: "journal_export_failed",
        message: "Files did not return a saved document. Your edits are still in Journal.",
        details: nil
      ))
      return
    }
    let scoped = destination.startAccessingSecurityScopedResource()
    defer { if scoped { destination.stopAccessingSecurityScopedResource() } }
    // Some providers return only a transfer URL. Preserve our previous browsing
    // location until an actual document has been opened and verified.
    if exportDocumentBytes == nil { try? rememberOpeningLocation(destination, isFolder: false) }
    // The delegate reports a completed Files operation. Providers can grant
    // export-only access, so attempting to read the copy back can falsely
    // report failure even after OneDrive has accepted and synced the file.
    if let bytes = exportDocumentBytes {
      // Keep the grant alive until UIDocument has opened and registered as a
      // file presenter. Some providers finish materializing the moved file
      // after the picker delegate returns.
      let retained = destination.startAccessingSecurityScopedResource()
      if retained { savedDocumentScope = destination }
      NSLog("Journal move receipt: mode=%ld scoped=%d", controller.documentPickerMode.rawValue, retained)
      let openMovedDocument = { [self] in
        finishMovedDocument(destination, expectedBytes: bytes)
      }
      if controller.isBeingDismissed, let transition = controller.transitionCoordinator,
         transition.animate(alongsideTransition: nil, completion: { _ in openMovedDocument() }) {
        return
      }
      if controller.presentingViewController != nil {
        controller.dismiss(animated: true, completion: openMovedDocument)
      } else {
        openMovedDocument()
      }
    } else {
      finishPicker(true)
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    guard controller === activePicker else { return }
    finishPicker(nil)
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    guard presentationController.presentedViewController === activePicker else { return }
    finishPicker(nil)
  }

  private func rememberOpeningLocation(_ url: URL, isFolder: Bool) throws {
    // Preserve the folder grant when the user opens another file in that folder.
    if !isFolder, let previous = openingLocation(), previous.isFolder,
       previous.url.standardizedFileURL.path == url.deletingLastPathComponent().standardizedFileURL.path {
      return
    }
    let bookmark = try url.bookmarkData(options: .minimalBookmark,
                                       includingResourceValuesForKeys: nil, relativeTo: nil)
    UserDefaults.standard.set(["bookmark": bookmark, "isFolder": isFolder], forKey: openingLocationKey)
  }

  private func openingLocation() -> (url: URL, isFolder: Bool)? {
    guard let location = UserDefaults.standard.dictionary(forKey: openingLocationKey),
          let bookmark = location["bookmark"] as? Data else { return nil }
    var stale = false
    guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI],
                            relativeTo: nil, bookmarkDataIsStale: &stale), !stale else { return nil }
    return (url, location["isFolder"] as? Bool == true)
  }

  private func restoreOpeningLocation(for picker: UIDocumentPickerViewController) {
    guard let location = openingLocation() else { return }
    if location.url.startAccessingSecurityScopedResource() {
      pickerLocationScope = location.url
    }
    picker.directoryURL = location.isFolder ? location.url : location.url.deletingLastPathComponent()
  }

  private func copyJournalImport(_ selection: URL) {
    let scoped = selection.startAccessingSecurityScopedResource()
    let originalOnly = choosingWordOriginal
    DispatchQueue.global(qos: .userInitiated).async {
      defer { if scoped { selection.stopAccessingSecurityScopedResource() } }
      let manager = FileManager.default
      let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
      let destination = directory.appendingPathComponent(selection.lastPathComponent)
      var coordinationError: NSError?
      var copied = false
      var original: [String: String]?
      NSFileCoordinator().coordinate(readingItemAt: selection, options: [], error: &coordinationError) { source in
        do {
          if (["docx", "html", "htm", "rtf", "txt"].contains(selection.pathExtension.lowercased()) ||
              (originalOnly && selection.pathExtension.lowercased() == "pdf")),
             let bytes = try? Self.readOriginalBytes(source) {
            original = Self.documentReference(selection, bytes: bytes)
          }
          if !originalOnly {
            try manager.createDirectory(at: directory, withIntermediateDirectories: false)
            try manager.copyItem(at: source, to: destination)
          }
          copied = !originalOnly || original != nil
        } catch {
          try? manager.removeItem(at: directory)
        }
      }
      guard copied, coordinationError == nil else {
        try? manager.removeItem(at: directory)
        DispatchQueue.main.async {
          self.finishPicker(FlutterError(code: "journal_open_failed",
                                         message: "Files could not open this document. Try selecting it again.",
                                         details: nil))
        }
        return
      }
      try? self.rememberOpeningLocation(selection, isFolder: false)
      DispatchQueue.main.async {
        if originalOnly {
          self.finishPicker(original)
        } else {
          if let oldCopy = self.importCopyDirectory { try? manager.removeItem(at: oldCopy) }
          self.importCopyDirectory = directory
          var payload: [String: Any] = ["path": destination.path]
          if let original = original { payload["original"] = original }
          self.finishPicker(payload)
        }
      }
    }
  }

  private static func readOriginalBytes(_ url: URL) throws -> Data {
    let limit = url.pathExtension.lowercased() == "pdf" ? maxPdfBytes : maxWordBytes
    let metadata = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard metadata.isRegularFile == true, (metadata.fileSize ?? 0) <= limit else {
      throw CocoaError(.fileReadUnknown)
    }
    let input = try FileHandle(forReadingFrom: url)
    defer { try? input.close() }
    let bytes = try input.read(upToCount: limit + 1) ?? Data()
    guard !bytes.isEmpty, bytes.count <= limit else { throw CocoaError(.fileReadUnknown) }
    return bytes
  }

  private static func wordFingerprint(_ bytes: Data) -> String {
    Data(SHA256.hash(data: bytes)).base64EncodedString()
  }

  private static func documentReference(_ url: URL, bytes: Data) -> [String: String]? {
    // iOS includes the picker grant implicitly; the macOS-only
    // .withSecurityScope option is unavailable here.
    let bookmarkOptions: [URL.BookmarkCreationOptions] = [[], .minimalBookmark]
    for options in bookmarkOptions {
      do {
        let bookmark = try url.bookmarkData(options: options,
          includingResourceValuesForKeys: nil, relativeTo: nil)
        return ["bookmark": bookmark.base64EncodedString(), "name": url.lastPathComponent,
          "fingerprint": wordFingerprint(bytes)]
      } catch {
        let error = error as NSError
        NSLog("Journal file bookmark failed: %@ %ld", error.domain, error.code)
      }
    }
    return nil
  }

  private func finishMovedDocument(_ destination: URL, expectedBytes: Data) {
    // The provider acknowledged the transfer. If it supplied no reusable
    // grant, return a receipt that lets Journal reconnect without uploading again.
    let receipt: [String: Any] = ["saved": true, "pending": [
      "name": exportFile?.lastPathComponent ?? destination.lastPathComponent,
      "fingerprint": Self.wordFingerprint(expectedBytes),
      "needsSelection": true
    ]]
    let temp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
    if destination.resolvingSymlinksInPath().path.hasPrefix(temp + "/") ||
       destination.pathExtension.lowercased() != exportFile?.pathExtension.lowercased() {
      finishPicker(receipt)
      return
    }
    let document = JournalManagedDocument(fileURL: destination)
    savedDocument = document
    document.open { [self] opened in
      NSLog("Journal moved document opened=%d bytesMatch=%d", opened, document.bytes == expectedBytes)
      guard opened else {
        NSLog("Journal moved document was not opened")
        savedDocument = nil
        finishPicker(receipt)
        return
      }
      var saved = receipt
      if opened, document.bytes == expectedBytes,
         let original = Self.documentReference(document.fileURL, bytes: document.bytes) {
        saved["original"] = original
        try? rememberOpeningLocation(document.fileURL, isFolder: false)
      }
      document.close { [self] _ in
        savedDocument = nil
        finishPicker(saved)
      }
    }
  }

  private func replaceOriginalDocument(_ arguments: Any?, result: @escaping FlutterResult) {
    let unavailable = FlutterError(
      code: "journal_original_unavailable",
      message: "Files could not update the original. Your edits are still in Journal. Use Save As or select the original again.",
      details: nil
    )
    guard let args = arguments as? [String: Any],
          let original = args["original"] as? [String: String],
          let encoded = original["bookmark"], let bookmark = Data(base64Encoded: encoded),
          let fingerprint = original["fingerprint"], let name = original["name"],
          let bytes = (args["bytes"] as? FlutterStandardTypedData)?.data,
          !bytes.isEmpty,
          bytes.count <= ((name as NSString).pathExtension.lowercased() == "pdf"
            ? Self.maxPdfBytes : Self.maxWordBytes) else {
      result(unavailable)
      return
    }
    pickerResult = result
    wordImportQueue.async {
      var stale = false
      guard let url = try? URL(resolvingBookmarkData: bookmark,
                               options: [.withoutUI, .withoutImplicitStartAccessing],
                               relativeTo: nil, bookmarkDataIsStale: &stale),
            ["docx", "pdf", "html", "htm", "rtf", "txt"].contains(url.pathExtension.lowercased()),
            url.lastPathComponent == name else {
        DispatchQueue.main.async { self.finishPicker(unavailable) }
        return
      }
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      var error: NSError?
      var updated: [String: String]?
      var conflict = false
      // Check and write in one coordinated access so a newer edit is not
      // silently overwritten. Use the same selected document, never a new file.
      NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &error) { target in
        do {
          let current = try Self.readOriginalBytes(target)
          guard Self.wordFingerprint(current) == fingerprint else {
            conflict = true
            return
          }
          // Resolve a refreshed bookmark before writing, if the provider can supply one.
          var next = Self.documentReference(url, bytes: bytes) ?? original
          next["fingerprint"] = Self.wordFingerprint(bytes)
          if current != bytes {
            try bytes.write(to: target, options: .atomic)
          }
          updated = next
        } catch {
          // The Journal draft remains available if the provider denies the update.
        }
      }
      let value: Any
      if let updated = updated, error == nil {
        value = updated
      } else if conflict {
        value = FlutterError(code: "journal_original_changed",
                             message: "The original changed since you opened or saved it. Open the latest file or save your edits as a separate copy.",
                             details: nil)
      } else {
        value = unavailable
      }
      DispatchQueue.main.async { self.finishPicker(value) }
    }
  }

  private func finishPicker(_ value: Any?) {
    let result = pickerResult
    pickerResult = nil
    activePicker = nil
    choosingOpeningFolder = false
    choosingWordOriginal = false
    backupExportSource = nil
    exportDocumentBytes = nil
    savedDocumentScope?.stopAccessingSecurityScopedResource()
    savedDocumentScope = nil
    pickerLocationScope?.stopAccessingSecurityScopedResource()
    pickerLocationScope = nil
    if let file = exportFile {
      exportFile = nil
      try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }
    result?(value)
  }

  func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
             options connectionOptions: UIScene.ConnectionOptions?) -> Bool {
    return openWordDocuments(connectionOptions?.urlContexts ?? [])
  }

  func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) -> Bool {
    return openWordDocuments(contexts)
  }

  private func openWordDocuments(_ contexts: Set<UIOpenURLContext>) -> Bool {
    let documents = contexts.filter {
      $0.url.isFileURL && ["docx", "html", "htm"].contains($0.url.pathExtension.lowercased())
    }
    for context in documents {
      let document = context.url
      let inPlace = context.options.openInPlace
      let scoped = document.startAccessingSecurityScopedResource()
      wordImportQueue.async {
        defer { if scoped { document.stopAccessingSecurityScopedResource() } }
        let event = self.readWordDocument(document, inPlace: inPlace)
        DispatchQueue.main.async {
          if let sink = self.wordImportSink {
            sink(event)
          } else {
            self.pendingWordImports.append(event)
          }
        }
      }
    }
    return !documents.isEmpty
  }

  private func readWordDocument(_ document: URL, inPlace: Bool) -> [String: Any] {
    // Keep this bound consistent with JournalWordFile.maxBytes in Dart.
    let maxBytes = 20 * 1024 * 1024
    var coordinationError: NSError?
    var event: [String: Any] = ["error": "Could not read the document. Try opening it again."]
    NSFileCoordinator().coordinate(readingItemAt: document, options: [], error: &coordinationError) { url in
      do {
        let metadata = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard metadata.isRegularFile == true else { return }
        if let size = metadata.fileSize, size > maxBytes {
          event = ["error": "This document is too large to open."]
          return
        }
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        let bytes = try input.read(upToCount: maxBytes + 1) ?? Data()
        if bytes.count > maxBytes {
          event = ["error": "This document is too large to open."]
        } else if !bytes.isEmpty {
          event = ["title": document.deletingPathExtension().lastPathComponent,
                   "extension": document.pathExtension.lowercased(),
                   "bytes": FlutterStandardTypedData(bytes: bytes)]
          if inPlace, let original = Self.documentReference(document, bytes: bytes) {
            event["original"] = original
          }
        }
      } catch {
        // Keep the read error above if the provider cannot supply the file.
      }
    }
    return event
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    wordImportSink = events
    let queued = pendingWordImports
    pendingWordImports.removeAll()
    for event in queued { events(event) }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    wordImportSink = nil
    return nil
  }

  func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
    return previewURL == nil ? 0 : 1
  }

  func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
    return (previewURL ?? FileManager.default.temporaryDirectory) as NSURL
  }
}

// Kept in the registered source file so no Xcode project-file mutation is needed.
final class NarrationThermalBridge: NSObject, FlutterStreamHandler {
  private var sink: FlutterEventSink?
  private var observer: NSObjectProtocol?
  init(registrar: FlutterPluginRegistrar) {
    super.init()
    FlutterMethodChannel(name: "studybible/narration_thermal", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { [weak self] call, result in
        if call.method == "snapshot" { result(self?.snapshot()) }
        else { result(FlutterMethodNotImplemented) }
      }
    FlutterEventChannel(name: "studybible/narration_thermal_events", binaryMessenger: registrar.messenger())
      .setStreamHandler(self)
  }
  private func snapshot() -> [String: Any] {
    let state = ProcessInfo.processInfo.thermalState
    let level: Int
    switch state {
    case .nominal: level = 0
    case .fair: level = 1
    case .serious, .critical: level = 2
    @unknown default: return [:]
    }
    return ["level": level, "status": state.rawValue]
  }
  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    events(snapshot())
    observer = NotificationCenter.default.addObserver(
      forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      guard let self = self else { return }
      self.sink?(self.snapshot())
    }
    return nil
  }
  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    if let observer = observer { NotificationCenter.default.removeObserver(observer) }
    observer = nil
    sink = nil
    return nil
  }
  deinit { if let observer = observer { NotificationCenter.default.removeObserver(observer) } }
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

  // WatchConnectivity may wake the phone before Dart has initialized.
  // Resolve verified ownership and schedule trial expiry for that path too.
  func startAccessChecks() {
    enabled = true
    Task { [weak self] in
      guard let self else { return }
      if (try? await self.snapshot()) == nil { self.accessChanged?(false) }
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

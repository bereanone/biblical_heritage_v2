import Cocoa
import FlutterMacOS
import PDFKit
import UniformTypeIdentifiers

/// Reviews the rendered pages and returns either a PDF copy or cited text.
final class JournalPDFReview: NSViewController, PDFDocumentDelegate, NSWindowDelegate {
  private let document: PDFDocument
  private let originalBytes: Data?
  private let sourceURL: URL?
  private let documentTitle: String
  private let insertEnabled: Bool
  private let saveName: String
  private let saveDirectory: URL?
  private let onSave: (URL) -> Void
  private let response: FlutterResult
  private let viewer = PDFView()
  private let thumbnails = PDFThumbnailView()
  private let sidebarButton = NSButton()
  private let pageButton = NSButton()
  private let previousButton = NSButton()
  private let nextButton = NSButton()
  private let zoomLabel = NSTextField(labelWithString: "")
  private let fitControl = NSSegmentedControl(labels: ["Fit Page", "Fit Width"], trackingMode: .selectOne, target: nil, action: nil)
  private let search = NSSearchField()
  private let matchLabel = NSTextField(labelWithString: "")
  private let markupButton = NSButton()
  private let selectionHint = NSTextField(labelWithString: "Select text for markup")
  private let copyButton = NSButton()
  private let insertButton = NSButton()
  private let undoButton = NSButton()
  private var matches: [PDFSelection] = []
  private var matchIndex = 0
  private var markupUndo: [() -> Void] = []
  private var clickMonitor: Any?
  private let markupColors: [(String, NSColor)] = [
    ("Yellow", .systemYellow), ("Green", .systemGreen), ("Blue", .systemBlue), ("Pink", .systemPink),
  ]
  private var highlightColor = NSColor.systemYellow
  private var reviewWindow: NSWindow?
  private weak var sourceWindow: NSWindow?
  private var fromJournal = false
  private var isFitting = false

  init?(
    bytes: Data?, url: URL?, title: String, allowInsert: Bool,
    saveName: String, saveDirectory: URL?, onSave: @escaping (URL) -> Void = { _ in },
    result: @escaping FlutterResult
  ) {
    guard let document = bytes.flatMap(PDFDocument.init(data:)) ?? url.flatMap(PDFDocument.init(url:)),
          !document.isLocked, document.pageCount > 0 else {
      return nil
    }
    self.document = document
    originalBytes = bytes
    sourceURL = url
    documentTitle = title
    insertEnabled = allowInsert
    self.saveName = saveName
    self.saveDirectory = saveDirectory
    self.onSave = onSave
    response = result
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { return nil }

  func present(from source: NSWindow?, dark: Bool, fromJournal: Bool = false) {
    let available = source?.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1024, height: 768)
    let width = min(1020, available.width - 24)
    let height = min(840, available.height - 64)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: width, height: height),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
    )
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.title = documentTitle
    sourceWindow = source
    self.fromJournal = fromJournal
    window.contentViewController = self
    window.contentMinSize = NSSize(width: min(620, width), height: min(420, height))
    window.setContentSize(NSSize(width: width, height: height))
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.setFrameOrigin(NSPoint(x: available.midX - window.frame.width / 2, y: available.midY - window.frame.height / 2))
    reviewWindow = window
    clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
      self?.openPageMenu(for: event) == true ? nil : event
    }
    window.makeKeyAndOrderFront(nil)
    view.layoutSubtreeIfNeeded()
    applyFit()
    window.makeFirstResponder(viewer)
    if let firstPage = document.page(at: 0) {
      viewer.go(to: firstPage.bounds(for: viewer.displayBox), on: firstPage)
    }
  }

  func bringToFront() { reviewWindow?.makeKeyAndOrderFront(nil) }

  func windowWillClose(_ notification: Notification) {
    reviewWindow = nil
    if sourceWindow?.isVisible == true { sourceWindow?.makeKeyAndOrderFront(nil) }
    finish(nil)
  }

  override func cancelOperation(_ sender: Any?) { closePDF() }

  @objc private func closePDF() { reviewWindow?.performClose(nil) }

  @objc private func showSourceWindow() { sourceWindow?.makeKeyAndOrderFront(nil) }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    guard !markupUndo.isEmpty else { return true }
    guard sender.attachedSheet == nil else { return false }
    let alert = NSAlert()
    alert.messageText = "Save your PDF markup?"
    alert.informativeText = "Save a copy to keep the changes you made in this review."
    alert.addButton(withTitle: "Save a Copy…")
    alert.addButton(withTitle: "Cancel")
    alert.addButton(withTitle: "Discard Changes")
    alert.beginSheetModal(for: sender) { [weak self] result in
      if result == .alertFirstButtonReturn { self?.saveCopy() }
      if result == .alertThirdButtonReturn { self?.finish(nil) }
    }
    return false
  }

  override func loadView() {
    let chrome = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 900, height: 680))
    chrome.material = .windowBackground
    chrome.blendingMode = .withinWindow
    chrome.state = .active
    view = chrome

    configureIcon(sidebarButton, "sidebar.left", "Show or hide page thumbnails", #selector(toggleThumbnails))
    sidebarButton.setButtonType(.pushOnPushOff)
    sidebarButton.state = .on
    configureIcon(previousButton, "chevron.left", "Previous Page", #selector(previousPage))
    configureIcon(nextButton, "chevron.right", "Next Page", #selector(nextPage))
    let zoomOut = iconButton("minus", "Zoom Out", #selector(decreaseZoom))
    let zoomIn = iconButton("plus", "Zoom In", #selector(increaseZoom))
    configure(pageButton, "", #selector(goToPage))
    pageButton.toolTip = "Go to Page"
    let numberFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
    pageButton.font = numberFont
    zoomLabel.font = numberFont
    zoomLabel.alignment = .center
    zoomLabel.widthAnchor.constraint(equalToConstant: 46).isActive = true
    fitControl.target = self
    fitControl.action = #selector(changeFit)
    fitControl.selectedSegment = 0
    let navigation = row([sidebarButton, previousButton, nextButton, pageButton, NSView(), zoomOut, zoomLabel, zoomIn, fitControl])

    search.placeholderString = "Search this PDF"
    search.sendsSearchStringImmediately = false
    search.target = self
    search.action = #selector(findText)
    search.widthAnchor.constraint(greaterThanOrEqualToConstant: 150).isActive = true
    search.widthAnchor.constraint(lessThanOrEqualToConstant: 320).isActive = true
    let searchWidth = search.widthAnchor.constraint(equalToConstant: 240)
    searchWidth.priority = .defaultHigh
    searchWidth.isActive = true
    search.setAccessibilityLabel("Search this PDF")
    matchLabel.textColor = .secondaryLabelColor
    let priorMatch = iconButton("chevron.up", "Previous Match", #selector(previousMatch))
    let nextMatch = iconButton("chevron.down", "Next Match", #selector(nextSearchMatch))
    let close = NSButton()
    configure(close, "Close PDF", #selector(closePDF))
    close.toolTip = "Return to the app"
    configure(markupButton, "Markup ▾", #selector(openMarkupMenu))
    markupButton.toolTip = "Show PDF text actions"
    selectionHint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    selectionHint.textColor = .secondaryLabelColor
    selectionHint.lineBreakMode = .byTruncatingTail
    selectionHint.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let searchRow = row([close, search, priorMatch, nextMatch, matchLabel, NSView(), selectionHint, markupButton])

    configure(copyButton, "Copy with Page", #selector(copySelection))
    configure(insertButton, "Add to Journal", #selector(insertSelection))
    configure(undoButton, "Undo Markup", #selector(undoMarkup))
    let save = NSButton()
    configure(save, "Save a Copy…", #selector(saveCopy))
    var tools: [NSView] = [undoButton, copyButton]
    if insertEnabled { tools.append(insertButton) }
    tools.append(NSView())
    if sourceWindow != nil {
      let showSource = NSButton()
      configure(showSource, fromJournal ? "Show Journal" : "Show Main Window", #selector(showSourceWindow))
      showSource.toolTip = "Bring the editor forward and keep this PDF open"
      tools.append(showSource)
    }
    tools.append(save)

    viewer.document = document
    viewer.displayMode = .singlePage
    viewer.minScaleFactor = 0.05
    viewer.maxScaleFactor = 12
    viewer.postsFrameChangedNotifications = true
    viewer.displaysPageBreaks = true
    viewer.pageBreakMargins = NSEdgeInsets(top: 10, left: 14, bottom: 10, right: 14)
    viewer.backgroundColor = NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.86, alpha: 1)
    }
    thumbnails.pdfView = viewer
    thumbnails.thumbnailSize = NSSize(width: 90, height: 112)
    thumbnails.backgroundColor = .controlBackgroundColor
    thumbnails.allowsDragging = false
    thumbnails.allowsMultipleSelection = false
    let pages = row([thumbnails, viewer])
    pages.alignment = .height
    pages.spacing = 0
    let sidebarWidth = thumbnails.widthAnchor.constraint(equalToConstant: 116)
    sidebarWidth.priority = .defaultHigh
    sidebarWidth.isActive = true

    let top = NSStackView(views: [navigation, searchRow])
    top.orientation = .vertical
    top.alignment = .width
    top.spacing = 6
    top.edgeInsets = NSEdgeInsets(top: 9, left: 12, bottom: 9, right: 12)
    let actions = row(tools)
    actions.edgeInsets = NSEdgeInsets(top: 7, left: 12, bottom: 7, right: 12)
    let stack = NSStackView(views: [top, separator(), pages, separator(), actions])
    stack.orientation = .vertical
    stack.alignment = .width
    stack.spacing = 0
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    for bar in [top, actions] { bar.setContentHuggingPriority(.required, for: .vertical) }
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      stack.topAnchor.constraint(equalTo: view.topAnchor),
      stack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
    document.delegate = self
    NotificationCenter.default.addObserver(
      self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: viewer
    )
    NotificationCenter.default.addObserver(
      self, selector: #selector(selectionChanged), name: .PDFViewSelectionChanged, object: viewer
    )
    NotificationCenter.default.addObserver(
      self, selector: #selector(scaleChanged), name: .PDFViewScaleChanged, object: viewer
    )
    NotificationCenter.default.addObserver(
      self, selector: #selector(applyFit), name: NSView.frameDidChangeNotification, object: viewer
    )
    NotificationCenter.default.addObserver(
      self, selector: #selector(searchFinished), name: .PDFDocumentDidEndFind, object: document
    )
    pageChanged()
    selectionChanged()
    scaleChanged()
  }

  private func separator() -> NSBox {
    let line = NSBox()
    line.boxType = .separator
    return line
  }

  private func row(_ views: [NSView]) -> NSStackView {
    let stack = NSStackView(views: views)
    stack.orientation = .horizontal
    stack.alignment = .centerY
    stack.spacing = 8
    return stack
  }

  private func configure(_ button: NSButton, _ title: String, _ action: Selector) {
    button.title = title
    button.bezelStyle = .rounded
    button.target = self
    button.action = action
  }

  private func configureIcon(_ button: NSButton, _ symbol: String, _ label: String, _ action: Selector) {
    configure(button, "", action)
    button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    button.imagePosition = .imageOnly
    button.toolTip = label
    button.setAccessibilityLabel(label)
  }

  private func iconButton(_ symbol: String, _ label: String, _ action: Selector) -> NSButton {
    let button = NSButton()
    configureIcon(button, symbol, label, action)
    return button
  }

  @objc private func pageChanged() {
    let index = viewer.currentPage.map { document.index(for: $0) + 1 } ?? 1
    pageButton.title = "Page \(index) of \(document.pageCount)"
    pageButton.setAccessibilityLabel("Go to Page, \(pageButton.title)")
    previousButton.isEnabled = viewer.canGoToPreviousPage
    nextButton.isEnabled = viewer.canGoToNextPage
    applyFit()
  }

  @objc private func goToPage() {
    guard let reviewWindow, reviewWindow.attachedSheet == nil else { return }
    let alert = NSAlert()
    alert.messageText = "Go to Page"
    alert.informativeText = "Enter a page number from 1 to \(document.pageCount)."
    let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 100, height: 24))
    input.integerValue = viewer.currentPage.map { document.index(for: $0) + 1 } ?? 1
    input.setAccessibilityLabel("Page number")
    alert.accessoryView = input
    alert.addButton(withTitle: "Go")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = input
    alert.beginSheetModal(for: reviewWindow) { [weak self] result in
      guard let self, result == .alertFirstButtonReturn else { return }
      let value = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
      guard let number = Int(value), (1...document.pageCount).contains(number),
            let page = document.page(at: number - 1) else {
        showReviewMessage("Enter a page number from 1 to \(document.pageCount).")
        return
      }
      viewer.go(to: page)
    }
  }

  @objc private func selectionChanged() {
    let hasText = !(viewer.currentSelection?.string ?? "").isEmpty
    copyButton.isEnabled = hasText && document.allowsCopying
    insertButton.isEnabled = copyButton.isEnabled
    markupButton.isEnabled = document.allowsCommenting || document.allowsCopying
    selectionHint.isHidden = hasText || !markupButton.isEnabled
    undoButton.isEnabled = !markupUndo.isEmpty
  }

  @objc private func toggleThumbnails() { thumbnails.isHidden = sidebarButton.state != .on }

  @objc private func previousPage() { viewer.goToPreviousPage(nil) }
  @objc private func nextPage() { viewer.goToNextPage(nil) }

  @objc private func changeFit() {
    let page = viewer.currentPage
    let wholePage = fitControl.selectedSegment == 0
    viewer.displayMode = wholePage ? .singlePage : .singlePageContinuous
    if let page { viewer.go(to: page) }
    applyFit()
    if let page, wholePage {
      viewer.go(to: page.bounds(for: viewer.displayBox), on: page)
    }
  }

  @objc private func applyFit() {
    guard fitControl.selectedSegment >= 0, !isFitting, viewer.bounds.width > 40, viewer.bounds.height > 40,
          let page = viewer.currentPage ?? document.page(at: 0) else { return }
    let bounds = page.bounds(for: viewer.displayBox)
    let turned = page.rotation % 180 != 0
    let width = turned ? bounds.height : bounds.width
    let height = turned ? bounds.width : bounds.height
    guard width > 0, height > 0 else { return }
    // Leave room for the page shadow, spacing, and a non-overlay scrollbar.
    let margins = viewer.pageBreakMargins
    let widthScale = (viewer.bounds.width - margins.left - margins.right - 14) / width
    let heightScale = (viewer.bounds.height - margins.top - margins.bottom) / height
    let scale = fitControl.selectedSegment == 0 ? min(widthScale, heightScale) : widthScale
    let fitted = min(viewer.maxScaleFactor, max(viewer.minScaleFactor, scale))
    guard abs(viewer.scaleFactor - fitted) > 0.002 else { return }
    isFitting = true
    viewer.scaleFactor = fitted
    isFitting = false
  }

  @objc private func scaleChanged() {
    zoomLabel.stringValue = "\(Int((viewer.scaleFactor * 100).rounded()))%"
  }

  @objc private func decreaseZoom() {
    fitControl.selectedSegment = -1
    viewer.zoomOut(nil)
  }

  @objc private func increaseZoom() {
    fitControl.selectedSegment = -1
    viewer.zoomIn(nil)
  }

  @objc private func findText() {
    document.cancelFindString()
    matches.removeAll()
    viewer.highlightedSelections = nil
    matchIndex = 0
    let term = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    if term.isEmpty {
      matchLabel.stringValue = ""
      return
    }
    matchLabel.stringValue = "Searching…"
    document.beginFindString(term, withOptions: [.caseInsensitive, .diacriticInsensitive])
  }

  func didMatchString(_ instance: PDFSelection) {
    matches.append(instance)
  }

  @objc private func searchFinished() {
    guard !search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    showMatch()
  }

  @objc private func previousMatch() {
    guard !matches.isEmpty else { return }
    matchIndex = (matchIndex + matches.count - 1) % matches.count
    showMatch()
  }

  @objc private func nextSearchMatch() {
    guard !matches.isEmpty else { return }
    matchIndex = (matchIndex + 1) % matches.count
    showMatch()
  }

  private func showMatch() {
    guard matches.indices.contains(matchIndex) else {
      matchLabel.stringValue = "No matches"
      return
    }
    let match = matches[matchIndex]
    match.color = .systemOrange.withAlphaComponent(0.6)
    viewer.highlightedSelections = [match]
    viewer.go(to: match)
    matchLabel.stringValue = "\(matchIndex + 1) of \(matches.count) matches"
  }

  private func citedText() -> String? {
    guard document.allowsCopying, let selection = viewer.currentSelection,
          let text = selection.string?.trimmingCharacters(in: .whitespacesAndNewlines),
          !text.isEmpty else { return nil }
    let pages = selection.pages.map { document.index(for: $0) + 1 }.sorted()
    guard let start = pages.first, let end = pages.last else { return nil }
    let citation = start == end ? "p. \(start)" : "pp. \(start)–\(end)"
    return "\(text)\n— \(documentTitle), \(citation)"
  }

  private func openPageMenu(for event: NSEvent) -> Bool {
    guard let reviewWindow, event.window === reviewWindow, reviewWindow.attachedSheet == nil,
          event.type == .rightMouseDown || event.clickCount == 1,
          event.modifierFlags.intersection([.shift, .option, .command]).isEmpty else { return false }
    let location = viewer.convert(event.locationInWindow, from: nil)
    guard let menu = pageMenu(at: location) else { return false }
    DispatchQueue.main.async { [weak self] in
      guard let self, viewer.window === reviewWindow, !didFinish else { return }
      menu.popUp(positioning: nil, at: location, in: viewer)
    }
    return true
  }

  private func pageMenu(at location: NSPoint) -> NSMenu? {
    guard viewer.bounds.contains(location), let page = viewer.page(for: location, nearest: false) else { return nil }
    let point = viewer.convert(location, to: page)
    let selected = viewer.currentSelection?.selectionsByLine().contains { line in
      line.pages.contains(page) && line.bounds(for: page).insetBy(dx: -1, dy: -1).contains(point)
    } ?? false
    if selected && markupButton.isEnabled {
      return selectionMenu()
    }
    if document.allowsCommenting, let annotation = page.annotations.reversed().first(where: {
      isEditableMarkup($0) && annotationContains($0, point: point)
    }) {
      return annotationMenu(annotation)
    }
    return nil
  }

  @objc private func openMarkupMenu() {
    selectionMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: markupButton)
  }

  private func menuItem(_ title: String, _ action: Selector?, object: Any? = nil) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
    item.target = self
    item.representedObject = object
    return item
  }

  private func selectionMenu() -> NSMenu {
    let menu = NSMenu()
    if (viewer.currentSelection?.string ?? "").isEmpty {
      menu.addItem(menuItem("Select text to use markup and copy", nil))
      if (viewer.currentPage?.numberOfCharacters ?? 0) > 0 {
        menu.addItem(menuItem("Select Page Text", #selector(selectPageText)))
      }
      return menu
    }
    if document.allowsCommenting {
      menu.addItem(menuItem("Highlight", #selector(highlightSelection)))
      menu.addItem(colorMenuItem("Highlight Color", action: #selector(highlightWithColor), object: nil))
      menu.addItem(menuItem("Underline", #selector(underlineSelection)))
      menu.addItem(menuItem("Strikethrough", #selector(strikeOutSelection)))
      menu.addItem(menuItem("Add Note…", #selector(addNote)))
    }
    if document.allowsCopying {
      if menu.numberOfItems > 0 { menu.addItem(.separator()) }
      menu.addItem(menuItem("Copy Text", #selector(copyPlainSelection)))
      menu.addItem(menuItem("Copy with Page", #selector(copySelection)))
      if insertEnabled { menu.addItem(menuItem("Add to Journal", #selector(insertSelection))) }
      menu.addItem(menuItem("Send to #tag…", #selector(sendSelectionToTag)))
    }
    return menu
  }

  @objc private func selectPageText() {
    guard let page = viewer.currentPage, page.numberOfCharacters > 0 else { return }
    let range = NSRange(location: 0, length: page.numberOfCharacters)
    viewer.setCurrentSelection(page.selection(for: range), animate: false)
  }

  private func annotationMenu(_ annotation: PDFAnnotation) -> NSMenu {
    let menu = NSMenu()
    if annotationType(annotation) == .text {
      menu.addItem(menuItem("Edit Note…", #selector(editNote), object: annotation))
    } else {
      menu.addItem(colorMenuItem("Change Color", action: #selector(recolorMarkup), object: annotation))
    }
    menu.addItem(menuItem("Remove Markup", #selector(removeMarkup), object: annotation))
    return menu
  }

  private func colorMenuItem(_ title: String, action: Selector, object: PDFAnnotation?) -> NSMenuItem {
    let item = menuItem(title, nil)
    let submenu = NSMenu()
    for (index, (name, color)) in markupColors.enumerated() {
      let swatch = menuItem(name, action, object: object)
      swatch.tag = index
      swatch.image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
        color.setFill()
        NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
        return true
      }
      submenu.addItem(swatch)
    }
    item.submenu = submenu
    return item
  }

  private func isEditableMarkup(_ annotation: PDFAnnotation) -> Bool {
    guard let type = annotationType(annotation) else { return false }
    return [PDFAnnotationSubtype.highlight, .underline, .strikeOut, .text].contains(type)
  }

  private func annotationType(_ annotation: PDFAnnotation) -> PDFAnnotationSubtype? {
    guard let type = annotation.type else { return nil }
    return PDFAnnotationSubtype(rawValue: type.hasPrefix("/") ? type : "/" + type)
  }

  private func annotationContains(_ annotation: PDFAnnotation, point: NSPoint) -> Bool {
    guard annotation.bounds.contains(point) else { return false }
    guard let points = annotation.quadrilateralPoints, points.count >= 4 else { return true }
    let relative = NSPoint(x: point.x - annotation.bounds.minX, y: point.y - annotation.bounds.minY)
    for start in stride(from: 0, to: points.count - 3, by: 4) {
      let quad = NSBezierPath()
      quad.move(to: points[start].pointValue)
      for offset in [1, 3, 2] { quad.line(to: points[start + offset].pointValue) }
      quad.close()
      if quad.contains(relative) { return true }
    }
    return false
  }

  @objc private func highlightSelection() { markSelection(.highlight, color: highlightColor) }
  @objc private func underlineSelection() { markSelection(.underline, color: .systemBlue) }
  @objc private func strikeOutSelection() { markSelection(.strikeOut, color: .systemRed) }

  @objc private func highlightWithColor(_ item: NSMenuItem) {
    highlightColor = markupColors[item.tag].1
    highlightSelection()
  }

  private func markSelection(_ type: PDFAnnotationSubtype, color: NSColor) {
    guard document.allowsCommenting, let selection = viewer.currentSelection else { return }
    let lines = selection.selectionsByLine()
    let marks = selection.pages.compactMap { page -> (PDFPage, PDFAnnotation)? in
      let boxes = lines.filter { $0.pages.contains(page) }.map { $0.bounds(for: page) }.filter { !$0.isEmpty }
      let bounds = boxes.reduce(NSRect.null) { $0.union($1) }
      guard !bounds.isEmpty else { return nil }
      let mark = PDFAnnotation(bounds: bounds, forType: type, withProperties: nil)
      mark.color = type == .highlight ? color.withAlphaComponent(0.45) : color
      mark.quadrilateralPoints = boxes.flatMap { box in
        let left = box.minX - bounds.minX, right = box.maxX - bounds.minX
        let top = box.maxY - bounds.minY, bottom = box.minY - bounds.minY
        return [NSPoint(x: left, y: top), NSPoint(x: right, y: top),
                NSPoint(x: left, y: bottom), NSPoint(x: right, y: bottom)].map(NSValue.init(point:))
      }
      return (page, mark)
    }
    addMarkup(marks)
  }

  private func addMarkup(_ marks: [(PDFPage, PDFAnnotation)]) {
    guard !marks.isEmpty else { return }
    for (page, mark) in marks { page.addAnnotation(mark) }
    markupUndo.append { for (page, mark) in marks { page.removeAnnotation(mark) } }
    viewer.clearSelection()
    selectionChanged()
  }

  @objc private func recolorMarkup(_ item: NSMenuItem) {
    guard let annotation = item.representedObject as? PDFAnnotation, let page = annotation.page else { return }
    let previous = annotation.color
    let color = markupColors[item.tag].1
    annotation.color = annotationType(annotation) == .highlight ? color.withAlphaComponent(0.45) : color
    viewer.annotationsChanged(on: page)
    markupUndo.append { [weak self] in annotation.color = previous; self?.viewer.annotationsChanged(on: page) }
    selectionChanged()
  }

  @objc private func removeMarkup(_ item: NSMenuItem) {
    guard let mark = item.representedObject as? PDFAnnotation, let page = mark.page else { return }
    page.removeAnnotation(mark)
    markupUndo.append { page.addAnnotation(mark) }
    selectionChanged()
  }

  @objc private func addNote() {
    guard let selection = viewer.currentSelection, let firstLine = selection.selectionsByLine().first,
          let page = firstLine.pages.first else { return }
    let line = firstLine.bounds(for: page)
    let box = page.bounds(for: viewer.displayBox)
    let bounds = NSRect(x: min(line.maxX + 4, box.maxX - 18), y: min(line.midY, box.maxY - 18), width: 18, height: 18)
    let note = PDFAnnotation(bounds: bounds, forType: .text, withProperties: nil)
    note.iconType = .note
    note.color = .systemYellow
    promptForNote(note, addingTo: page)
  }

  @objc private func editNote(_ item: NSMenuItem) {
    guard let note = item.representedObject as? PDFAnnotation else { return }
    promptForNote(note, addingTo: nil)
  }

  private func promptForNote(_ note: PDFAnnotation, addingTo newPage: PDFPage?) {
    guard let reviewWindow, reviewWindow.attachedSheet == nil else { return }
    let alert = NSAlert()
    alert.messageText = newPage == nil ? "Edit PDF Note" : "Add PDF Note"
    let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 60))
    input.cell?.wraps = true
    input.stringValue = note.contents ?? ""
    input.setAccessibilityLabel("PDF note text")
    alert.accessoryView = input
    alert.addButton(withTitle: "Save Note")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = input
    alert.beginSheetModal(for: reviewWindow) { [weak self] result in
      let value = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
      guard let self, result == .alertFirstButtonReturn, !value.isEmpty else { return }
      let previous = note.contents
      note.contents = value
      if let newPage {
        addMarkup([(newPage, note)])
      } else if let page = note.page {
        viewer.annotationsChanged(on: page)
        markupUndo.append { [weak self] in note.contents = previous; self?.viewer.annotationsChanged(on: page) }
        selectionChanged()
      }
    }
  }

  @objc private func undoMarkup() {
    markupUndo.popLast()?()
    selectionChanged()
  }

  @objc private func copyPlainSelection() {
    guard document.allowsCopying, let text = viewer.currentSelection?.string, !text.isEmpty else { return }
    copyText(text)
  }

  @objc private func copySelection() {
    guard let quoted = citedText() else { return }
    copyText(quoted)
  }

  private func copyText(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
  }

  @objc private func insertSelection() {
    guard let quoted = citedText() else { return }
    finish(["quote": quoted])
  }

  /// Closes the viewer and hands the cited selection to the app, which asks
  /// which #tag list to add it to.
  @objc private func sendSelectionToTag() {
    guard let quoted = citedText() else { return }
    finish(["tagQuote": quoted])
  }

  @objc private func saveCopy() {
    guard let reviewWindow, reviewWindow.attachedSheet == nil else { return }
    let panel = NSSavePanel()
    panel.title = "Save a PDF copy"
    panel.nameFieldStringValue = saveName
    panel.directoryURL = saveDirectory
    panel.allowedContentTypes = [.pdf]
    panel.canCreateDirectories = true
    panel.beginSheetModal(for: reviewWindow) { [weak self] result in
      if result == .OK, let destination = panel.url { self?.writeCopy(to: destination) }
    }
  }

  private func writeCopy(to destination: URL) {
    if let sourceURL,
       sourceURL.resolvingSymlinksInPath().standardizedFileURL ==
       destination.resolvingSymlinksInPath().standardizedFileURL {
      showReviewMessage("Choose a different name for the PDF copy.")
      return
    }
    let bytes = markupUndo.isEmpty
      ? originalBytes ?? sourceURL.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
      : document.dataRepresentation()
    do {
      guard let bytes else {
        showReviewMessage("Could not prepare the PDF copy.")
        return
      }
      try bytes.write(to: destination, options: .atomic)
      onSave(destination)
      finish(["saved": true, "filePath": destination.path])
    } catch {
      showReviewMessage(error.localizedDescription)
    }
  }

  private func showReviewMessage(_ message: String) {
    let alert = NSAlert()
    alert.messageText = message
    if let reviewWindow { alert.beginSheetModal(for: reviewWindow) }
  }

  private var didFinish = false

  private func finish(_ value: Any?) {
    guard !didFinish else { return }
    didFinish = true
    if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
    clickMonitor = nil
    document.cancelFindString()
    reviewWindow?.close()
    response(value)
  }
}

/// Stores references to PDFs the user has opened or saved within the app.
enum JournalPDFTextImport {
  struct Failure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
  }

  static func pages(at url: URL) throws -> [[[String: Any]]] {
    guard let document = PDFDocument(url: url) else {
      throw Failure(message: "Could not open this PDF.")
    }
    if document.isLocked {
      throw Failure(message: "Unlock this PDF before opening it in Journal.")
    }
    guard document.allowsCopying else {
      throw Failure(message: "This PDF restricts copying text.")
    }
    var size = 0
    return try (0..<document.pageCount).map { index in
      guard let page = document.page(at: index), let text = page.string else { return [] }
      size += text.utf8.count
      if size > 10 * 1024 * 1024 {
        throw Failure(message: "This PDF has too much text for one Journal note.")
      }
      let range = NSRange(location: 0, length: page.numberOfCharacters)
      guard range.length > 0,
        let lines = page.selection(for: range)?.selectionsByLine(), !lines.isEmpty else {
        return text.components(separatedBy: .newlines).map { ["text": $0] }
      }
      let pageBounds = page.bounds(for: .cropBox).insetBy(dx: -2, dy: -2)
      return lines.compactMap { line in
        guard let value = line.string else { return nil }
        let bounds = line.bounds(for: page)
        if !bounds.isEmpty, pageBounds.contains(bounds) {
          return [
            "text": value,
            "bounds": [bounds.minX, bounds.maxY, bounds.maxX, bounds.minY],
          ]
        }
        return ["text": value]
      }
    }
  }
}

final class JournalPDFHistory {
  struct Entry: Codable, Equatable {
    let path: String
    let bookmark: Data
    let lastUsed: Date?
    var name: String { URL(fileURLWithPath: path).lastPathComponent }
  }

  final class ScopedFile {
    let url: URL

    init(_ entry: Entry) throws {
      var stale = false
      url = try URL(resolvingBookmarkData: entry.bookmark,
        options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
      guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
    }

    deinit { url.stopAccessingSecurityScopedResource() }
  }

  private let defaults: UserDefaults
  private let key = "journal_recent_pdfs_v1"
  var pendingOpen: Entry?

  init(defaults: UserDefaults = .standard) { self.defaults = defaults }

  var entries: [Entry] {
    guard let data = defaults.data(forKey: key) else { return [] }
    return (try? PropertyListDecoder().decode([Entry].self, from: data)) ?? []
  }

  func takePendingOpen(for url: URL?) -> Entry? {
    defer { pendingOpen = nil }
    return url?.standardizedFileURL.path == pendingOpen?.path ? pendingOpen : nil
  }

  func remember(_ url: URL, replacing previous: Entry? = nil) {
    guard url.isFileURL, url.pathExtension.lowercased() == "pdf" else { return }
    NSDocumentController.shared.noteNewRecentDocumentURL(url)
    let path = url.standardizedFileURL.path
    let bookmark = (try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
      includingResourceValuesForKeys: nil, relativeTo: nil)) ?? previous?.bookmark
    guard let bookmark else { return }
    let older = entries.filter { $0.path != path && $0.path != previous?.path }
    let updated = [Entry(path: path, bookmark: bookmark, lastUsed: Date())] + older.prefix(11)
    if let data = try? PropertyListEncoder().encode(updated) { defaults.set(data, forKey: key) }
  }

  final class Picker: NSObject {
    private weak var panel: NSOpenPanel?
    private let entries: [Entry]
    private(set) var selection: Entry?

    init(panel: NSOpenPanel, entries: [Entry]) {
      self.panel = panel
      self.entries = entries
      super.init()
      let container = NSView(frame: NSRect(x: 0, y: 0, width: 348, height: 40))
      let recent = NSPopUpButton(frame: NSRect(x: 12, y: 8, width: 324, height: 26), pullsDown: true)
      recent.cell?.lineBreakMode = .byTruncatingTail
      recent.addItem(withTitle: "Recent PDFs")
      recent.setAccessibilityLabel("Recent PDFs")
      if entries.isEmpty {
        recent.addItem(withTitle: "No recent PDFs")
        recent.menu?.autoenablesItems = false
        recent.lastItem?.isEnabled = false
      }
      let names = Dictionary(grouping: entries, by: \.name)
      for (index, entry) in entries.enumerated() {
        let folder = URL(fileURLWithPath: entry.path).deletingLastPathComponent().lastPathComponent
        let title = (names[entry.name]?.count ?? 0) > 1 ? "\(entry.name) — \(folder)" : entry.name
        recent.addItem(withTitle: title)
        recent.lastItem?.toolTip = entry.path
        recent.lastItem?.tag = index
        recent.lastItem?.target = self
        recent.lastItem?.action = #selector(choose)
      }
      container.addSubview(recent)
      panel.accessoryView = container
      panel.isAccessoryViewDisclosed = true
    }

    @objc private func choose(_ sender: NSMenuItem) {
      guard entries.indices.contains(sender.tag) else { return }
      selection = entries[sender.tag]
      panel?.cancel(nil)
    }
  }
}

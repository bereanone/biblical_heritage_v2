import AppKit
import WebKit

// Measure in an offscreen WKWebView with the same layout engine as the Mac Journal.
final class ResultHandler: NSObject, WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let result = message.body as? String, result == "passed" else {
            FileHandle.standardError.write(Data("\(message.body)\n".utf8))
            exit(1)
        }
        exit(0)
    }
}

let application = NSApplication.shared
application.setActivationPolicy(.prohibited)
let window = NSWindow(contentRect: NSMakeRect(0, 0, Double(CommandLine.arguments[2])!, 800), styleMask: .borderless, backing: .buffered, defer: false)
let config = WKWebViewConfiguration()
config.websiteDataStore = .nonPersistent()
// The test window is never shown, so WebKit treats the page as hidden and
// (on newer macOS) suspends its timers after about seven seconds, which stalls
// any fixture that runs longer. Keep hidden-page timers running.
for name in ["_setHiddenPageDOMTimerThrottlingEnabled:", "_setPageVisibilityBasedProcessSuppressionEnabled:", "_setHiddenPageDOMTimerThrottlingAutoIncreases:"] {
    let selector = NSSelectorFromString(name)
    guard config.preferences.responds(to: selector) else { continue }
    typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
    unsafeBitCast(config.preferences.method(for: selector), to: Setter.self)(config.preferences, selector, false)
}
config.userContentController.add(ResultHandler(), name: "layoutTest")
let web = WKWebView(frame: window.contentView!.bounds, configuration: config)
window.contentView = web
let fixture = URL(fileURLWithPath: CommandLine.arguments[1])
web.loadFileURL(fixture, allowingReadAccessTo: fixture.deletingLastPathComponent())
DispatchQueue.main.asyncAfter(deadline: .now() + 45) {
    FileHandle.standardError.write(Data("Journal layout test timed out\n".utf8))
    exit(1)
}
application.run()

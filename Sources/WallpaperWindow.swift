import AppKit
import OSLog
import WebKit

// View with: log stream --predicate 'subsystem == "io.dannytaylor.clockpaper"'
let log = Logger(subsystem: "io.dannytaylor.clockpaper", category: "wallpaper")

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// Identifies the physical display. Unlike displayID, it stays the same after a restart or replugging.
    var displayKey: String {
        guard let id = displayID else { return localizedName }
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return String(id) }
        return CFUUIDCreateString(nil, uuid) as String
    }
}

// MARK: - Wallpaper window (one per screen)

final class WallpaperWindow: NSWindow, WKNavigationDelegate {
    let webView: WKWebView
    let display: String // the display's lasting key
    private var url: URL
    private var name: String
    private var showsName: Bool
    private let size: ClockSize
    private var onLoad: (() -> Void)?

    /// Shown by pages with a barometer; others ignore it.
    var pressure: Pressure? {
        didSet { if pressure != oldValue { showPressure() } }
    }
    var isLoadingPressure = false {
        didSet { if isLoadingPressure != oldValue { showPressure() } }
    }

    init(screen: NSScreen, display: String, url: URL, name: String, showsName: Bool, size: ClockSize) {
        self.display = display
        self.url = url
        self.name = name
        self.showsName = showsName
        self.size = size
        let config = WKWebViewConfiguration()
        config.suppressesIncrementalRendering = true
        webView = WKWebView(frame: CGRect(origin: .zero, size: screen.frame.size), configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.setValue(false, forKey: "drawsBackground") // avoid white flash before first paint

        // WebKit treats a window it thinks is covered as a hidden page: requestAnimationFrame stops and
        // timers are throttled until it decides the page is visible again. A desktop-level window is
        // almost always "covered", so turn that off (private WebKit switches, guarded so a future macOS
        // that drops them just skips them).
        Self.disable("windowOcclusionDetectionEnabled", on: webView)
        Self.disable("pageVisibilityBasedProcessSuppressionEnabled", on: config.preferences)
        Self.disable("hiddenPageDOMTimerThrottlingEnabled", on: config.preferences)

        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)

        // Sit just above the system wallpaper, below desktop icons and every normal window.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        ignoresMouseEvents = true
        isOpaque = true
        hasShadow = false
        // Matches the pages' background, so nothing flashes before the first paint.
        backgroundColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(srgbRed: 0x14 / 255, green: 0x14 / 255, blue: 0x13 / 255, alpha: 1)
                : NSColor(srgbRed: 0xd8 / 255, green: 0xd8 / 255, blue: 0xd5 / 255, alpha: 1)
        }
        isReleasedWhenClosed = false
        setFrame(screen.frame, display: false)

        contentView = webView
        webView.navigationDelegate = self
        load(url, name: name)
    }

    private static func disable(_ key: String, on object: NSObject) {
        let setter = "_set" + key.prefix(1).uppercased() + key.dropFirst() + ":"
        if object.responds(to: NSSelectorFromString(setter)) {
            object.setValue(false, forKey: key)
        } else {
            NSLog("Clockpaper: %@ not available", key)
        }
    }

    func load(_ url: URL, name: String) {
        self.url = url
        self.name = name
        installScripts()
        log.notice("loading page, window frame \(NSStringFromRect(self.frame), privacy: .public)")
        webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent().deletingLastPathComponent()) // for sizing.js
    }

    func setShowsName(_ shows: Bool) {
        showsName = shows
        installScripts() // so a later reload keeps the setting
        webView.evaluateJavaScript("document.getElementById('gallery-name').hidden = \(!shows)")
    }

    // This can run before the page's own script has, so the values are also left where that script looks for them.
    /// Loads out of sight, then fades in over what is already there.
    func fadeIn(then done: @escaping () -> Void) {
        alphaValue = 0
        orderFront(nil)
        onLoad = { [weak self] in
            // The page needs a moment to draw after it has loaded.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                guard let self else { return done() }
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 1
                    context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    self.animator().alphaValue = 1
                }, completionHandler: done)
            }
        }
        // Never leave the old clock up because a page failed to load.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.finishLoading() }
    }

    private func finishLoading() {
        let loaded = onLoad
        onLoad = nil
        loaded?()
    }

    private func showPressure() {
        let values = pressure.map { "\($0.now), \($0.before)" } ?? "null, null"
        webView.evaluateJavaScript("window.pressure = [\(values), \(isLoadingPressure)]; window.showPressure?.(...window.pressure)")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        showPressure()
        finishLoading()
    }

    // The label is added by the app so every clock gets the same one. It uses the page's --text colour.
    // The size goes in first, because the page draws itself to suit.
    private func installScripts() {
        let scripts = webView.configuration.userContentController
        scripts.removeAllUserScripts()
        scripts.addUserScript(WKUserScript(
            source: "window.chosenSize = \(size.scale)", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        guard let json = try? JSONEncoder().encode(name), let quoted = String(data: json, encoding: .utf8) else { return }
        scripts.addUserScript(WKUserScript(source: """
            const label = document.createElement("div");
            label.id = "gallery-name";
            label.textContent = \(quoted);
            label.hidden = \(!showsName);
            label.style.cssText = "position:fixed;left:32px;bottom:28px;color:var(--text);" +
                "font:13px/1 'Helvetica Neue',Helvetica,sans-serif;letter-spacing:.02em";
            document.body.append(label);
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    }

    // The gallery is closed: a window only ever shows its bundled clock, never a link or redirect.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let target = navigationAction.request.url
        let allowed = target?.isFileURL == true && target?.standardizedFileURL.path == url.standardizedFileURL.path
        if !allowed { log.error("blocked navigation away from the bundled clock") }
        decisionHandler(allowed ? .allow : .cancel)
    }

    // Without this a crashed page process leaves the wallpaper blank. The delay stops a page that
    // crashes on load from restarting in a tight loop.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        log.error("web content process terminated, reloading in 1s")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            self.load(self.url, name: self.name)
        }
    }
}

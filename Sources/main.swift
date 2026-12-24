import AppKit
import OSLog
import ServiceManagement
import UniformTypeIdentifiers
import WebKit

// View with: log stream --predicate 'subsystem == "local.htmlwallpaper"'
private let log = Logger(subsystem: "local.htmlwallpaper", category: "wallpaper")

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

// MARK: - Wallpaper window (one per screen)

final class WallpaperWindow: NSWindow, WKNavigationDelegate {
    let webView: WKWebView
    private var url: URL

    init(screen: NSScreen, url: URL) {
        self.url = url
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
        backgroundColor = .black
        isReleasedWhenClosed = false
        setFrame(screen.frame, display: false)

        contentView = webView
        webView.navigationDelegate = self
        load(url)
    }

    private static func disable(_ key: String, on object: NSObject) {
        let setter = "_set" + key.prefix(1).uppercased() + key.dropFirst() + ":"
        if object.responds(to: NSSelectorFromString(setter)) {
            object.setValue(false, forKey: key)
        } else {
            NSLog("HTMLWallpaper: %@ not available", key)
        }
    }

    func load(_ url: URL) {
        self.url = url
        log.notice("loading page, window frame \(NSStringFromRect(self.frame), privacy: .public)")
        webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }

    // Without this a crashed page process leaves the wallpaper blank. The delay stops a page that
    // crashes on load from restarting in a tight loop.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        log.error("web content process terminated, reloading in 1s")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            self.load(self.url)
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let defaultPath = "/Users/danny/Desktop/claude-blank/Braun/braun-ab2-2d/braun-ab2-2d-wallpaper.html"
    private static let pathKey = "htmlPath"

    private var statusItem: NSStatusItem!
    private var windowsByDisplay: [CGDirectDisplayID: WallpaperWindow] = [:]
    private var visible = true
    private var toggleItem: NSMenuItem!
    private var loginItem: NSMenuItem!
    private var fileItem: NSMenuItem!

    private var htmlURL: URL {
        get { URL(fileURLWithPath: UserDefaults.standard.string(forKey: Self.pathKey) ?? Self.defaultPath) }
        set { UserDefaults.standard.set(newValue.path, forKey: Self.pathKey) }
    }

    // Keeps App Nap from throttling this process while it is in the background (which is always).
    private var activity: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "Animated desktop wallpaper")
        buildMenu()
        syncWindows()

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    // MARK: Menu

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "photo.on.rectangle", accessibilityDescription: "HTML Wallpaper")

        let menu = NSMenu()
        fileItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        fileItem.isEnabled = false
        menu.addItem(fileItem)
        menu.addItem(.separator())

        toggleItem = menu.addItem(withTitle: "Hide Wallpaper", action: #selector(toggleVisible), keyEquivalent: "h")
        menu.addItem(withTitle: "Reload", action: #selector(reload), keyEquivalent: "r")
        menu.addItem(withTitle: "Choose HTML File…", action: #selector(chooseFile), keyEquivalent: "o")
        menu.addItem(withTitle: "Reveal in Finder", action: #selector(revealFile), keyEquivalent: "")
        menu.addItem(.separator())
        loginItem = menu.addItem(withTitle: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        menu.items.forEach { if $0.action != #selector(NSApplication.terminate(_:)) { $0.target = self } }
        statusItem.menu = menu
        refreshMenuState()
    }

    private func refreshMenuState() {
        fileItem.title = htmlURL.lastPathComponent
        toggleItem.title = visible ? "Hide Wallpaper" : "Show Wallpaper"
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    // MARK: Windows

    @objc private func screensChanged() {
        log.notice("screen parameters changed")
        syncWindows()
    }

    // The screen notification also fires for changes that don't affect the wallpaper (e.g. the Dock or
    // menu bar moving), so keep existing windows: recreating them reloads the page and flashes black.
    private func syncWindows() {
        var old = windowsByDisplay
        windowsByDisplay = [:]
        for screen in NSScreen.screens {
            guard let id = screen.displayID else { continue }
            if let window = old.removeValue(forKey: id) {
                if window.frame != screen.frame {
                    log.notice("display \(id, privacy: .public) resized or moved")
                    window.setFrame(screen.frame, display: true)
                }
                windowsByDisplay[id] = window
            } else {
                log.notice("display \(id, privacy: .public) added")
                let window = WallpaperWindow(screen: screen, url: htmlURL)
                windowsByDisplay[id] = window
                if visible { window.orderFront(nil) }
            }
        }
        for (id, window) in old {
            log.notice("display \(id, privacy: .public) removed")
            window.close()
        }
    }

    // MARK: Actions

    @objc private func toggleVisible() {
        visible.toggle()
        windowsByDisplay.values.forEach { visible ? $0.orderFront(nil) : $0.orderOut(nil) }
        refreshMenuState()
    }

    @objc private func reload() {
        windowsByDisplay.values.forEach { $0.load(htmlURL) }
    }

    @objc private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.html]
        panel.directoryURL = htmlURL.deletingLastPathComponent()
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        htmlURL = url
        reload()
        refreshMenuState()
    }

    @objc private func revealFile() {
        NSWorkspace.shared.activateFileViewerSelecting([htmlURL])
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
        }
        refreshMenuState()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory) // menubar only, no Dock icon
app.run()

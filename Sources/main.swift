import Combine
import SwiftUI

/// There is no Dock icon, and a menu bar icon only if asked for. Opening the app, even when it is already running,
/// shows the settings window.
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let wallpaper: Wallpaper
    private let updates = Updates()
    private var settings: NSWindow?
    private var appearanceChange: AnyCancellable?
    private var menuBarItem: NSStatusItem?
    private var menuBarIconChange: AnyCancellable?

    // Keeps App Nap from throttling this process while it is in the background (which is almost always).
    private var activity: NSObjectProtocol?

    init(gallery: Gallery) {
        wallpaper = Wallpaper(gallery: gallery)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "Animated clock wallpaper")
        NSApp.mainMenu = makeShortcuts()
        let atLogin = wasLaunchedAtLogin
        log.notice("launched \(atLogin ? "at login" : "by hand", privacy: .public)")
        wallpaper.start()
        menuBarIconChange = wallpaper.$menuBarIcon.sink { [weak self] in self?.setMenuBarIcon($0) }
        if !atLogin { showSettings() }
    }

    // Called when the app is opened while it is already running.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    /// macOS marks the event that opens an app when it was opened as a login item.
    private var wasLaunchedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    // MARK: Menu bar icon

    private func setMenuBarIcon(_ style: MenuBarIcon) {
        guard style != .off else {
            if let item = menuBarItem { NSStatusBar.system.removeStatusItem(item) }
            menuBarItem = nil
            return
        }
        let item = menuBarItem ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        menuBarItem = item
        guard let button = item.button else { return }
        button.image = style.image
        button.toolTip = "Clockpaper settings"
        button.target = self
        button.action = #selector(showSettings)
        button.subviews.filter { $0 is SecondHand }.forEach { $0.removeFromSuperview() }
        if style == .colour { button.addSubview(SecondHand(centredIn: button)) }
    }

    // MARK: Settings window

    @objc private func showSettings() {
        let window = settings ?? makeSettings()
        settings = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func makeSettings() -> NSWindow {
        let tabs = SettingsTabs()
        let window = NSWindow(contentViewController: NSHostingController(
            rootView: SettingsView(wallpaper: wallpaper, updates: updates, tabs: tabs)))
        window.title = "Clockpaper"
        window.titleVisibility = .hidden // the tabs take its place
        window.styleMask = [.titled, .closable]
        window.toolbar = tabs.makeToolbar()
        window.toolbarStyle = .unifiedCompact
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.collectionBehavior = .moveToActiveSpace
        window.delegate = self
        appearanceChange = wallpaper.$appearance.sink { [weak window] in window?.appearance = $0.nsAppearance }
        window.center()
        return window
    }

    func windowDidBecomeKey(_ notification: Notification) {
        wallpaper.refreshLaunchesAtLogin()
    }

    // Nothing to keep: the window is made again next time.
    func windowWillClose(_ notification: Notification) {
        appearanceChange = nil
        settings = nil
    }

    // This menu is never seen, but it makes the usual shortcuts work in the settings window.
    private func makeShortcuts() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        let item = NSMenuItem()
        item.submenu = menu
        let bar = NSMenu()
        bar.addItem(item)
        return bar
    }
}

let app = NSApplication.shared
guard let root = Bundle.main.resourceURL?.appendingPathComponent("Clocks"),
      let gallery = try? Gallery(root: root) else {
    fatalError("Clocks/clocks.json is missing from the app or invalid")
}
let delegate = AppDelegate(gallery: gallery)
app.delegate = delegate
app.setActivationPolicy(.accessory) // no Dock icon
app.run()

import AppKit
import ServiceManagement

// MARK: - Appearance

enum Appearance: String, CaseIterable {
    case system, light, dark

    var title: String { rawValue.capitalized }

    /// nil follows the system setting.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let clockKey = "clock"
    private static let showsNameKey = "showsName"
    private static let appearanceKey = "appearance"

    private let gallery: Gallery
    private var selected: Clock
    private var showsName: Bool
    private var appearance: Appearance
    private var clockItems: [NSMenuItem] = []
    private var appearanceItems: [NSMenuItem] = []
    private var statusItem: NSStatusItem!
    private var windowsByDisplay: [CGDirectDisplayID: WallpaperWindow] = [:]
    private var visible = true
    private var toggleItem: NSMenuItem!
    private var nameItem: NSMenuItem!
    private var loginItem: NSMenuItem!

    init(gallery: Gallery) {
        self.gallery = gallery
        selected = gallery.clock(id: UserDefaults.standard.string(forKey: Self.clockKey))
        showsName = UserDefaults.standard.object(forKey: Self.showsNameKey) as? Bool ?? true
        appearance = UserDefaults.standard.string(forKey: Self.appearanceKey).flatMap(Appearance.init) ?? .system
        super.init()
    }

    // Keeps App Nap from throttling this process while it is in the background (which is always).
    private var activity: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "Animated clock wallpaper")
        buildMenu()
        syncWindows()

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    // MARK: Menu

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "clock", accessibilityDescription: "Braun Wallpaper")

        let menu = NSMenu()
        clockItems = gallery.clocks.map { clock in
            let item = menu.addItem(withTitle: clock.title, action: #selector(chooseClock), keyEquivalent: "")
            item.representedObject = clock.id
            return item
        }
        menu.addItem(.separator())

        let appearanceMenu = NSMenu()
        appearanceItems = Appearance.allCases.map { option in
            let item = appearanceMenu.addItem(
                withTitle: option.title, action: #selector(chooseAppearance), keyEquivalent: "")
            item.representedObject = option.rawValue
            item.target = self
            return item
        }
        menu.addItem(withTitle: "Appearance", action: nil, keyEquivalent: "").submenu = appearanceMenu
        nameItem = menu.addItem(withTitle: "Show Name", action: #selector(toggleName), keyEquivalent: "")
        toggleItem = menu.addItem(withTitle: "Hide Wallpaper", action: #selector(toggleVisible), keyEquivalent: "h")
        menu.addItem(withTitle: "Reload", action: #selector(reload), keyEquivalent: "r")
        menu.addItem(.separator())
        loginItem = menu.addItem(withTitle: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        menu.items.forEach { if $0.submenu == nil && $0.action != #selector(NSApplication.terminate(_:)) { $0.target = self } }
        statusItem.menu = menu
        refreshMenuState()
    }

    private func refreshMenuState() {
        clockItems.forEach { $0.state = $0.representedObject as? String == selected.id ? .on : .off }
        appearanceItems.forEach { $0.state = $0.representedObject as? String == appearance.rawValue ? .on : .off }
        nameItem.state = showsName ? .on : .off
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
                let window = WallpaperWindow(
                    screen: screen, url: gallery.page(for: selected), name: selected.name, showsName: showsName)
                window.appearance = appearance.nsAppearance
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

    @objc private func toggleName() {
        showsName.toggle()
        UserDefaults.standard.set(showsName, forKey: Self.showsNameKey)
        windowsByDisplay.values.forEach { $0.setShowsName(showsName) }
        refreshMenuState()
    }

    // The page picks this up through prefers-color-scheme, so it changes in place without reloading.
    @objc private func chooseAppearance(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let option = Appearance(rawValue: raw) else { return }
        appearance = option
        UserDefaults.standard.set(option.rawValue, forKey: Self.appearanceKey)
        windowsByDisplay.values.forEach { $0.appearance = option.nsAppearance }
        refreshMenuState()
    }

    @objc private func reload() {
        windowsByDisplay.values.forEach { $0.load(gallery.page(for: selected), name: selected.name) }
    }

    @objc private func chooseClock(_ sender: NSMenuItem) {
        let clock = gallery.clock(id: sender.representedObject as? String)
        guard clock != selected else { return }
        selected = clock
        UserDefaults.standard.set(clock.id, forKey: Self.clockKey)
        reload()
        refreshMenuState()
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
guard let root = Bundle.main.resourceURL?.appendingPathComponent("Clocks"),
      let gallery = try? Gallery(root: root) else {
    fatalError("Clocks/clocks.json is missing from the app or invalid")
}
let delegate = AppDelegate(gallery: gallery)
app.delegate = delegate
app.setActivationPolicy(.accessory) // menubar only, no Dock icon
app.run()

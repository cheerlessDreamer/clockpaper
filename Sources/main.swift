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

// MARK: - Clock menu items

/// What a clock's menu item does: show this clock on one display, or on all of them if display is nil.
private struct ClockChoice {
    let clockID: String
    let display: String?
}

private struct Display: Equatable {
    let key: String
    let name: String
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let showsNameKey = "showsName"
    private static let appearanceKey = "appearance"

    private let gallery: Gallery
    private var choices = ClockChoices()
    private var displays: [Display] = []
    private let barometer = Barometer()
    private var showsName: Bool
    private var appearance: Appearance
    private var clockItems: [NSMenuItem] = []       // every clock, including those in submenus
    private var clockSection: [NSMenuItem] = []     // the menu's own items above the first separator
    private var appearanceItems: [NSMenuItem] = []
    private var statusItem: NSStatusItem!
    private var windowsByDisplay: [CGDirectDisplayID: WallpaperWindow] = [:]
    private var visible = true
    private var toggleItem: NSMenuItem!
    private var nameItem: NSMenuItem!
    private var loginItem: NSMenuItem!
    private var locationItem: NSMenuItem!

    init(gallery: Gallery) {
        self.gallery = gallery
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
        barometer.onChange = { [weak self] in self?.showPressure() }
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
        menu.addItem(.separator()) // the clocks go above this, see buildClockSection

        let appearanceMenu = NSMenu()
        appearanceItems = Appearance.allCases.map { option in
            let item = appearanceMenu.addItem(
                withTitle: option.title, action: #selector(chooseAppearance), keyEquivalent: "")
            item.representedObject = option.rawValue
            item.target = self
            return item
        }
        menu.addItem(withTitle: "Appearance", action: nil, keyEquivalent: "").submenu = appearanceMenu
        locationItem = menu.addItem(
            withTitle: "Allow Location for Barometer…", action: #selector(openLocationSettings), keyEquivalent: "")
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

    // With one display the clocks are listed directly in the menu. With more, each display gets a submenu.
    private func buildClockSection() {
        guard let menu = statusItem.menu else { return }
        clockSection.forEach(menu.removeItem)
        clockItems = []
        if displays.count > 1 {
            clockSection = [clockSubmenu("All Displays", display: nil)]
                + displays.map { clockSubmenu($0.name, display: $0.key) }
        } else {
            clockSection = makeClockItems(display: nil)
        }
        for (index, item) in clockSection.enumerated() { menu.insertItem(item, at: index) }
        refreshMenuState()
    }

    private func clockSubmenu(_ title: String, display: String?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        makeClockItems(display: display).forEach(submenu.addItem)
        item.submenu = submenu
        return item
    }

    private func makeClockItems(display: String?) -> [NSMenuItem] {
        let items = gallery.clocks.map { clock in
            let item = NSMenuItem(title: clock.title, action: #selector(chooseClock), keyEquivalent: "")
            item.representedObject = ClockChoice(clockID: clock.id, display: display)
            item.target = self
            return item
        }
        clockItems += items
        return items
    }

    /// The items for all displays are ticked only when every display shows that clock.
    private func isShown(_ choice: ClockChoice) -> Bool {
        let keys = choice.display.map { [$0] } ?? displays.map(\.key)
        return !keys.isEmpty && keys.allSatisfy { clock(for: $0).id == choice.clockID }
    }

    private func refreshMenuState() {
        clockItems.forEach { $0.state = ($0.representedObject as? ClockChoice).map(isShown) == true ? .on : .off }
        appearanceItems.forEach { $0.state = $0.representedObject as? String == appearance.rawValue ? .on : .off }
        locationItem.isHidden = !barometer.isBlocked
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
        defer {
            syncDisplays()
            syncBarometer()
        }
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
                let clock = clock(for: screen.displayKey)
                let window = WallpaperWindow(
                    screen: screen, display: screen.displayKey, url: gallery.page(for: clock), name: clock.name,
                    showsName: showsName)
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

    // Rebuild the clock menu only when the displays really changed.
    private func syncDisplays() {
        let current = NSScreen.screens.map { Display(key: $0.displayKey, name: $0.localizedName) }
        guard current != displays else { return }
        displays = current
        buildClockSection()
    }

    // The location and the weather service are only used while a barometer is showing.
    private func syncBarometer() {
        barometer.isActive = visible && windowsByDisplay.values.contains { clock(for: $0.display).barometer == true }
        showPressure()
    }

    private func showPressure() {
        for window in windowsByDisplay.values {
            window.pressure = barometer.pressure
            window.isLoadingPressure = barometer.isLoading
        }
        refreshMenuState()
    }

    private func clock(for display: String) -> Clock {
        gallery.clock(id: choices.clockID(for: display))
    }

    // MARK: Actions

    @objc private func toggleVisible() {
        visible.toggle()
        windowsByDisplay.values.forEach { visible ? $0.orderFront(nil) : $0.orderOut(nil) }
        syncBarometer()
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
        windowsByDisplay.values.forEach(load)
        barometer.refresh()
    }

    private func load(_ window: WallpaperWindow) {
        let clock = clock(for: window.display)
        window.load(gallery.page(for: clock), name: clock.name)
    }

    @objc private func chooseClock(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? ClockChoice else { return }
        let before = windowsByDisplay.mapValues { clock(for: $0.display) }
        if let display = choice.display {
            choices.choose(choice.clockID, for: display)
        } else if displays.count == 1 {
            choices.chooseForOnly(choice.clockID, display: displays[0].key)
        } else {
            choices.chooseForAll(choice.clockID)
        }
        // Leave displays that already show the right clock alone: loading it again would flash.
        for (id, window) in windowsByDisplay where before[id] != clock(for: window.display) { load(window) }
        syncBarometer()
        refreshMenuState()
    }

    @objc private func openLocationSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")
        else { return }
        NSWorkspace.shared.open(url)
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

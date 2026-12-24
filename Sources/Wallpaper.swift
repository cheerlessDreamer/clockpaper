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

// MARK: - Wallpaper

struct Display: Identifiable, Equatable {
    let id: String    // the lasting key
    let name: String
}

/// The wallpaper on every display and all of its settings. The settings window shows and changes these.
final class Wallpaper: ObservableObject {
    private static let showsNameKey = "showsName"
    private static let appearanceKey = "appearance"

    let gallery: Gallery
    @Published private(set) var displays: [Display] = []
    @Published private(set) var isLocationBlocked = false
    @Published private(set) var launchesAtLogin = false
    @Published private var choices = ClockChoices()

    @Published var isVisible = true {
        didSet {
            windowsByDisplay.values.forEach { isVisible ? $0.orderFront(nil) : $0.orderOut(nil) }
            syncBarometer()
        }
    }

    @Published var showsName: Bool {
        didSet {
            UserDefaults.standard.set(showsName, forKey: Self.showsNameKey)
            windowsByDisplay.values.forEach { $0.setShowsName(showsName) }
        }
    }

    // The page picks this up through prefers-color-scheme, so it changes in place without reloading.
    @Published var appearance: Appearance {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: Self.appearanceKey)
            windowsByDisplay.values.forEach { $0.appearance = appearance.nsAppearance }
        }
    }

    private let barometer = Barometer()
    private var windowsByDisplay: [CGDirectDisplayID: WallpaperWindow] = [:]

    init(gallery: Gallery) {
        self.gallery = gallery
        showsName = UserDefaults.standard.object(forKey: Self.showsNameKey) as? Bool ?? true
        appearance = UserDefaults.standard.string(forKey: Self.appearanceKey).flatMap(Appearance.init) ?? .system
    }

    func start() {
        barometer.onChange = { [weak self] in self?.showPressure() }
        syncWindows()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    // MARK: Clocks

    func clock(for display: String) -> Clock {
        gallery.clock(id: choices.clockID(for: display))
    }

    /// With no display given, true only when every display shows that clock.
    func isShowing(_ clock: Clock, on display: String?) -> Bool {
        let keys = display.map { [$0] } ?? displays.map(\.id)
        return !keys.isEmpty && keys.allSatisfy { self.clock(for: $0) == clock }
    }

    /// Shows a clock on one display, or on all of them if none is given.
    func show(_ clock: Clock, on display: String?) {
        let before = windowsByDisplay.mapValues { self.clock(for: $0.display) }
        if displays.count == 1 {
            choices.chooseForOnly(clock.id, display: displays[0].id)
        } else if let display {
            choices.choose(clock.id, for: display)
        } else {
            choices.chooseForAll(clock.id)
        }
        // Leave displays that already show the right clock alone: loading it again would flash.
        for (id, window) in windowsByDisplay {
            let clock = self.clock(for: window.display)
            if before[id] != clock { window.load(gallery.page(for: clock), name: clock.name) }
        }
        syncBarometer()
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
                let clock = clock(for: screen.displayKey)
                let window = WallpaperWindow(
                    screen: screen, display: screen.displayKey, url: gallery.page(for: clock), name: clock.name,
                    showsName: showsName)
                window.appearance = appearance.nsAppearance
                windowsByDisplay[id] = window
                if isVisible { window.orderFront(nil) }
            }
        }
        for (id, window) in old {
            log.notice("display \(id, privacy: .public) removed")
            window.close()
        }
        let current = NSScreen.screens.map { Display(id: $0.displayKey, name: $0.localizedName) }
        if current != displays { displays = current }
        syncBarometer()
    }

    // MARK: Barometer

    // The location and the weather service are only used while a barometer is showing.
    private func syncBarometer() {
        barometer.isActive = isVisible && windowsByDisplay.values.contains { clock(for: $0.display).barometer == true }
        showPressure()
    }

    private func showPressure() {
        for window in windowsByDisplay.values {
            window.pressure = barometer.pressure
            window.isLoadingPressure = barometer.isLoading
        }
        if isLocationBlocked != barometer.isBlocked { isLocationBlocked = barometer.isBlocked }
    }

    // MARK: Login

    /// It can also be changed in System Settings, so check whenever the settings window comes forward.
    func refreshLaunchesAtLogin() {
        launchesAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchesAtLogin(_ launches: Bool) {
        do {
            try launches ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
        } catch {
            NSAlert(error: error).runModal()
        }
        refreshLaunchesAtLogin()
        // macOS can hold a new login item back until it is allowed in System Settings.
        if launches && SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }
}

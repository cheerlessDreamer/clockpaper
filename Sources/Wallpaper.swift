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

// MARK: - Size

enum ClockSize: String, CaseIterable {
    case small, medium, large, extraLarge

    var title: String { self == .extraLarge ? "Extra Large" : rawValue.capitalized }

    /// Medium is the size the clocks were drawn at. A page draws itself smaller than asked if it wouldn't fit.
    var scale: Double {
        switch self {
        case .small: return 0.75
        case .medium: return 1
        case .large: return 1.5
        case .extraLarge: return 2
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
    private static let sizeKey = "size"
    private static let menuBarIconKey = "menuBarIcon"
    private static let oldMenuBarIconKey = "showsMenuBarIcon"    // on or off, up to 1.0.1
    private static let intervalKey = "changeInterval"
    private static let nextChangeKey = "nextChange"

    let gallery: Gallery
    @Published private(set) var displays: [Display] = []
    @Published private(set) var isLocationBlocked = false
    @Published private(set) var launchesAtLogin = false
    @Published private var choices = ClockChoices()

    @Published var isVisible = true {
        didSet {
            if !isVisible { leaving.forEach { $0.close() } }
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

    @Published var menuBarIcon: MenuBarIcon {
        didSet { UserDefaults.standard.set(menuBarIcon.rawValue, forKey: Self.menuBarIconKey) }
    }

    @Published var size: ClockSize {
        didSet {
            guard size != oldValue else { return }
            UserDefaults.standard.set(size.rawValue, forKey: Self.sizeKey)
            fadeInNewWindows(on: displays.map(\.id))
        }
    }

    @Published var changeInterval: ChangeInterval {
        didSet {
            UserDefaults.standard.set(changeInterval.rawValue, forKey: Self.intervalKey)
            nextChange = changeInterval.next(after: Date())
            scheduleChange()
        }
    }

    /// Saved, so a change that was missed while the Mac was off still happens.
    private var nextChange = UserDefaults.standard.object(forKey: Wallpaper.nextChangeKey) as? Date {
        didSet { UserDefaults.standard.set(nextChange, forKey: Self.nextChangeKey) }
    }
    private var changeTimer: Timer?
    private var shuffle = ClockShuffle()
    private var leaving: [WallpaperWindow] = []    // the old clocks, while the new ones fade in over them

    private let barometer = Barometer()
    private var windowsByDisplay: [CGDirectDisplayID: WallpaperWindow] = [:]

    init(gallery: Gallery) {
        self.gallery = gallery
        showsName = UserDefaults.standard.object(forKey: Self.showsNameKey) as? Bool ?? true
        appearance = UserDefaults.standard.string(forKey: Self.appearanceKey).flatMap(Appearance.init) ?? .system
        menuBarIcon = UserDefaults.standard.string(forKey: Self.menuBarIconKey).flatMap(MenuBarIcon.init)
            ?? (UserDefaults.standard.bool(forKey: Self.oldMenuBarIconKey) ? .colour : .off)
        size = UserDefaults.standard.string(forKey: Self.sizeKey).flatMap(ClockSize.init) ?? .medium
        changeInterval = ChangeInterval(rawValue: UserDefaults.standard.integer(forKey: Self.intervalKey)) ?? .never
    }

    func start() {
        barometer.onChange = { [weak self] in self?.showPressure() }
        syncWindows()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // Timers don't count time asleep, and the clock itself can be changed.
        for name in [NSNotification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(changeIfDue), name: name, object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(changeIfDue), name: NSWorkspace.didWakeNotification, object: nil)
        changeIfDue()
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

    // MARK: Automatic change

    /// However many changes were missed, this makes only one.
    @objc private func changeIfDue() {
        DispatchQueue.main.async { [self] in    // the clock notifications can arrive on another thread
            guard changeInterval != .never else { return scheduleChange() }
            let now = Date()
            if let due = nextChange, due <= now {
                log.notice("changing clocks")
                if isVisible { changeClocks() }
                nextChange = changeInterval.next(after: now)
            } else if let next = changeInterval.next(after: now), nextChange.map({ $0 > next }) ?? true {
                nextChange = next    // none planned, or the clock or time zone was set back
            }
            scheduleChange()
        }
    }

    private func scheduleChange() {
        changeTimer?.invalidate()
        changeTimer = nil
        guard changeInterval != .never, let nextChange else { return }
        let timer = Timer(fire: nextChange, interval: 0, repeats: false) { [weak self] _ in self?.changeIfDue() }
        RunLoop.main.add(timer, forMode: .common)
        changeTimer = timer
    }

    private func changeClocks() {
        // Skip barometers until the location is allowed, so that question never comes up by itself.
        let clocks = gallery.clocks.filter { $0.barometer != true || barometer.isAllowed }
        let current = Dictionary(uniqueKeysWithValues: displays.map { ($0.id, clock(for: $0.id).id) })
        let picks = shuffle.next(from: clocks.map(\.id), current: current)
        for (display, clockID) in picks { choices.change(to: clockID, for: display) }
        fadeInNewWindows(on: Array(picks.keys))
    }

    private func fadeInNewWindows(on displays: [String]) {
        for screen in NSScreen.screens where displays.contains(screen.displayKey) {
            guard let id = screen.displayID, let old = windowsByDisplay[id] else { continue }
            let window = makeWindow(for: screen)
            windowsByDisplay[id] = window
            guard isVisible else { old.close(); continue }
            leaving.append(old)
            window.fadeIn { [weak self] in
                old.close()
                self?.leaving.removeAll { $0 === old }
            }
        }
        syncBarometer()
    }

    // MARK: Windows

    private func makeWindow(for screen: NSScreen) -> WallpaperWindow {
        let clock = clock(for: screen.displayKey)
        let window = WallpaperWindow(
            screen: screen, display: screen.displayKey, url: gallery.page(for: clock), name: clock.name,
            showsName: showsName, size: size)
        window.appearance = appearance.nsAppearance
        return window
    }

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
                let window = makeWindow(for: screen)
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

import AppKit
import CoreLocation

/// Sea-level air pressure in millibar, now and three hours earlier.
struct Pressure: Equatable {
    let now: Double
    let before: Double
    let date: Date
}

/// Fetches the air pressure where this Mac is, from Open-Meteo. It does nothing until isActive is set, which the app
/// does only while a clock with a barometer is showing. The location is rounded to 0.1 degrees (about 10 km) before it
/// is sent, and is never saved.
final class Barometer: NSObject, CLLocationManagerDelegate {
    private static let interval: TimeInterval = 30 * 60
    private static let retryInterval: TimeInterval = 5 * 60
    private static let locationTimeout: TimeInterval = 60
    private static let maxAge: TimeInterval = 6 * 3600    // an older reading says little, so the needles are hidden
    private static let savedKey = "pressure"

    /// Called on the main thread when the reading, isLoading or the permission changes.
    var onChange: () -> Void = {}

    var isActive = false {
        didSet { if isActive != oldValue { isActive ? start() : stop() } }
    }

    /// The latest reading, unless it is too old to show.
    var pressure: Pressure? {
        latest.flatMap { -$0.date.timeIntervalSinceNow < Self.maxAge ? $0 : nil }
    }

    /// Looking for the first reading, so there is nothing to show yet. False between attempts.
    var isLoading: Bool { isBusy && pressure == nil }

    /// The user turned location off for this app or for the whole Mac.
    var isBlocked: Bool {
        guard isActive, let status = manager?.authorizationStatus else { return false }
        return status == .denied || status == .restricted
    }

    /// Allowed already, so showing a barometer won't bring up a question. Looking this up doesn't ask either.
    var isAllowed: Bool {
        let status = (manager ?? CLLocationManager()).authorizationStatus
        return status != .notDetermined && status != .denied && status != .restricted
    }

    private var latest = Barometer.saved()
    private var manager: CLLocationManager?    // created on first use, so other clocks never ask for the location
    private var timer: Timer?              // the next refresh, or giving up on a location
    private var isLocating = false
    private var isBusy = false             // from looking for the location until the reading arrives or fails
    private var request: URLSessionDataTask?
    private let session = URLSession(configuration: .ephemeral)

    override init() {
        super.init()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
    }

    // A recent reading will do, so that clocks changing often doesn't mean asking more often.
    private func refreshIfNeeded() {
        let age = latest.map { -$0.date.timeIntervalSinceNow } ?? .infinity
        if isAllowed && age >= 0 && age < Self.interval { schedule(after: Self.interval - age) } else { refresh() }
    }

    func refresh() {
        guard isActive, let manager else { return }
        schedule(after: Self.interval)
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: break
        default:
            // Not requestLocation: that ends at the first "not known yet", which a Mac often says before it finds itself.
            log.notice("looking for the location")
            isLocating = true
            isBusy = true
            manager.startUpdatingLocation()
            schedule(after: Self.locationTimeout) { [weak self] in self?.failed("no location found in time") }
            onChange()
        }
    }

    private func start() {
        if manager == nil {
            let manager = CLLocationManager()
            manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
            self.manager = manager
            manager.delegate = self    // reports the current permission straight away, which starts the first refresh
        } else {
            refreshIfNeeded()
        }
    }

    private func stop() {
        isBusy = false
        timer?.invalidate()
        request?.cancel()
        stopLocating()
    }

    private func stopLocating() {
        isLocating = false
        manager?.stopUpdatingLocation()
    }

    private func schedule(after delay: TimeInterval, _ action: (() -> Void)? = nil) {
        timer?.invalidate()
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in action?() ?? self?.refresh() }
        timer.tolerance = delay / 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc private func didWake() {
        if isActive { schedule(after: 10) }    // gives the network time to come back
    }

    private func failed(_ reason: String) {
        guard isActive else { return }
        log.error("no pressure reading: \(reason, privacy: .public)")
        isBusy = false
        stopLocating()
        schedule(after: Self.retryInterval)
        onChange()    // the last reading may have become too old
    }

    // MARK: Location

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if isActive { refreshIfNeeded() }
        onChange()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // One is enough: macOS may still deliver a few more after being told to stop.
        guard isActive, isLocating, let place = locations.last?.coordinate else { return }
        log.notice("location found")
        stopLocating()
        schedule(after: Self.interval)
        fetch(Self.address(latitude: place.latitude, longitude: place.longitude))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // This one is temporary: macOS keeps looking.
        if (error as? CLError)?.code == .locationUnknown { return log.notice("location not known yet") }
        failed("location unavailable, code \((error as NSError).code)")
    }

    // MARK: Weather

    static func address(latitude: Double, longitude: Double) -> URL {
        URL(string: String(
            format: "https://api.open-meteo.com/v1/forecast?latitude=%.1f&longitude=%.1f"
                + "&current=pressure_msl&hourly=pressure_msl&past_hours=3&forecast_hours=1",
            locale: Locale(identifier: "en_US_POSIX"), latitude, longitude))!
    }

    static func decode(_ data: Data) -> Pressure? {
        struct Reply: Decodable {
            struct Current: Decodable { let pressure_msl: Double }
            struct Hourly: Decodable { let pressure_msl: [Double?] }
            let current: Current
            let hourly: Hourly
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
              let before = reply.hourly.pressure_msl.first ?? nil else { return nil }
        return Pressure(now: reply.current.pressure_msl, before: before, date: Date())
    }

    private func fetch(_ address: URL) {
        request?.cancel()
        request = session.dataTask(with: address) { [weak self] data, response, error in
            if (error as? URLError)?.code == .cancelled { return }
            let pressure = (response as? HTTPURLResponse)?.statusCode == 200 ? data.flatMap(Self.decode) : nil
            DispatchQueue.main.async {
                guard let self, self.isActive else { return }
                guard let pressure else { return self.failed("weather service unavailable") }
                log.notice("pressure reading received")
                self.isBusy = false
                self.latest = pressure
                self.save(pressure)
                self.onChange()
            }
        }
        request?.resume()
    }

    // MARK: Saved reading, so the needles are there straight after a restart

    private func save(_ pressure: Pressure) {
        UserDefaults.standard.set(
            [pressure.now, pressure.before, pressure.date.timeIntervalSince1970], forKey: Self.savedKey)
    }

    private static func saved() -> Pressure? {
        guard let saved = UserDefaults.standard.array(forKey: savedKey) as? [Double], saved.count == 3 else { return nil }
        return Pressure(now: saved[0], before: saved[1], date: Date(timeIntervalSince1970: saved[2]))
    }
}

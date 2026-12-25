import Combine
import Sparkle

/// Keeps the app up to date with Sparkle. A build without a public key (see release.conf) has no updates, and
/// isAvailable is false.
final class Updates: NSObject, ObservableObject, SPUStandardUserDriverDelegate {
    @Published private(set) var canCheck = false
    @Published var checksAutomatically = false {
        didSet {
            guard let updater = controller?.updater, updater.automaticallyChecksForUpdates != checksAutomatically else { return }
            updater.automaticallyChecksForUpdates = checksAutomatically
        }
    }

    private var controller: SPUStandardUpdaterController?

    var isAvailable: Bool { controller != nil }

    override init() {
        super.init()
        guard let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String, !key.isEmpty else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
        self.controller = controller
        controller.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        checksAutomatically = controller.updater.automaticallyChecksForUpdates
    }

    func check() { controller?.checkForUpdates(nil) }

    // The app is always in the background, so an update found on a scheduled check waits behind the other windows
    // instead of interrupting. This tells Sparkle that is intended.
    var supportsGentleScheduledUpdateReminders: Bool { true }
}

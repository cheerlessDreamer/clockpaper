import Foundation

/// Which clock each display shows. A display follows the shared clock until it is given one of its own.
/// Displays are identified by a lasting ID, so a choice survives restarts and unplugging.
struct ClockChoices {
    private static let sharedKey = "clock"
    private static let ownKey = "clockByDisplay"

    private let defaults: UserDefaults
    private var shared: String?
    private var own: [String: String]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        shared = defaults.string(forKey: Self.sharedKey)
        own = defaults.dictionary(forKey: Self.ownKey) as? [String: String] ?? [:]
    }

    /// nil if nothing has been chosen yet.
    func clockID(for display: String) -> String? { own[display] ?? shared }

    mutating func choose(_ clockID: String, for display: String) {
        own[display] = clockID
        save()
    }

    /// Every display, including any that are unplugged or new.
    mutating func chooseForAll(_ clockID: String) {
        shared = clockID
        own = [:]
        save()
    }

    /// The only display connected. New displays will follow it, but unplugged ones keep a clock of their own.
    mutating func chooseForOnly(_ clockID: String, display: String) {
        shared = clockID
        own[display] = nil
        save()
    }

    /// An automatic change: a display following the shared clock goes on following it.
    mutating func change(to clockID: String, for display: String) {
        if own[display] != nil { own[display] = clockID } else { shared = clockID }
        save()
    }

    private func save() {
        defaults.set(shared, forKey: Self.sharedKey)
        defaults.set(own, forKey: Self.ownKey)
    }
}

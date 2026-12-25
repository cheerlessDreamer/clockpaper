import AppKit

extension Bundle {
    var version: String { object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
}

enum Feedback {
    static let address = "hello@clockpaper.app"

    /// The versions are in the text, so the sender can see them and take them out.
    static var email: URL? {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        var email = URLComponents()
        email.scheme = "mailto"
        email.path = address
        email.queryItems = [
            URLQueryItem(name: "subject", value: "Clockpaper feedback"),
            URLQueryItem(name: "body", value: "\n\n\nClockpaper \(Bundle.main.version), macOS "
                + "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"),
        ]
        return email.url
    }

    static func write() {
        guard let email, NSWorkspace.shared.open(email) else { return NSSound.beep() }
    }
}

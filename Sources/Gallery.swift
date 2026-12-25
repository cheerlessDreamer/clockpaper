import AppKit

/// One bundled timepiece. Its page lives at Clocks/<id>/index.html. An id such as "aw20?plain" is a variation
/// drawn by the same page, which reads the part after the "?" from its address.
struct Clock: Decodable, Equatable {
    /// The groups in the settings window, in the order they are shown.
    enum Kind: String, Decodable, CaseIterable {
        case desk, wrist, wall

        var title: String {
            switch self {
            case .desk: return "Desk clocks"
            case .wrist: return "Wristwatches"
            case .wall: return "Wall clocks"
            }
        }
    }

    let id: String
    let name: String
    let kind: Kind
    var variant: String?
    var barometer: Bool?

    /// Tells variations apart in the menu. The name on the desktop is always just the model.
    var title: String { variant.map { "\(name), \($0)" } ?? name }
}

/// The fixed set of clocks shipped inside the app, in the order listed in Clocks/clocks.json.
struct Gallery {
    let clocks: [Clock]
    private let root: URL

    init(root: URL) throws {
        self.root = root
        clocks = try JSONDecoder().decode(
            [Clock].self, from: Data(contentsOf: root.appendingPathComponent("clocks.json")))
        guard !clocks.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
    }

    func page(for clock: Clock) -> URL {
        let parts = clock.id.split(separator: "?", maxSplits: 1).map(String.init)
        let file = root.appendingPathComponent(parts[0]).appendingPathComponent("index.html")
        // The bundle's address is relative, so resolve it: without its base it is no longer a file address.
        guard parts.count == 2, var address = URLComponents(url: file, resolvingAgainstBaseURL: true) else { return file }
        address.query = parts[1]
        return address.url ?? file
    }

    /// The small drawings for the settings window, made by Tools/art.sh.
    func drawing(for clock: Clock) -> (light: NSImage?, dark: NSImage?) {
        let parts = clock.id.split(separator: "?").map(String.init)
        func image(_ look: String) -> NSImage? {
            let name = (["drawing"] + parts.dropFirst() + [look]).joined(separator: "-")
            return NSImage(contentsOf: root.appendingPathComponent(parts[0]).appendingPathComponent(name + ".png"))
        }
        return (image("light"), image("dark"))
    }

    /// Falls back to the first clock if nothing is saved or the saved clock is no longer bundled.
    func clock(id: String?) -> Clock {
        clocks.first { $0.id == id } ?? clocks[0]
    }
}

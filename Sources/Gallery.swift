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

    /// The small drawing for the settings window: a simple outline made for that size, not a picture of the page.
    /// The files are in light colours. The dark ones are the same drawings with the pages' dark ink, paper and second hand.
    func drawing(for clock: Clock) -> (light: NSImage?, dark: NSImage?) {
        let parts = clock.id.split(separator: "?").map(String.init)
        let name = (["drawing"] + parts.dropFirst()).joined(separator: "-") + ".svg"
        let file = root.appendingPathComponent(parts[0]).appendingPathComponent(name)
        guard let light = try? String(contentsOf: file, encoding: .utf8) else { return (nil, nil) }
        let dark = light
            .replacingOccurrences(of: "#1d1d1b", with: "#f4f4f1")
            .replacingOccurrences(of: "#ece7de", with: "#141413")
            .replacingOccurrences(of: "#ed8008", with: "#f6b40e")
        return (NSImage(data: Data(light.utf8)), NSImage(data: Data(dark.utf8)))
    }

    /// Falls back to the first clock if nothing is saved or the saved clock is no longer bundled.
    func clock(id: String?) -> Clock {
        clocks.first { $0.id == id } ?? clocks[0]
    }
}

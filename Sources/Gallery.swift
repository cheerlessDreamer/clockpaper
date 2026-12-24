import Foundation

/// One bundled timepiece. Its page lives at Clocks/<id>/index.html. An id such as "aw20?plain" is a variation
/// drawn by the same page, which reads the part after the "?" from its address.
struct Clock: Decodable, Equatable {
    let id: String
    let name: String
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

    /// Falls back to the first clock if nothing is saved or the saved clock is no longer bundled.
    func clock(id: String?) -> Clock {
        clocks.first { $0.id == id } ?? clocks[0]
    }
}

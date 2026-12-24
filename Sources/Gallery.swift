import Foundation

/// One bundled timepiece. Its page lives at Clocks/<id>/index.html.
struct Clock: Decodable, Equatable {
    let id: String
    let name: String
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
        root.appendingPathComponent(clock.id).appendingPathComponent("index.html")
    }

    /// Falls back to the first clock if nothing is saved or the saved clock is no longer bundled.
    func clock(id: String?) -> Clock {
        clocks.first { $0.id == id } ?? clocks[0]
    }
}

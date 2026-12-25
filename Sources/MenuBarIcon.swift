import AppKit

enum MenuBarIcon: String, CaseIterable {
    case off, colour, monochrome

    var title: String { rawValue.capitalized }

    /// A small AB 1. It is a template, so macOS colours it to suit the menu bar. A template can't hold a colour of its
    /// own, so SecondHand goes on top. In monochrome the second hand is part of the picture, and thinner to set it apart.
    var image: NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { [self] frame in
            NSColor.black.set()
            let body = NSBezierPath(roundedRect: frame.insetBy(dx: 1.5, dy: 1.5), xRadius: 2.5, yRadius: 2.5)
            body.lineWidth = 1
            body.stroke()
            hand(in: frame, at: 304.8, length: 4.4, width: 1.9).stroke()
            hand(in: frame, at: 57.6, length: 5.8, width: 1.4).stroke()
            if self == .monochrome { hand(in: frame, at: 216, length: 6.5, width: 0.75).stroke() }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Clockpaper settings"
        return image
    }
}

/// Lies over the menu bar button and lets clicks through to it.
final class SecondHand: NSView {
    // As on the clocks: orange on light, yellow on dark. The menu bar follows the picture behind it, not the system setting.
    private static let colour = NSColor(name: nil) {
        $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0xf6 / 255, green: 0xb4 / 255, blue: 0x0e / 255, alpha: 1)
            : NSColor(srgbRed: 0xed / 255, green: 0x80 / 255, blue: 0x08 / 255, alpha: 1)
    }

    /// The same size and place as the button's picture.
    init(centredIn button: NSView) {
        super.init(frame: NSRect(x: (button.bounds.width - 18) / 2, y: (button.bounds.height - 18) / 2, width: 18, height: 18))
        autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func draw(_ dirtyRect: NSRect) {
        Self.colour.set()
        hand(in: bounds, at: 216, length: 6, width: 1).stroke()
        NSBezierPath(ovalIn: NSRect(x: bounds.midX - 1.6, y: bounds.midY - 1.6, width: 3.2, height: 3.2)).fill()
    }

    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// A line from the middle, at an angle in degrees clockwise from twelve.
private func hand(in frame: NSRect, at angle: Double, length: Double, width: Double) -> NSBezierPath {
    let path = NSBezierPath(), radians = angle * .pi / 180
    path.lineWidth = width
    path.move(to: NSPoint(x: frame.midX, y: frame.midY))
    path.line(to: NSPoint(x: frame.midX + length * sin(radians), y: frame.midY + length * cos(radians)))
    return path
}

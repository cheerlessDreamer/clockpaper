// Makes the small drawings for the settings window from the clock pages, all showing 10:09.
// Run Tools/art.sh after changing how a clock looks.
import AppKit
import WebKit

struct Entry: Decodable { let id: String }

let clocks = URL(fileURLWithPath: CommandLine.arguments[1])
let entries = try! JSONDecoder().decode([Entry].self, from: Data(contentsOf: clocks.appendingPathComponent("clocks.json")))
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

final class Loader: NSObject, WKNavigationDelegate {
    var done = false
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done = true }
}
func wait(_ seconds: Double, until done: () -> Bool = { false }) {
    let end = Date().addingTimeInterval(seconds)
    while !done() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
}

let output = CGSize(width: 360, height: 300)    // shown at half this size, so sharp on a Retina display
for entry in entries {
    let parts = entry.id.split(separator: "?").map(String.init)
    let folder = clocks.appendingPathComponent(parts[0])
    let isWide = parts[0] == "abw21", isWatch = parts[0].hasPrefix("aw") || parts[0] == "dw20"
    let page = isWide ? CGSize(width: 960, height: 800) : CGSize(width: 720, height: 600)
    for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
        let config = WKWebViewConfiguration()
        // A fixed time, lines that survive being made small, and straps that fade out before the edge.
        config.userContentController.addUserScript(WKUserScript(source: """
            const Real = Date;
            Date = class extends Real { constructor(...a) { a.length ? super(...a) : super(2026, 9, 9, 10, 9, 36, 450); } };
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.addUserScript(WKUserScript(source: """
            const style = document.createElement("style");
            style.textContent = ".line,#Body path,.ab-rim,.ab-wall-inner,#Alarm>*{stroke-width:\(isWide ? 4 : 3)px!important}" +
                "\(isWatch ? "body{-webkit-mask-image:linear-gradient(transparent 2%,#000 16%,#000 84%,transparent 98%)}" : "")";
            document.head.append(style);
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let web = WKWebView(frame: CGRect(origin: .zero, size: page), configuration: config)
        let window = NSWindow(contentRect: web.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        window.appearance = NSAppearance(named: look)
        window.contentView = web
        window.orderBack(nil)
        let loader = Loader()
        web.navigationDelegate = loader
        var address = URLComponents(url: folder.appendingPathComponent("index.html"), resolvingAgainstBaseURL: true)!
        address.query = parts.count > 1 ? parts[1] : nil
        web.loadFileURL(address.url!, allowingReadAccessTo: clocks)
        wait(5) { loader.done }
        wait(0.3)
        web.evaluateJavaScript("window.showPressure?.(1016, 1009)")
        wait(0.5)

        var image: NSImage?
        let setup = WKSnapshotConfiguration()
        setup.snapshotWidth = NSNumber(value: Double(page.width))
        web.takeSnapshot(with: setup) { result, _ in image = result }
        wait(5) { image != nil }
        guard let image else { fatalError("No picture of \(entry.id)") }

        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(output.width), pixelsHigh: Int(output.height), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current!.imageInterpolation = .high
        image.draw(in: CGRect(origin: .zero, size: output))
        NSGraphicsContext.current!.flushGraphics()
        let file = (["drawing"] + parts.dropFirst() + [name]).joined(separator: "-") + ".png"
        try! bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(file))
        window.close()
    }
}

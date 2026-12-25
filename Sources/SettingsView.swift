import SwiftUI

/// The settings window's two tabs, which sit in its title bar.
final class SettingsTabs: NSObject, ObservableObject, NSToolbarDelegate {
    enum Tab: Int, CaseIterable {
        case clocks, options
        var title: String { self == .clocks ? "Clocks" : "Options" }
    }

    @Published private(set) var selected = Tab.clocks
    private static let item = NSToolbarItem.Identifier("tabs")

    func makeToolbar() -> NSToolbar {
        let toolbar = NSToolbar(identifier: "settings")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.centeredItemIdentifiers = [Self.item]
        return toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [Self.item] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [Self.item] }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar: Bool
    ) -> NSToolbarItem? {
        let titles = Tab.allCases.map(\.title)
        let group = NSToolbarItemGroup(
            itemIdentifier: identifier, titles: titles, selectionMode: .selectOne, labels: titles,
            target: self, action: #selector(select))
        group.controlRepresentation = .expanded
        group.selectedIndex = selected.rawValue
        return group
    }

    @objc private func select(_ group: NSToolbarItemGroup) {
        selected = Tab(rawValue: group.selectedIndex) ?? .clocks
    }
}

/// The gallery, with everything that is seldom changed on a tab of its own.
struct SettingsView: View {
    @ObservedObject var wallpaper: Wallpaper
    @ObservedObject var updates: Updates
    @ObservedObject var tabs: SettingsTabs
    @State private var chosenDisplay: String?    // nil is all displays

    // Unplugging the chosen display falls back to all of them.
    private var display: String? { wallpaper.displays.contains { $0.id == chosenDisplay } ? chosenDisplay : nil }

    // The gallery stays in place behind the options, so the window keeps its size.
    var body: some View {
        let showsClocks = tabs.selected == .clocks
        clocks
            .opacity(showsClocks ? 1 : 0)
            .disabled(!showsClocks)
            .accessibilityHidden(!showsClocks)
            .overlay { if !showsClocks { options } }
            .fixedSize()
    }

    private var clocks: some View {
        VStack(spacing: 20) {
            if wallpaper.displays.count > 1 { displayPicker }
            ForEach(Clock.Kind.allCases, id: \.self) { kind in
                VStack(alignment: .leading, spacing: 10) {
                    Text(kind.title).font(.headline).accessibilityAddTraits(.isHeader)
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.fixed(ClockTile.size.width), spacing: 14), count: 5),
                        alignment: .leading, spacing: 14
                    ) {
                        ForEach(wallpaper.gallery.clocks.filter { $0.kind == kind }, id: \.id, content: tile)
                    }
                }
            }
            if wallpaper.isLocationBlocked { locationNote }
        }
        .padding(24)
    }

    private func tile(_ clock: Clock) -> some View {
        ClockTile(
            clock: clock, drawing: wallpaper.gallery.drawing(for: clock),
            isSelected: wallpaper.isShowing(clock, on: display)
        ) { wallpaper.show(clock, on: display) }
        .overlay(alignment: .topTrailing) { if clock.barometer == true { BarometerInfo() } }
    }

    private var displayPicker: some View {
        let picker = Picker("Display", selection: Binding(get: { display }, set: { chosenDisplay = $0 })) {
            Text("All Displays").tag(String?.none)
            ForEach(wallpaper.displays) { Text($0.name).tag(String?.some($0.id)) }
        }
        .labelsHidden()
        .fixedSize()
        return Group {
            if wallpaper.displays.count > 3 { picker.pickerStyle(.menu) } else { picker.pickerStyle(.segmented) }
        }
    }

    private var locationNote: some View {
        HStack {
            Text("The barometer needs your location.")
                .foregroundStyle(.secondary)
            Spacer()
            Button("Location Settings…") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    private var options: some View {
        VStack(spacing: 0) {
            Form {
                Section("Look") {
                    Picker("Appearance", selection: $wallpaper.appearance) {
                        ForEach(Appearance.allCases, id: \.self) { Text($0.title) }
                    }
                    Picker("Size", selection: $wallpaper.size) {
                        ForEach(ClockSize.allCases, id: \.self) { Text($0.title) }
                    }
                    .help("A clock that wouldn’t fit on a display is made as large as fits.")
                    Toggle("Show name", isOn: $wallpaper.showsName)
                }
                Section("Behaviour") {
                    Picker("Change clock", selection: $wallpaper.changeInterval) {
                        ForEach(ChangeInterval.allCases, id: \.self) { Text($0.title) }
                    }
                    Toggle("Show wallpaper", isOn: $wallpaper.isVisible)
                    Picker("Menu bar icon", selection: $wallpaper.menuBarIcon) {
                        ForEach(MenuBarIcon.allCases, id: \.self) { Text($0.title) }
                    }
                        .help("Click the icon to open this window.")
                    Toggle("Launch at login", isOn: Binding(
                        get: { wallpaper.launchesAtLogin }, set: wallpaper.setLaunchesAtLogin))
                    if updates.isAvailable {
                        Toggle("Check for updates automatically", isOn: $updates.checksAutomatically)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(width: 560)
            VStack(spacing: 4) {
                Text("An unofficial tribute to the clocks of Dietrich Lubs and Dieter Rams.")
                Text("Made by [Danny Taylor](https://dannytaylor.io). [See it on GitHub](https://github.com/cheerlessDreamer/clockpaper)")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.bottom, 16)
            HStack {
                if updates.isAvailable {
                    Button("Check for Updates…", action: updates.check).disabled(!updates.canCheck)
                }
                Button("Send Feedback…", action: Feedback.write)
                    .help("Writes an email to \(Feedback.address).")
                Text("Version \(Bundle.main.version)")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Quit Clockpaper") { NSApp.terminate(nil) }
                    .help("Quits and removes the wallpaper. Closing this window leaves it running.")
            }
            .padding([.horizontal, .bottom], 24)
        }
    }
}

/// Explains on hover why the barometer asks for a location. A click works too, for the keyboard and VoiceOver.
private struct BarometerInfo: View {
    @State private var isShown = false

    var body: some View {
        Button { isShown = true } label: {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
                .padding(8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isShown = $0 }
        .accessibilityLabel("About the barometer and your location")
        .popover(isPresented: $isShown, arrowEdge: .top) {
            Text("""
                The barometer shows the air pressure where you are, so it needs your location. Only a rough position, \
                to about 10 km, is sent to the Open-Meteo weather service, and only while this clock is showing.

                Until you allow it, “Change clock” skips this one.
                """)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 270, alignment: .leading)
                .padding(14)
        }
    }
}

private struct ClockTile: View {
    static let size = CGSize(width: 144, height: 120)

    let clock: Clock
    let drawing: (light: NSImage?, dark: NSImage?)
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(nsImage: (colorScheme == .dark ? drawing.dark : drawing.light) ?? NSImage())
                    .resizable()
                    .frame(width: Self.size.width, height: Self.size.height)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(
                        Color.primary.opacity(isSelected ? 0.9 : isHovered ? 0.35 : 0.12), lineWidth: isSelected ? 2 : 1))
                Text(clock.title)
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(clock.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 10, style: .continuous) }
}

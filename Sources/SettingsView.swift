import SwiftUI

/// The gallery and the few settings there are.
struct SettingsView: View {
    @ObservedObject var wallpaper: Wallpaper
    @State private var chosenDisplay: String?    // nil is all displays

    // Unplugging the chosen display falls back to all of them.
    private var display: String? { wallpaper.displays.contains { $0.id == chosenDisplay } ? chosenDisplay : nil }

    var body: some View {
        VStack(spacing: 20) {
            if wallpaper.displays.count > 1 { displayPicker }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(180), spacing: 16), count: 3), spacing: 14) {
                ForEach(wallpaper.gallery.clocks, id: \.id) { clock in
                    ClockTile(
                        clock: clock, drawing: wallpaper.gallery.drawing(for: clock),
                        isSelected: wallpaper.isShowing(clock, on: display)
                    ) { wallpaper.show(clock, on: display) }
                    .overlay(alignment: .topTrailing) { if clock.barometer == true { BarometerInfo() } }
                }
            }
            if wallpaper.isLocationBlocked { locationNote }
            Divider()
            controls
        }
        .padding(24)
        .fixedSize()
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
            Text("The barometer needs your location to show the air pressure.")
                .foregroundStyle(.secondary)
            Spacer()
            Button("Location Settings…") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            HStack {
                Picker("Appearance", selection: $wallpaper.appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.title) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
                Spacer()
                Picker("Change clock", selection: $wallpaper.changeInterval) {
                    ForEach(ChangeInterval.allCases, id: \.self) { Text($0.title) }
                }
                .fixedSize()
            }
            HStack {
                Picker("Size", selection: $wallpaper.size) {
                    ForEach(ClockSize.allCases, id: \.self) { Text($0.title) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .help("A clock that wouldn’t fit on a display is made as large as fits.")
                Spacer()
            }
            HStack(spacing: 18) {
                Toggle("Show wallpaper", isOn: $wallpaper.isVisible)
                Toggle("Show name", isOn: $wallpaper.showsName)
                Toggle("Launch at login", isOn: Binding(
                    get: { wallpaper.launchesAtLogin }, set: wallpaper.setLaunchesAtLogin))
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .help("Quits and removes the wallpaper. Closing this window leaves it running.")
            }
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
                    .frame(width: 180, height: 150)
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

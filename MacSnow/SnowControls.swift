import AppKit
import SwiftUI

enum SnowControlPanel: String, CaseIterable {
    case effects = "Effects"
    case wallpapers = "Wallpapers"
    case settings = "Settings"

    var icon: String {
        switch self {
        case .effects: "sparkles"
        case .wallpapers: "photo"
        case .settings: "slider.horizontal.3"
        }
    }
}

private let midnight = Color(red: 0.048, green: 0.083, blue: 0.13)
private let aurora = Color(red: 0.50, green: 0.92, blue: 0.83)
private let mist = Color(red: 0.70, green: 0.76, blue: 0.82)

struct SnowControls: View {
    @ObservedObject var settings: SnowSettings
    @ObservedObject private var wallpapers = WinterWallpapers.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            header
            navigation
            Group {
                switch settings.controlPanel {
                case .effects:
                    VStack(spacing: 16) {
                        weatherCard
                        effects
                    }
                case .wallpapers: wallpaperPicker
                case .settings: options
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, minHeight: 408, alignment: .top)
            rule
            footer
        }
        .frame(width: 392)
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.white)
        .background(midnight)
        .tint(aurora)
        .preferredColorScheme(.dark)
    }

    private var rule: some View {
        Rectangle().fill(.white.opacity(0.10)).frame(height: 1)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "snowflake")
                    .font(.system(size: 23, weight: .light))
                    .foregroundStyle(aurora)
                    .accessibilityHidden(true)
                Text("MacSnow")
                    .font(.system(size: 29, weight: .semibold, design: .serif))
            }
            HStack(spacing: 8) {
                Toggle("Desktop snowfall", isOn: $settings.enabled)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
                Text(settings.enabled ? "Snowfall on" : "Snowfall paused")
                    .foregroundStyle(.white.opacity(0.92))
            }
        }
        .padding(.leading, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 102)
        .background {
            GeometryReader { bounds in
                if let art = wallpapers.preview(for: .winterAurora) {
                    Image(nsImage: art)
                        .resizable().scaledToFill()
                        .offset(y: bounds.size.height * 0.29)
                        .frame(width: bounds.size.width, height: bounds.size.height, alignment: .bottom)
                        .clipped()
                }
                LinearGradient(colors: [midnight, midnight.opacity(0.72), .clear],
                               startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.clear, midnight.opacity(0.85)],
                               startPoint: UnitPoint(x: 0.5, y: 0.72), endPoint: .bottom)
            }
            .accessibilityHidden(true)
        }
    }

    private var navigation: some View {
        HStack(spacing: 0) {
            ForEach(SnowControlPanel.allCases, id: \.self) { panel in
                let selected = panel == settings.controlPanel
                Button {
                    withAnimation(reduceMotion || settings.quietMotion ? nil : .easeOut(duration: 0.14)) {
                        settings.controlPanel = panel
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: panel.icon)
                        Text(panel.rawValue)
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selected ? aurora : mist)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .contentShape(Rectangle())
                    .overlay(alignment: .bottom) {
                        Capsule().fill(selected ? aurora : .clear).frame(height: 2).padding(.horizontal, 10)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 10)
        .background(alignment: .bottom) { rule }
    }

    private var weatherCard: some View {
        VStack(spacing: 9) {
            snowSlider("Snow intensity", icon: "snowflake", value: $settings.intensity)
            snowSlider("Wind speed", icon: "wind", value: $settings.wind)
            rule.padding(.vertical, 2)
            HStack {
                rowLabel("Direction", icon: "arrow.left.arrow.right")
                Picker("Snow direction", selection: $settings.direction) {
                    Text("Left → Right").tag(SnowDirection.right)
                    Text("Right → Left").tag(SnowDirection.left)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                rowLabel("Snow layer", icon: "square.2.layers.3d")
                Picker("Snow relative to windows", selection: $settings.layer) {
                    Text("In front").tag(SnowLayer.front)
                    Text("Behind").tag(SnowLayer.behind)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .padding(14)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.09)) }
    }

    private func rowLabel(_ title: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(aurora).frame(width: 16)
            Text(title)
        }
        .frame(width: 114, alignment: .leading)
        .accessibilityHidden(true)
    }

    private func snowSlider(_ title: String, icon: String, value: Binding<Double>) -> some View {
        HStack(spacing: 8) {
            rowLabel(title, icon: icon)
            Slider(value: value, in: 0...1) { Text(title) }
            Text(value.wrappedValue, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit().foregroundStyle(aurora)
                .frame(width: 38, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .frame(height: 21)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .bold))
            .tracking(1.3)
            .foregroundStyle(mist)
            .accessibilityAddTraits(.isHeader)
    }

    private var effects: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("Winter effects")
            VStack(spacing: 7) {
                HStack(spacing: 8) {
                    effect("Build snowman", icon: nil, action: .snowman)
                    effect("Place a tree", icon: "tree.fill", action: .tree)
                }
                HStack(spacing: 8) {
                    effect("Ride gondola", icon: "cablecar.fill", action: .gondola)
                    effect("Santa delivery", icon: "gift.fill", action: .delivery)
                }
                HStack(spacing: 8) {
                    effect("Plow the Dock", icon: "truck.box.fill", action: .plow)
                    effect("Shake off snow", icon: "sparkles", action: .shake)
                }
                effect("Add snowball", icon: "circle.fill", action: .snowball)
            }
            .disabled(!settings.enabled)
            Text(settings.enabled ? "Drag three snowballs together to build a snowman." :
                    "Turn on snowfall to use winter effects.")
                .font(.system(size: 11)).foregroundStyle(mist)
        }
    }

    private func effect(_ title: String, icon: String?, action: SnowAction) -> some View {
        Button { SnowDesktop.shared.perform(action) } label: {
            HStack(spacing: 9) {
                Group {
                    if let icon {
                        Image(systemName: icon)
                    } else {
                        Text("☃︎").font(.system(size: 16)).accessibilityHidden(true)
                    }
                }
                .foregroundStyle(aurora)
                .frame(width: 18)
                Text(title)
                Spacer(minLength: 0)
                if action == .snowball {
                    Image(systemName: "plus").foregroundStyle(aurora)
                }
            }
        }
        .buttonStyle(SnowEffectButtonStyle())
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Ambience")
            VStack(spacing: 0) {
                option("Holiday string lights", icon: "lightbulb", value: $settings.holidayLights)
                rule
                option("Automatic Dock gifts", icon: "gift", value: $settings.automaticGifts)
                rule
                option("Reduce animation", icon: "moon", value: $settings.quietMotion)
            }
            .padding(.horizontal, 13)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))
            sectionTitle("Desktop snow").padding(.top, 8)
            VStack(spacing: 0) {
                option("Cursor wind", icon: "cursorarrow.motionlines", value: $settings.cursorWind)
                    .help("Move the pointer to push nearby snow. Faster swipes create a stronger gust.")
                snowSlider("Gust strength", icon: "wind", value: $settings.cursorStrength)
                    .labelsHidden()
                    .controlSize(.small)
                    .padding(.bottom, 7)
                    .disabled(!settings.cursorWind)
                    .opacity(settings.cursorWind ? 1 : 0.5)
                rule
                option("Snow on windows", icon: "macwindow", value: $settings.windowSnow)
                rule
                option("Snow on Dock", icon: "dock.rectangle", value: $settings.dockSnow)
                rule
                option("Shake snow off windows", icon: "arrow.left.arrow.right", value: $settings.shakeWindows)
                    .disabled(!settings.windowSnow)
                    .opacity(settings.windowSnow ? 1 : 0.5)
            }
            .padding(.horizontal, 13)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))
            Text("Drag a window by its title bar and flick it back and forth.")
                .font(.system(size: 11)).foregroundStyle(mist)
        }
    }

    private func option(_ title: String, icon: String, value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(aurora).frame(width: 18)
                Text(title)
                Spacer()
            }
        }
        .toggleStyle(.switch).controlSize(.small)
        .frame(height: 34)
    }

    private var wallpaperPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionTitle("Winter wallpapers")
                Spacer()
                if wallpapers.selection != nil {
                    Button { wallpapers.restore() } label: {
                        Label("Restore original", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(.plain).foregroundStyle(aurora)
                }
            }
            .frame(height: 18)
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(WinterWallpaper.allCases) { wallpaper in
                        wallpaperTile(wallpaper)
                    }
                }
                .padding(.horizontal, 2)
            }
            .frame(height: 322)
            .accessibilityLabel("Winter wallpapers")
            Text(settings.enabled ? "Shown on all desktops while MacSnow is on." : "Turns on with MacSnow.")
                .font(.system(size: 11)).foregroundStyle(mist)
        }
    }

    private func wallpaperTile(_ wallpaper: WinterWallpaper) -> some View {
        let selected = wallpapers.selection == wallpaper
        return Button { wallpapers.apply(wallpaper) } label: {
            ZStack(alignment: .bottomLeading) {
                Color.white.opacity(0.08)
                if let image = wallpapers.preview(for: wallpaper) {
                    Image(nsImage: image)
                        .resizable().scaledToFill()
                        .frame(width: 166, height: 98)
                        .clipped()
                        .accessibilityHidden(true)
                }
                LinearGradient(colors: [.clear, .black.opacity(0.82)],
                               startPoint: .center, endPoint: .bottom)
                Text(wallpaper.title)
                    .font(.system(size: 11, weight: .semibold))
                    .padding(10)
            }
            .frame(width: 166, height: 98)
            .clipShape(RoundedRectangle(cornerRadius: 11))
            .overlay {
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(selected ? aurora : .white.opacity(0.15), lineWidth: selected ? 2 : 1)
            }
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(midnight, aurora)
                        .font(.system(size: 18))
                        .padding(8)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: "music.note").foregroundStyle(settings.ambientMusic ? aurora : mist)
            Text("Winter music")
            Toggle("Winter music", isOn: $settings.ambientMusic)
                .labelsHidden().toggleStyle(.switch).controlSize(.mini)
            Spacer()
            Button { NSApp.terminate(nil) } label: {
                Label("Quit MacSnow", systemImage: "power")
            }
            .buttonStyle(.plain)
            .foregroundStyle(mist)
        }
        .font(.system(size: 11, weight: .medium))
        .padding(.horizontal, 20)
        .frame(height: 43)
    }
}

private struct SnowEffectButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    private var hover = State(initialValue: false)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            .background {
                RoundedRectangle(cornerRadius: 9)
                    .fill(configuration.isPressed ? aurora.opacity(0.24) :
                            hover.wrappedValue && isEnabled ? aurora.opacity(0.14) : .white.opacity(0.07))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(hover.wrappedValue && isEnabled ? aurora.opacity(0.5) : .white.opacity(0.08))
            }
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: 9))
            .onHover { hover.wrappedValue = $0 }
    }
}

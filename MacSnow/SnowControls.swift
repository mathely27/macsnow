import AppKit
import SwiftUI

enum SnowControlPanel: String, CaseIterable {
    case effects = "Effects"
    case wallpapers = "Wallpapers"
    case settings = "Settings"
}

struct SnowControls: View {
    @ObservedObject var settings: SnowSettings
    @ObservedObject private var wallpapers = WinterWallpapers.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let ink = Color(red: 0.08, green: 0.12, blue: 0.24)
    private let ice = Color(red: 0.56, green: 0.94, blue: 0.94)

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            header
            navigation
            Group {
                switch settings.controlPanel {
                case .effects:
                    weatherCard
                    effects
                case .wallpapers:
                    wallpaperPicker
                case .settings:
                    options
                }
            }
            .transition(panelTransition)
            footer
        }
        .padding(16)
        .frame(width: 362)
        .foregroundStyle(.white)
        .background {
            ZStack(alignment: .top) {
                LinearGradient(
                    colors: [Color(red: 0.10, green: 0.30, blue: 0.35), ink, Color(red: 0.12, green: 0.09, blue: 0.22)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                MenuSnow(animated: settings.enabled && !settings.quietMotion && !reduceMotion)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .mask {
                        LinearGradient(colors: [.white, .white.opacity(0.30), .clear],
                                       startPoint: .top, endPoint: .bottom)
                    }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var panelTransition: AnyTransition {
        reduceMotion || settings.quietMotion ? .opacity : .opacity.combined(with: .offset(y: 5))
    }

    private var header: some View {
        HStack(spacing: 11) {
            Image(systemName: "snowflake")
                .font(.system(size: 23, weight: .medium))
                .foregroundStyle(ice)
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 13))
                .overlay {
                    RoundedRectangle(cornerRadius: 13).strokeBorder(ice.opacity(0.35))
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("MacSnow").font(.system(size: 25, weight: .semibold, design: .rounded))
                Text(settings.enabled ? "Snowfall on" : "Snowfall paused")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ice.opacity(0.87))
            }
            Spacer()
            Toggle("Desktop snowfall", isOn: $settings.enabled)
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(ice)
                .controlSize(.small)
        }
    }

    private var weatherCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            snowSlider("Snow intensity", icon: "snowflake", value: $settings.intensity)
            snowSlider("Wind speed", icon: "wind", value: $settings.wind)
            Divider().overlay(.white.opacity(0.05))
            HStack(spacing: 11) {
                Text("Direction").frame(width: 85, alignment: .leading)
                Picker("Snow direction", selection: $settings.direction) {
                    Text("Left → Right").tag(SnowDirection.right)
                    Text("Right → Left").tag(SnowDirection.left)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            HStack(spacing: 11) {
                Text("Snow layer").frame(width: 85, alignment: .leading)
                Picker("Snow relative to application windows", selection: $settings.layer) {
                    Text("In front").tag(SnowLayer.front)
                    Text("Behind").tag(SnowLayer.behind)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
        .font(.system(size: 11, weight: .medium))
        .padding(12)
        .background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.13))
                .allowsHitTesting(false)
        }
    }

    private func snowSlider(_ title: String, icon: String, value: Binding<Double>) -> some View {
        HStack(spacing: 9) {
            Label(title, systemImage: icon)
                .frame(width: 105, alignment: .leading)
                .accessibilityHidden(true)
            Slider(value: value, in: 0...1) { Text(title) }
                .controlSize(.small)
                .tint(ice)
            Text(value.wrappedValue, format: .percent.precision(.fractionLength(0)))
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(ice)
                .frame(width: 31, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }

    private var effects: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Winter effects")
                .font(.system(size: 13, weight: .semibold))
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                effect("Build snowman", icon: "snowman", action: .snowman)
                effect("Place a tree", icon: "tree", action: .tree)
                effect("Ride gondola", icon: "cablecar", action: .gondola)
                effect("Santa delivery", icon: "gift", action: .delivery)
                effect("Plow the Dock", icon: "truck.box", action: .plow)
                effect("Shake off snow", icon: "sparkles", action: .shake)
                effect("Add snowball", icon: "circle.fill", action: .snowball)
            }
            .disabled(!settings.enabled)
            Text("Drag three snowballs together to build a snowman.")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.68))
        }
    }

    private func effect(_ title: String, icon: String, action: SnowAction) -> some View {
        Button {
            SnowDesktop.shared.perform(action)
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 11, weight: .medium))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(SnowEffectButtonStyle(ice: ice))
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Overlay settings").font(.system(size: 13, weight: .semibold))
            Toggle("Holiday string lights", isOn: $settings.holidayLights)
            Toggle("Snow on windows", isOn: $settings.windowSnow)
            Toggle("Snow on Dock", isOn: $settings.dockSnow)
            Toggle("Shake snow by moving windows", isOn: $settings.shakeWindows)
                .disabled(!settings.windowSnow)
            Text("Drag a window by its title bar and flick it back and forth.")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
            Toggle("Reduce animation", isOn: $settings.quietMotion)
        }
        .font(.system(size: 12))
        .toggleStyle(.checkbox)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var navigation: some View {
        Picker("MacSnow panel", selection: $settings.controlPanel) {
            ForEach(SnowControlPanel.allCases, id: \.self) { panel in
                Text(panel.rawValue).tag(panel)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .animation(reduceMotion || settings.quietMotion ? nil : .easeInOut(duration: 0.19),
                   value: settings.controlPanel)
    }

    private var wallpaperPicker: some View {
        VStack(alignment: .leading, spacing: 11) {
            ScrollView {
                LazyVGrid(columns: [GridItem(.fixed(154)), GridItem(.fixed(154))], spacing: 12) {
                    ForEach(WinterWallpaper.allCases) { wallpaper in
                        wallpaperTile(wallpaper)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .frame(height: 328)
            .accessibilityLabel("Winter wallpapers")
            if wallpapers.canRestore {
                Button {
                    wallpapers.restore()
                } label: {
                    Label("Restore previous wallpaper", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(ice)
            }
            if let message = wallpapers.message {
                Text(message).font(.system(size: 11)).foregroundStyle(.orange)
            } else {
                Text("Applies to connected displays.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.63))
            }
        }
        .onAppear { wallpapers.refresh() }
    }

    private func wallpaperTile(_ wallpaper: WinterWallpaper) -> some View {
        let selected = wallpapers.selection == wallpaper
        return Button {
            wallpapers.apply(wallpaper)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                ZStack(alignment: .topTrailing) {
                    if let image = wallpapers.preview(for: wallpaper) {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 154, height: 96)
                            .clipped()
                            .accessibilityHidden(true)
                    }
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.blue)
                            .font(.system(size: 17))
                            .padding(6)
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: 154, height: 96)
                .background(.white.opacity(0.09))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(selected ? ice : .white.opacity(0.11), lineWidth: selected ? 2 : 1)
                }
                Text(wallpaper.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(selected ? ice : .white)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(selected ? "Applied" : "")
    }

    private var footer: some View {
        HStack {
            Spacer()
            Button("Quit MacSnow") { NSApp.terminate(nil) }
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.white.opacity(0.68))
        .buttonStyle(.plain)
        .padding(.top, 2)
    }
}

private struct SnowEffectButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    let ice: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? ice : ice.opacity(0.45))
            .padding(.horizontal, 9)
            .frame(height: 31)
            .background(.white.opacity(configuration.isPressed ? 0.14 : 0.07), in: RoundedRectangle(cornerRadius: 7))
            .opacity(isEnabled ? 1 : 0.6)
            .contentShape(RoundedRectangle(cornerRadius: 7))
    }
}

private struct MenuSnow: View {
    let animated: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animated)) { timeline in
            Canvas { context, size in
                let time = animated ? timeline.date.timeIntervalSinceReferenceDate : 0
                for index in 0..<34 {
                    let speed = Double(8 + (index * 11) % 24)
                    let travel = (time * speed).truncatingRemainder(dividingBy: size.height + 12)
                    let seedX = Double((index * 73) % 139) / 139
                    let seedY = Double((index * 37) % 127) / 127
                    let x = seedX * size.width + sin(time * 0.67 + Double(index)) * Double(2 + index % 8)
                    let y = (seedY * size.height + travel).truncatingRemainder(dividingBy: size.height + 12) - 6
                    let radius = Double(4 + index % 6) * 0.16
                    let frame = CGRect(x: x, y: y, width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: frame), with: .color(.white.opacity(0.17 + Double(index % 9) * 0.031)))
                }
            }
        }
    }
}

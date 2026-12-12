import AppKit
import SwiftUI

struct SnowControls: View {
    @ObservedObject var settings: SnowSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let ink = Color(red: 0.07, green: 0.14, blue: 0.23)
    private let ice = Color(red: 0.58, green: 0.85, blue: 1)

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            header
            weatherCard
            if settings.showOptions {
                options
                    .transition(panelTransition)
            } else {
                effects
                    .transition(panelTransition)
            }
            footer
        }
        .padding(16)
        .frame(width: 342)
        .foregroundStyle(.white)
        .background {
            LinearGradient(
                colors: [Color(red: 0.075, green: 0.15, blue: 0.25), ink, Color(red: 0.04, green: 0.09, blue: 0.15)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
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
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 13))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("MacSnow").font(.system(size: 23, weight: .semibold, design: .rounded))
                Text(settings.enabled ? "Snowfall on" : "Snowfall paused")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ice.opacity(0.87))
            }
            Spacer()
            Toggle("Desktop snowfall", isOn: $settings.enabled)
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(.blue)
                .controlSize(.small)
        }
    }

    private var weatherCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Snowfall").font(.system(size: 13, weight: .semibold))
                Spacer()
                Image(systemName: "wind").foregroundStyle(ice.opacity(0.78))
                    .accessibilityHidden(true)
            }
            Picker("Snowfall intensity", selection: $settings.snowfall) {
                ForEach(Snowfall.allCases) { level in
                    Text(level.rawValue).tag(level)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            HStack(spacing: 10) {
                Text("Wind").font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
                Slider(value: $settings.wind, in: 0...1) { Text("Wind strength") }
                    .controlSize(.small)
                    .tint(ice)
                Text(settings.wind, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .font(.system(size: 10))
                    .foregroundStyle(ice)
                    .frame(width: 30, alignment: .trailing)
                    .accessibilityHidden(true)
            }
        }
        .padding(12)
        .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.09))
                .allowsHitTesting(false)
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
            }
            .disabled(!settings.enabled)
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
            Toggle("Snow on windows", isOn: $settings.windowSnow)
            Toggle("Snow on Dock", isOn: $settings.dockSnow)
            Toggle("Shake snow by moving windows", isOn: $settings.shakeWindows)
                .disabled(!settings.windowSnow)
            Toggle("Reduce animation", isOn: $settings.quietMotion)
        }
        .font(.system(size: 12))
        .toggleStyle(.checkbox)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footer: some View {
        HStack {
            Button {
                withAnimation(reduceMotion || settings.quietMotion ? nil : .easeInOut(duration: 0.19)) {
                    settings.showOptions.toggle()
                }
            } label: {
                Label(settings.showOptions ? "Winter effects" : "Settings", systemImage: settings.showOptions ? "snowflake" : "slider.horizontal.3")
            }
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

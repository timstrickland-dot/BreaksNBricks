#if DEBUG
import GameSession
import SwiftUI

/// Debug builds only: tune the normal playback speed on a
/// device. Long-press the header sign to open it. The value applies at once
/// and is remembered on the device; fast-forward stays 4x whatever it is.
enum DebugPlaybackSpeed {
    static let range = 30...90
    private static let key = "debugTicksPerSecond"

    /// The speed chosen, or nil for the default.
    static var stored: Int? {
        let value = UserDefaults.standard.integer(forKey: key)
        return range.contains(value) ? value : nil
    }

    static func store(_ value: Int?) {
        if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
    }
}

/// Debug builds only: tune the drawn ball size, 1.0x to
/// 1.5x of the physics radius. Visual only.
enum DebugBallSize {
    static let range = 1.0...1.5
    private static let key = "debugBallDrawScale"

    static var stored: Double? {
        let value = UserDefaults.standard.double(forKey: key)
        return range.contains(value) ? value : nil
    }

    static func store(_ value: Double?) {
        if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
    }
}

/// Debug builds only: what the fast-forward button
/// does. Remembered on the phone; "End turn" is the default.
enum DebugFastForwardMode {
    private static let key = "debugFastForwardMode"

    static var stored: GameModel.FastForwardMode {
        UserDefaults.standard.string(forKey: key).flatMap(GameModel.FastForwardMode.init(rawValue:)) ?? .endTurn
    }

    static func store(_ mode: GameModel.FastForwardMode) { UserDefaults.standard.set(mode.rawValue, forKey: key) }
}

/// A row of plain buttons with one selected. Used instead of a segmented
/// picker, which ignored quick taps inside the panel's scroll view.
struct ChoiceButtons<Option: Hashable & Identifiable>: View {
    let options: [Option]
    let selection: Option
    let title: (Option) -> String
    let onSelect: (Option) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(options) { option in
                let selected = option == selection
                Button { onSelect(option) } label: {
                    Text(title(option))
                        .font(.subheadline.weight(selected ? .bold : .regular))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.white.opacity(selected ? 0.3 : 0.1), in: .rect(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(selected ? 0.8 : 0), lineWidth: 1.5))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

/// A plain button that shows On or Off. Used instead of a Toggle, which
/// ignored quick taps inside the panel's scroll view like the segmented pickers did.
struct SwitchRow: View {
    let title: String
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack {
                Text(title)
                Spacer()
                Text(isOn ? "On" : "Off")
                    .font(.subheadline.weight(.bold))
                    .frame(width: 56, height: 30)
                    .background(isOn ? Color.green.opacity(0.55) : Color.white.opacity(0.12), in: .capsule)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOn ? "on" : "off")
    }
}

/// The master Feel switch, one switch per part (sound is off
/// by default and separate), and strength sliders for the visual effects and
/// the haptics.
struct FeelControls: View {
    let feel: FeelSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SwitchRow(title: "Feel (master)", isOn: feel.master) { feel.master.toggle() }
            SwitchRow(title: "Visual feedback", isOn: feel.visual) { feel.visual.toggle() }
            SwitchRow(title: "Haptics", isOn: feel.haptics) { feel.haptics.toggle() }
            SwitchRow(title: "Volley speed ramp", isOn: feel.ramp) { feel.ramp.toggle() }
            SwitchRow(title: "Sound (off by default)", isOn: feel.sound) { feel.sound.toggle() }
            strength("Visual strength", value: feel.visualStrength) { feel.visualStrength = $0 }
            strength("Haptic strength", value: feel.hapticStrength) { feel.hapticStrength = $0 }
            Text("The master switch never turns sound on. Strengths apply at once. Ramp changes playback speed only.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func strength(_ title: String, value: Double, set: @escaping (Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(title): \(Int((value * 100).rounded()))%").font(.subheadline.monospacedDigit())
            Slider(value: Binding(get: { value }, set: { set(($0 * 20).rounded() / 20) }), in: 0.1...1, step: 0.05)
        }
        .padding(.top, 6)
    }
}

/// The debug panel: palette, fast-forward mode, playback speed (30 to 90 ticks per second) and drawn ball
/// size (1.0x to 1.5x).
struct DebugSpeedPanel: View {
    let model: GameModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let value = Int(model.session.speed.ticksPerSecond)
        let palette = PaletteSettings.shared
        ScrollView {
        VStack(alignment: .leading, spacing: 18) {
            Text("Palette (debug)").font(.headline)
            ChoiceButtons(options: PaletteChoice.allCases, selection: palette.choice, title: \.title) { palette.choice = $0 }
                .accessibilityIdentifier("debugPalette")
            Text(palette.choice.title).font(.footnote).foregroundStyle(.secondary)
            Divider()
            Text("Fast-forward button (debug)").font(.headline)
            ChoiceButtons(options: GameModel.FastForwardMode.allCases, selection: model.fastForwardMode, title: \.title) {
                model.setFastForwardMode($0)
            }
            .accessibilityIdentifier("debugFastForwardMode")
            Divider()
            Text("Feel (debug)").font(.headline)
            FeelControls(feel: FeelSettings.shared)
            Divider()
            Text("Playback speed (debug)").font(.headline)
            Text("\(value) ticks per second").font(.system(.title2, design: .rounded).monospacedDigit().bold())
                .accessibilityIdentifier("debugSpeedValue")
            Slider(value: Binding(get: { Double(value) }, set: { model.setTicksPerSecond(Int($0.rounded())) }),
                   in: Double(DebugPlaybackSpeed.range.lowerBound)...Double(DebugPlaybackSpeed.range.upperBound), step: 1) {
                Text("Ticks per second")
            } minimumValueLabel: {
                Text("\(DebugPlaybackSpeed.range.lowerBound)")
            } maximumValueLabel: {
                Text("\(DebugPlaybackSpeed.range.upperBound)")
            }
            .accessibilityIdentifier("debugSpeed")
            HStack {
                Button("Default (\(PlaybackSpeed.standard.ticksPerSecond))") { model.setTicksPerSecond(nil) }
                Spacer()
                Button("Done") { dismiss() }.bold()
            }
            Divider()
            Text("Ball size (debug)").font(.headline)
            Text(String(format: "%.2fx", model.ballDrawScale))
                .font(.system(.title2, design: .rounded).monospacedDigit().bold())
                .accessibilityIdentifier("debugBallSizeValue")
            Slider(value: Binding(get: { model.ballDrawScale }, set: { model.setBallDrawScale(($0 * 20).rounded() / 20) }),
                   in: DebugBallSize.range, step: 0.05) {
                Text("Ball size")
            } minimumValueLabel: {
                Text("1.0x")
            } maximumValueLabel: {
                Text("1.5x")
            }
            .accessibilityIdentifier("debugBallSize")
            Button(String(format: "Default (%.2fx)", GameModel.defaultBallDrawScale)) { model.setBallDrawScale(nil) }
            Text("All of these apply at once and are remembered on this phone. In 4x toggle mode fast-forward runs at 4x. Ball size and palette are drawing only.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(24)
        }
        .presentationDetents([.fraction(0.75), .large])
        .preferredColorScheme(.dark)
    }
}
#endif

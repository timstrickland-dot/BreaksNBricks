import AVFoundation
import Observation
import UIKit

/// The game's "feel": feedback on
/// hits, breaks and rings, light haptics, a volley speed ramp and, off by
/// default, quiet sounds. App layer only: nothing here touches BrickCore, the
/// stage files or the replays, and playback rate is the only thing the ramp
/// changes. Each part has its own switch in the debug panel, plus a master
/// switch; sound has to be turned on on its own.
///
/// Remembered on the phone in Debug builds; Release builds use the defaults.
@Observable
final class FeelSettings {
    static let shared = FeelSettings()

    // MARK: Tunable constants

    /// Fastest haptic rate per kind, in seconds between taps, so 100 balls
    /// don't blur into one buzz.
    static let breakHapticInterval: TimeInterval = 0.12
    static let ringHapticInterval: TimeInterval = 0.09
    static let bombHapticInterval: TimeInterval = 0.2
    /// The volley speed ramp: playback starts at normal speed and reaches this
    /// multiple after `rampTicks` ticks of the volley.
    static let rampMaxMultiplier = 2.5
    static let rampTicks = 250
    /// Sound is quiet (0 to 1) and each kind is rate limited.
    static let soundVolume: Float = 0.35
    static let soundInterval: TimeInterval = 0.045
    /// The most hit flashes and break bursts drawn in one frame.
    static let maxHitFlashesPerFrame = 16
    static let maxBurstsPerFrame = 8
    static let maxShardsOnScreen = 160

    // MARK: Switches and strengths

    var master = true { didSet { save() } }
    var visual = true { didSet { save() } }
    var haptics = true { didSet { save() } }
    var ramp = true { didSet { save() } }
    /// Off by default (most players have it muted); the master switch never turns it on.
    var sound = false { didSet { save(); FeelSound.shared.setEnabled(soundOn) } }
    /// 0.1 to 1: how strong the hit flash, break burst and health tick are.
    var visualStrength = 0.8 { didSet { save() } }
    /// 0.1 to 1: how strong the haptic taps are.
    var hapticStrength = 0.8 { didSet { save() } }

    var visualOn: Bool { master && visual }
    var hapticsOn: Bool { master && haptics }
    var rampOn: Bool { master && ramp }
    var soundOn: Bool { master && sound }

    private static let key = "debugFeel"

    private init() {
        #if DEBUG
        if let stored = UserDefaults.standard.dictionary(forKey: Self.key) {
            master = stored["master"] as? Bool ?? master
            visual = stored["visual"] as? Bool ?? visual
            haptics = stored["haptics"] as? Bool ?? haptics
            ramp = stored["ramp"] as? Bool ?? ramp
            sound = stored["sound"] as? Bool ?? sound
            visualStrength = stored["visualStrength"] as? Double ?? visualStrength
            hapticStrength = stored["hapticStrength"] as? Double ?? hapticStrength
        }
        #endif
    }

    private func save() {
        #if DEBUG
        UserDefaults.standard.set([
            "master": master, "visual": visual, "haptics": haptics, "ramp": ramp, "sound": sound,
            "visualStrength": visualStrength, "hapticStrength": hapticStrength,
        ] as [String: Any], forKey: Self.key)
        #endif
    }

    /// Playback speed multiplier at `tick` ticks into a volley: 1 at the start,
    /// rising evenly to `rampMaxMultiplier`.
    func rampMultiplier(atTick tick: Int) -> Double {
        guard rampOn else { return 1 }
        let progress = min(1, Double(max(tick, 0)) / Double(Self.rampTicks))
        return 1 + (Self.rampMaxMultiplier - 1) * progress
    }
}

/// Light taps on breaks, stronger ones for rings and bomb chains, each kind
/// rate limited.
@MainActor
final class FeelHaptics {
    static let shared = FeelHaptics()

    enum Kind { case brickBreak, ring, bomb }

    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private var last: [Int: TimeInterval] = [:]

    func play(_ kind: Kind, strength: Double) {
        guard strength > 0.05 else { return }
        let now = CACurrentMediaTime()
        let (index, interval): (Int, TimeInterval) = switch kind {
        case .brickBreak: (0, FeelSettings.breakHapticInterval)
        case .ring: (1, FeelSettings.ringHapticInterval)
        case .bomb: (2, FeelSettings.bombHapticInterval)
        }
        guard now - (last[index] ?? 0) >= interval else { return }
        last[index] = now
        let s = CGFloat(min(max(strength, 0), 1))
        switch kind {
        case .brickBreak: light.impactOccurred(intensity: s * 0.8)
        case .ring: medium.impactOccurred(intensity: s)
        case .bomb: rigid.impactOccurred(intensity: s)
        }
    }
}

/// A few short, quiet generated tones for hit, break and ring, each in four
/// slightly different pitches. Uses the ambient audio category, so the silent
/// switch is respected and other audio keeps playing.
@MainActor
final class FeelSound {
    static let shared = FeelSound()

    enum Kind: Int, CaseIterable { case hit, brickBreak, ring }

    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private var buffers: [Kind: [AVAudioPCMBuffer]] = [:]
    private var last: [Kind: TimeInterval] = [:]
    private var running = false
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!

    func setEnabled(_ on: Bool) {
        if on { start() } else { stop() }
    }

    func play(_ kind: Kind) {
        guard running, let variants = buffers[kind], let buffer = variants.randomElement() else { return }
        let now = CACurrentMediaTime()
        guard now - (last[kind] ?? 0) >= FeelSettings.soundInterval else { return }
        last[kind] = now
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !player.isPlaying { player.play() }
    }

    private func start() {
        guard !running else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch { return }
        if players.isEmpty {
            for _ in 0..<6 {
                let player = AVAudioPlayerNode()
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: format)
                players.append(player)
            }
            for kind in Kind.allCases {
                buffers[kind] = [0.94, 1.0, 1.06, 1.12].map { makeBuffer(kind, pitch: $0) }
            }
        }
        engine.mainMixerNode.outputVolume = FeelSettings.soundVolume
        do { try engine.start() } catch { return }
        running = true
    }

    private func stop() {
        guard running else { return }
        players.forEach { $0.stop() }
        engine.stop()
        running = false
    }

    /// A short sine burst (two for the ring) with a quick decay.
    private func makeBuffer(_ kind: Kind, pitch: Double) -> AVAudioPCMBuffer {
        let rate = format.sampleRate
        let (seconds, tones): (Double, [(frequency: Double, start: Double)]) = switch kind {
        case .hit: (0.05, [(520, 0)])
        case .brickBreak: (0.11, [(330, 0), (495, 0.02)])
        case .ring: (0.16, [(880, 0), (1320, 0.06)])
        }
        let frames = AVAudioFrameCount(seconds * rate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let samples = buffer.floatChannelData![0]
        for i in 0..<Int(frames) {
            let t = Double(i) / rate
            var value = 0.0
            for tone in tones where t >= tone.start {
                let local = t - tone.start
                value += sin(2 * .pi * tone.frequency * pitch * local) * exp(-local * (kind == .hit ? 70 : 28))
            }
            samples[i] = Float(value / Double(tones.count)) * 0.8
        }
        return buffer
    }
}

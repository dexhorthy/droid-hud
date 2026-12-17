import Foundation

/// A set of notification sounds. Every pack except `.system` and `.silent` is synthesized in code
/// (no audio files, no licensing questions).
public enum SoundPack: String, Codable, CaseIterable, Sendable, Identifiable {
    case system, factory, holo, arcade, glass, grid, silent
    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .system: return "macOS sounds"
        case .factory: return "Factory (minimal)"
        case .holo: return "Holo (sci-fi HUD)"
        case .arcade: return "Arcade (8-bit)"
        case .glass: return "Glass bells"
        case .grid: return "Grid (Tron synth)"
        case .silent: return "Silent"
        }
    }

    public var detail: String {
        switch self {
        case .system: return "Glass, Ping, Hero, Basso and Tink from macOS."
        case .factory: return "Short, quiet wooden taps. Two notes at most."
        case .holo: return "Soft sine and triangle pings with a shimmer."
        case .arcade: return "Square-wave blips and a coin pickup."
        case .glass: return "Bell tones with long, quiet tails."
        case .grid: return "Sawtooth sweeps and a low buzz."
        case .silent: return "No sounds; notifications still appear."
        }
    }

    public var isSynthesized: Bool { self != .system && self != .silent }
}

public enum Waveform: String, Codable, Sendable, CaseIterable {
    case sine, triangle, square, saw, noise
    /// Sine plus an inharmonic partial at 2.76× (a struck bar).
    case bell
}

/// One note in a cue.
public struct Tone: Hashable, Sendable {
    public var frequency: Double
    /// Linear glide target; nil holds the pitch.
    public var glideTo: Double?
    public var start: Double
    public var duration: Double
    public var wave: Waveform
    public var gain: Double
    public var attack: Double
    /// Exponential decay time constant in seconds; larger rings longer.
    public var decay: Double

    public init(_ frequency: Double, glideTo: Double? = nil, at start: Double, for duration: Double, _ wave: Waveform,
                gain: Double = 0.6, attack: Double = 0.004, decay: Double = 0.25) {
        self.frequency = frequency; self.glideTo = glideTo; self.start = start; self.duration = duration
        self.wave = wave; self.gain = gain; self.attack = attack; self.decay = decay
    }

    public var end: Double { start + duration }
}

public enum SoundSynth {
    public static let sampleRate = 44_100
    /// Rendered cues peak here, leaving headroom below full scale.
    public static let peak: Float = 0.85

    /// The notes for a cue in a pack. Empty for `.system` and `.silent`.
    public static func score(_ cue: HUDSound, pack: SoundPack) -> [Tone] {
        switch pack {
        case .system, .silent: return []
        case .factory: return factory(cue)
        case .holo: return holo(cue)
        case .arcade: return arcade(cue)
        case .glass: return glass(cue)
        case .grid: return grid(cue)
        }
    }

    /// Marimba-like taps: a sine with a quiet octave partial and a fast decay, so cues stay out of the way.
    private static func factory(_ cue: HUDSound) -> [Tone] {
        func tap(_ f: Double, at t: Double, gain: Double = 0.55, decay: Double = 0.07) -> [Tone] {
            [Tone(f, at: t, for: decay * 5, .sine, gain: gain, attack: 0.002, decay: decay),
             Tone(f * 4, at: t, for: decay * 2, .sine, gain: gain * 0.12, attack: 0.001, decay: decay * 0.3)]
        }
        switch cue {
        case .chime: return tap(880, at: 0) + tap(1318.5, at: 0.07, decay: 0.09)
        case .alert: return tap(1046.5, at: 0, decay: 0.05) + tap(1046.5, at: 0.13, decay: 0.08)
        case .success: return tap(659.25, at: 0, decay: 0.05) + tap(987.77, at: 0.06, decay: 0.05) + tap(1318.5, at: 0.12, decay: 0.12)
        case .failure: return tap(392, at: 0, decay: 0.08) + tap(329.63, at: 0.11, gain: 0.6, decay: 0.12)
        case .blip: return tap(1975.5, at: 0, gain: 0.4, decay: 0.015)
        }
    }

    private static func holo(_ cue: HUDSound) -> [Tone] {
        switch cue {
        case .chime:
            return [Tone(1318.5, at: 0, for: 0.5, .sine, gain: 0.5, decay: 0.18),
                    Tone(1975.5, at: 0.07, for: 0.6, .sine, gain: 0.45, decay: 0.22)]
        case .alert:
            return [0, 0.16].flatMap { t in
                [Tone(880, at: t, for: 0.13, .triangle, gain: 0.6, decay: 0.08),
                 Tone(1318.5, at: t + 0.06, for: 0.16, .triangle, gain: 0.55, decay: 0.1)]
            }
        case .success:
            return [523.25, 659.25, 783.99, 1046.5].enumerated().map { i, f in
                Tone(f, at: Double(i) * 0.075, for: i == 3 ? 0.7 : 0.22, .triangle, gain: 0.5, decay: i == 3 ? 0.3 : 0.1)
            } + [Tone(2093, at: 0.225, for: 0.6, .sine, gain: 0.15, decay: 0.25)]
        case .failure:
            return [Tone(330, glideTo: 196, at: 0, for: 0.42, .triangle, gain: 0.7, decay: 0.3),
                    Tone(333, glideTo: 198, at: 0, for: 0.42, .square, gain: 0.12, decay: 0.3)]
        case .blip:
            return [Tone(1760, at: 0, for: 0.06, .sine, gain: 0.5, decay: 0.03)]
        }
    }

    private static func arcade(_ cue: HUDSound) -> [Tone] {
        switch cue {
        case .chime:
            return [Tone(987.77, at: 0, for: 0.06, .square, gain: 0.3, attack: 0.001, decay: 1),
                    Tone(1318.5, at: 0.06, for: 0.12, .square, gain: 0.3, attack: 0.001, decay: 0.15)]
        case .alert:
            return (0..<3).flatMap { i -> [Tone] in
                let t = Double(i) * 0.1
                return [Tone(1046.5, at: t, for: 0.05, .square, gain: 0.3, attack: 0.001, decay: 1),
                        Tone(783.99, at: t + 0.05, for: 0.05, .square, gain: 0.3, attack: 0.001, decay: 1)]
            }
        case .success:
            return [Tone(987.77, at: 0, for: 0.08, .square, gain: 0.3, attack: 0.001, decay: 1),
                    Tone(1318.5, at: 0.08, for: 0.32, .square, gain: 0.3, attack: 0.001, decay: 0.18)]
        case .failure:
            return [Tone(392, glideTo: 98, at: 0, for: 0.35, .square, gain: 0.3, attack: 0.001, decay: 0.5),
                    Tone(0, at: 0, for: 0.2, .noise, gain: 0.12, attack: 0.001, decay: 0.08)]
        case .blip:
            return [Tone(1567.98, at: 0, for: 0.035, .square, gain: 0.25, attack: 0.001, decay: 1)]
        }
    }

    private static func glass(_ cue: HUDSound) -> [Tone] {
        switch cue {
        case .chime:
            return [Tone(1046.5, at: 0, for: 1.1, .bell, gain: 0.5, attack: 0.002, decay: 0.4)]
        case .alert:
            return [Tone(1318.5, at: 0, for: 0.8, .bell, gain: 0.5, attack: 0.002, decay: 0.3),
                    Tone(1567.98, at: 0.14, for: 0.9, .bell, gain: 0.5, attack: 0.002, decay: 0.35)]
        case .success:
            return [783.99, 1046.5, 1318.5].enumerated().map { i, f in
                Tone(f, at: Double(i) * 0.09, for: 1.2, .bell, gain: 0.42, attack: 0.002, decay: 0.45)
            }
        case .failure:
            return [Tone(523.25, at: 0, for: 0.6, .bell, gain: 0.4, attack: 0.002, decay: 0.2),
                    Tone(493.88, at: 0.05, for: 0.6, .bell, gain: 0.4, attack: 0.002, decay: 0.2)]
        case .blip:
            return [Tone(2093, at: 0, for: 0.25, .bell, gain: 0.3, attack: 0.001, decay: 0.07)]
        }
    }

    private static func grid(_ cue: HUDSound) -> [Tone] {
        switch cue {
        case .chime:
            return [Tone(440, glideTo: 880, at: 0, for: 0.14, .saw, gain: 0.22, decay: 0.2),
                    Tone(880, at: 0.12, for: 0.4, .triangle, gain: 0.45, decay: 0.16)]
        case .alert:
            return (0..<3).map { i in Tone(i == 2 ? 440 : 220, at: Double(i) * 0.12, for: 0.1, .saw, gain: 0.3, attack: 0.002, decay: 0.08) }
                + [Tone(110, at: 0, for: 0.34, .sine, gain: 0.35, decay: 0.3)]
        case .success:
            return [Tone(220, glideTo: 1760, at: 0, for: 0.38, .saw, gain: 0.2, attack: 0.01, decay: 1),
                    Tone(880, at: 0.36, for: 0.6, .sine, gain: 0.5, decay: 0.25),
                    Tone(1320, at: 0.36, for: 0.6, .sine, gain: 0.25, decay: 0.25)]
        case .failure:
            return [Tone(110, at: 0, for: 0.45, .saw, gain: 0.32, attack: 0.005, decay: 0.35),
                    Tone(116.5, at: 0, for: 0.45, .saw, gain: 0.3, attack: 0.005, decay: 0.35)]
        case .blip:
            return [Tone(0, at: 0, for: 0.015, .noise, gain: 0.3, attack: 0.0005, decay: 0.006),
                    Tone(2400, at: 0, for: 0.05, .sine, gain: 0.35, decay: 0.02)]
        }
    }

    /// Mono samples in −1...1, normalized so the loudest sample is `peak`.
    public static func render(_ tones: [Tone], sampleRate: Int = sampleRate) -> [Float] {
        guard let total = tones.map(\.end).max(), total > 0 else { return [] }
        let sr = Double(sampleRate)
        // A short tail so the last decay doesn't end on a cliff.
        let count = Int((total + 0.02) * sr)
        var out = [Double](repeating: 0, count: count)
        var rng = VisualRNG(seed: 0xD201D)
        for tone in tones {
            let first = Int(tone.start * sr)
            let n = Int(tone.duration * sr)
            var phase = 0.0
            var partial = 0.0
            let releaseSamples = max(1, Int(0.006 * sr))
            for i in 0..<n where first + i < count {
                let t = Double(i) / sr
                let f = tone.glideTo.map { tone.frequency + ($0 - tone.frequency) * t / tone.duration } ?? tone.frequency
                phase += f / sr
                phase -= floor(phase)
                var s: Double
                switch tone.wave {
                case .sine: s = sin(2 * .pi * phase)
                case .triangle: s = 4 * abs(phase - 0.5) - 1
                case .square: s = phase < 0.5 ? 1 : -1
                case .saw: s = 2 * phase - 1
                case .noise: s = rng.unit() * 2 - 1
                case .bell:
                    partial += f * 2.76 / sr
                    partial -= floor(partial)
                    s = sin(2 * .pi * phase) + 0.35 * sin(2 * .pi * partial) * exp(-t / max(0.01, tone.decay * 0.35))
                }
                let attack = tone.attack > 0 ? min(1, t / tone.attack) : 1
                let env = attack * exp(-t / max(0.001, tone.decay))
                let release = min(1, Double(n - i) / Double(releaseSamples))
                out[first + i] += s * tone.gain * env * release
            }
        }
        let loudest = out.map(abs).max() ?? 0
        guard loudest > 0 else { return out.map { _ in 0 } }
        let scale = Double(peak) / loudest
        return out.map { Float($0 * scale) }
    }

    /// A 16-bit mono PCM WAV for a cue, or nil when the pack doesn't synthesize (system, silent).
    public static func wav(_ cue: HUDSound, pack: SoundPack, sampleRate: Int = sampleRate) -> Data? {
        let tones = score(cue, pack: pack)
        guard !tones.isEmpty else { return nil }
        return wavData(render(tones, sampleRate: sampleRate), sampleRate: sampleRate)
    }

    public static func wavData(_ samples: [Float], sampleRate: Int) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let dataBytes = UInt32(samples.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + dataBytes); d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1)
        u32(UInt32(sampleRate)); u32(UInt32(sampleRate * 2)); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(dataBytes)
        d.reserveCapacity(d.count + samples.count * 2)
        for s in samples {
            let v = Int16(max(-1, min(1, s)) * Float(Int16.max))
            u16(UInt16(bitPattern: v))
        }
        return d
    }
}

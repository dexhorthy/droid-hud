#if os(macOS)
import AppKit
import AVFoundation
import DroidHUDCore

/// Plays notification cues from the chosen pack. Synthesized packs are rendered once per cue and cached.
@MainActor
final class SoundPlayer {
    static let shared = SoundPlayer()
    private var players: [String: AVAudioPlayer] = [:]

    func play(_ cue: HUDSound, pack: SoundPack, volume: Double) {
        let v = Float(min(1, max(0, volume)))
        switch pack {
        case .silent:
            return
        case .system:
            guard let sound = NSSound(named: NSSound.Name(cue.systemSoundName))?.copy() as? NSSound else { return }
            sound.volume = v
            sound.play()
        default:
            guard let player = player(for: cue, pack: pack) else {
                NSSound(named: NSSound.Name(cue.systemSoundName))?.play()
                return
            }
            player.volume = v
            player.currentTime = 0
            player.play()
        }
    }

    private func player(for cue: HUDSound, pack: SoundPack) -> AVAudioPlayer? {
        let key = "\(pack.rawValue).\(cue.rawValue)"
        if let p = players[key] { return p }
        guard let data = SoundSynth.wav(cue, pack: pack),
              let p = try? AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue) else { return nil }
        p.prepareToPlay()
        players[key] = p
        return p
    }
}
#endif

import AVFoundation

/// Plays the bundled Pixabay winter instrumental without network access.
@MainActor
final class WinterMusic {
    static let shared = WinterMusic()
    private var player: AVAudioPlayer?

    private init() {
        guard let url = Bundle.main.url(forResource: "WinterInstrumental", withExtension: "mp3") else { return }
        player = try? AVAudioPlayer(contentsOf: url)
        player?.numberOfLoops = -1
        player?.volume = 0.34
        player?.prepareToPlay()
    }

    func setEnabled(_ enabled: Bool) {
        guard let player else { return }
        if enabled {
            if !player.isPlaying { player.play() }
        } else {
            player.pause()
        }
    }

    func stop() {
        player?.stop()
        player?.currentTime = 0
    }
}

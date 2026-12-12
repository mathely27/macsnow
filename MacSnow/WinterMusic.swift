import AVFoundation

/// A small, self-contained winter instrumental. It uses a few soft sine-wave
/// harmonics so the app does not need to ship or download a copyrighted track.
@MainActor
final class WinterMusic {
    static let shared = WinterMusic()

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var prepared = false

    private init() {
        engine.attach(player)
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)
        if let format {
            engine.connect(player, to: engine.mainMixerNode, format: format)
            engine.mainMixerNode.outputVolume = 0.28
        }
    }

    func setEnabled(_ enabled: Bool) {
        if enabled { start() } else { stop() }
    }

    func stop() {
        player.stop()
        engine.stop()
    }

    private func start() {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1) else { return }
        if !prepared {
            let buffer = makeWinterLoop(format: format)
            player.scheduleBuffer(buffer, at: nil, options: [.loops])
            prepared = true
        }
        guard !engine.isRunning else {
            if !player.isPlaying { player.play() }
            return
        }
        do {
            try engine.start()
            player.play()
        } catch {
            prepared = false
        }
    }

    private func makeWinterLoop(format: AVAudioFormat) -> AVAudioPCMBuffer {
        let sampleRate = format.sampleRate
        let seconds = 16.0
        let frames = AVAudioFrameCount(sampleRate * seconds)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let samples = buffer.floatChannelData![0]
        let notes: [(Double, Double)] = [
            (261.63, 0.0), (329.63, 2.0), (392.00, 4.0), (329.63, 6.0),
            (293.66, 8.0), (349.23, 10.0), (440.00, 12.0), (392.00, 14.0)
        ]
        for frame in 0..<Int(frames) {
            let time = Double(frame) / sampleRate
            var value = 0.0
            for (frequency, start) in notes {
                let local = time - start
                guard local >= 0, local < 2.0 else { continue }
                let attack = min(1.0, local / 0.08)
                let release = min(1.0, (2.0 - local) / 0.45)
                let envelope = attack * release * 0.13
                value += sin(2.0 * .pi * frequency * local) * envelope
                value += sin(2.0 * .pi * frequency * 2.0 * local) * envelope * 0.17
            }
            samples[frame] = Float(max(-0.6, min(0.6, value)))
        }
        return buffer
    }
}

import AVFoundation

/// Short tones for the drill: the lock, HIIT's work (two high notes) and rest (a low one), and a tick for each of a rest's
/// last three seconds. They play over music, and with the ring switch on silent: the phone is on its tripod.
final class Tones {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)
    private var connected = false
    private var running = false

    func lock() { play([(1320, 0.12, 0)]) }
    func work() { play([(1568, 0.1, 0), (1568, 0.1, 0.16)]) }
    func rest() { play([(660, 0.3, 0)]) }
    func tick() { play([(1046, 0.06, 0)], volume: 0.35) }

    private func ready() -> Bool {
        if running && engine.isRunning { return true }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            if !connected, let format {
                // On the first sound, not at launch: the audio hardware wakes only when a sound plays.
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: format)
                connected = true
            }
            try engine.start()
            player.play()
            running = true
            return true
        } catch {
            running = false
            return false
        }
    }

    /// Each note: its frequency (Hz), length and start (seconds).
    private func play(_ notes: [(freq: Double, length: Double, start: Double)], volume: Float = 0.5) {
        guard let format, ready() else { return }
        let rate = format.sampleRate
        let total = notes.map { $0.start + $0.length }.max() ?? 0
        let frames = Int(total * rate) + 1
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let data = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        for i in 0..<frames { data[i] = 0 }
        for n in notes {
            let first = Int(n.start * rate), count = Int(n.length * rate)
            for i in 0..<count where first + i < frames {
                let t = Double(i) / rate
                // A quick attack, then fading out over the note.
                let envelope = min(1, t / 0.005) * max(0, 1 - t / n.length)
                data[first + i] += Float(sin(2 * Double.pi * n.freq * t) * envelope) * volume
            }
        }
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
    }
}

import AVFoundation

/// Tiny synthesized "detent" clicks, like the ratchet of a real wheel.
/// Fast spins tick quickly and slow down as the object coasts to a stop.
final class Ticker: @unchecked Sendable {
    static let shared = Ticker()

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var clicks: [AVAudioPCMBuffer] = []
    private var lastTick: TimeInterval = 0
    /// Starting audio can take tens of milliseconds, so it never happens on the
    /// main thread, where it would hold up the ball.
    private let queue = DispatchQueue(label: "dozbit.ticker", qos: .userInteractive)
    private var idle: DispatchWorkItem?

    private init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        // Three slightly different clicks so a run of ticks doesn't sound mechanical.
        clicks = [3100.0, 3500.0, 2800.0].map { makeClick(freq: $0) }
    }

    private func makeClick(freq: Double) -> AVAudioPCMBuffer {
        let frames = AVAudioFrameCount(44_100 * 0.012)
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buf.frameLength = frames
        let data = buf.floatChannelData![0]
        for i in 0..<Int(frames) {
            let t = Double(i) / 44_100
            let env = exp(-t * 900)
            let body = sin(2 * .pi * freq * t) * 0.6 + sin(2 * .pi * freq * 0.5 * t) * 0.4
            let grit = Double.random(in: -1...1) * exp(-t * 2500) * 0.5
            data[i] = Float((body + grit) * env * 0.22)
        }
        return buf
    }

    /// intensity 0...1 scales the volume.
    func tick(intensity: Double) {
        guard Settings.soundOn else { return }
        queue.async { self.play(intensity) }
    }

    private func play(_ intensity: Double) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastTick > 0.022 else { return }
        lastTick = now
        // The system stops the engine when the output changes (say, headphones
        // are unplugged). Start it again, or he goes silent for good.
        if !engine.isRunning {
            player.stop()
            do { try engine.start() } catch { return }
        }
        player.volume = Float(0.25 + 0.75 * min(1, max(0, intensity)))
        player.scheduleBuffer(clicks.randomElement()!, at: nil, options: .interrupts)
        if !player.isPlaying { player.play() }

        // Let the audio hardware rest when he does.
        idle?.cancel()
        let rest = DispatchWorkItem { [weak self] in self?.player.stop(); self?.engine.pause() }
        idle = rest
        queue.asyncAfter(deadline: .now() + 5, execute: rest)
    }

    /// Whether the audio engine is running, once pending clicks are handled.
    var isRunning: Bool { queue.sync { engine.isRunning } }
    /// What the system does when the audio output changes.
    func simulateOutputChange() { queue.sync { engine.stop() } }
}

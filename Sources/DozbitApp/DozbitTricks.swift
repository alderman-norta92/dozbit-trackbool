/// A bit of mischief: a list of beats, each changing the face at a moment in time.
///
/// House rule: tricks are only ever looks. They run when nobody is touching
/// Dozbit, stop the instant someone does, and never scroll, move or make a sound.
/// To add one, write it here and put it in `idle`.
struct Trick {
    struct Beat {
        let at: Double
        let change: (inout DozbitFace) -> Void
    }
    let name: String
    /// Seconds from start to end, after which Dozbit goes back to his resting face.
    let length: Double
    /// Whether the other eye is on watch afterwards.
    var swapsWatch = false
    let beats: [Beat]
}

@MainActor
extension Trick {
    /// Picked at random while he's left alone.
    static let idle = [falseNap, passTheWatch, lookout]

    /// Nods off completely... then checks whether you bought it.
    static let falseNap = Trick(name: "nap", length: 5.2, beats: [
        Beat(at: 0) { $0 = .asleep },
        Beat(at: 2.6) { $0.eyes.y = 0.36; $0.tips.y = 0.8 },
        Beat(at: 3.2) { $0.gaze.x = -0.8 },
        Beat(at: 3.8) { $0.gaze.x = 0.8; $0.grin = 0.7 },
        Beat(at: 4.5) { $0.eyes.y = 0; $0.tips.y = 0.25 },
    ])

    /// One eye clocks off, the other clocks on.
    static let passTheWatch = Trick(name: "watch", length: 0.9, swapsWatch: true, beats: [
        Beat(at: 0) { $0.eyes = .zero; $0.tips = [0.4, 0.4] },
        Beat(at: 0.09) { $0.eyes = $0.gaze.x > 0 ? [0.5, 0] : [0, 0.5]; $0.gaze.x *= -1; $0.turn.z *= -1 },
        Beat(at: 0.3) { $0.tips = $0.eyes.x > 0 ? [1, 0.55] : [0.55, 1]; $0.grin = 0.6 },
    ])

    /// Both eyes slide off to the side; the head turns the other way, all innocence.
    static let lookout = Trick(name: "lookout", length: 2.6, beats: [
        Beat(at: 0) { $0.eyes = [0.42, 0.6]; $0.gaze = [-1, 0.2]; $0.tips = [1, 1] },
        Beat(at: 0.35) { $0.turn = [0.26, 0, 0.05]; $0.grin = 0.85 },
        Beat(at: 1.5) { $0.gaze = [1, 0.2] },
        Beat(at: 1.75) { $0.turn = [-0.1, 0, 0.05] },
    ])

    /// After a hop: a wink.
    static let wink = Trick(name: "wink", length: 1.1, beats: [
        Beat(at: 0) { $0 = .awake; $0.eyes = [0.85, 0.85] },
        Beat(at: 0.42) { $0.eyes.x = 0; $0.grin = 0.75; $0.turn.z = 0.14 },
    ])

    /// After petting: that was nice. Wait, did anyone see that?
    static let recoil = Trick(name: "recoil", length: 1.3, beats: [
        Beat(at: 0) { $0 = .petted },
        Beat(at: 0.3) { $0 = .caught; $0.turn.y = -0.1 },
        Beat(at: 0.8) { $0.gaze = [0.9, 0.2]; $0.eyes = [0.45, 0.45]; $0.grin = 0.5 },
    ])
}

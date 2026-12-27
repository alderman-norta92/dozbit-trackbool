import simd

/// Everything expressive about Dozbit, as numbers. The model eases the current
/// face toward the one it wants, so tricks only have to say what changes.
struct DozbitFace {
    /// How open each eye is, 0...1: x is the one on your left, y on your right.
    var eyes = SIMD2<Double>(0, 0.5)
    /// 1 turns closed eyes into happy little arches.
    var happy = 0.0
    /// How wide the smirk is, 0...1.
    var grin = 0.5
    /// Where the pupils point, -1...1 (x right, y up).
    var gaze = SIMD2<Double>(0.75, 0.4)
    /// Head turn in radians: yaw (right), nod (down), tilt (left).
    var turn = SIMD3<Double>(0, 0, 0.07)
    /// Brightness of the two roller tips, left and right.
    var tips = SIMD2<Double>(0.55, 1)

    /// "Asleep", with one eye on you. This is the resting face.
    static let sly = DozbitFace()
    /// The same, with the other eye on watch.
    static let slyOtherEye = DozbitFace(eyes: [0.5, 0], gaze: [-0.75, 0.4], turn: [0, 0, -0.07], tips: [1, 0.55])
    /// Being rolled: paying attention.
    static let awake = DozbitFace(eyes: [0.72, 0.72], grin: 0.45, gaze: [0, 0.1], turn: .zero, tips: [1, 1])
    /// Fast asleep. Honest.
    static let asleep = DozbitFace(eyes: [0, 0], grin: 0.05, gaze: [0.8, 0.1], turn: [0, 0.16, 0.05], tips: [0.25, 0.25])
    /// Caught red-handed.
    static let caught = DozbitFace(eyes: [1, 1], grin: 0, gaze: [0, 0], turn: .zero, tips: [1.3, 1.3])
    /// Being petted.
    static let petted = DozbitFace(eyes: [0, 0], happy: 1, grin: 0.8, gaze: [0, 0], turn: .zero, tips: [1.2, 1.2])

    /// Move toward `goal`; eyes are quick, the rest is a little softer.
    mutating func ease(toward goal: DozbitFace, dt: Double) {
        let fast = 1 - exp(-26 * dt), soft = 1 - exp(-12 * dt)
        eyes += (goal.eyes - eyes) * fast
        gaze += (goal.gaze - gaze) * fast
        happy += (goal.happy - happy) * soft
        grin += (goal.grin - grin) * soft
        tips += (goal.tips - tips) * soft
        turn = goal.turn   // the ball itself turns smoothly
    }

    func isClose(to o: DozbitFace) -> Bool {
        simd_reduce_max(simd_abs(eyes - o.eyes)) < 0.01 && simd_reduce_max(simd_abs(gaze - o.gaze)) < 0.01
            && abs(happy - o.happy) < 0.01 && abs(grin - o.grin) < 0.01 && simd_reduce_max(simd_abs(tips - o.tips)) < 0.01
    }
}

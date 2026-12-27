import Foundation
import CoreGraphics
import simd

/// Dozbit's physics and body language, on the main thread. Input applies
/// immediately; `step` advances time-based motion; `pose` is what to draw.
@MainActor
final class DozbitModel {
    /// Ball radius in view points, for mapping finger travel to rotation.
    var radius: Double
    /// Who scrolls when Dozbit rolls. Swappable at any time.
    /// Swapping it mid-coast stops the ball and ends the coast on the old target.
    /// Swapping it mid-drag ends the gesture on the old target and begins it on
    /// the new one, so every target sees a well-formed phase sequence.
    weak var target: DozbitScrollTarget? {
        willSet {
            guard newValue !== target else { return }
            if coasting { stop() }
            if pressed { target?.dozbitScroll(.zero, phase: .ended(coasting: false)) }
        }
        didSet {
            if oldValue !== target, pressed { target?.dozbitScroll(.zero, phase: .began) }
        }
    }

    /// True while Dozbit rolls on its own after a flick and is scrolling the target.
    var isCoasting: Bool { coasting }

    /// Stop dead without the catch click and squash.
    func stop() {
        velocity = .zero
        spin = 0
        leadOffset = .zero
        endCoast()
    }
    private var gain: Double { Settings.scrollGain }
    /// How far ahead to draw the ball while a finger drags it. Set from the
    /// measured touch-to-screen latency.
    var predictionLead = 0.016

    private var trueOrientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)

    private var velocity = SIMD2<Double>(0, 0) // ball surface, points / s
    private var spin = 0.0                     // twist, rad / s
    private(set) var pressed = false
    private var lastActive: TimeInterval
    /// Finger travel since it last rested. A resting finger is never perfectly
    /// still, so tiny movements don't count as rolling him.
    private var wobble = SIMD2<Double>(0, 0)
    private static let wobbleLimit = 3.0
    private var lastCatch: TimeInterval = -1
    private var lastFlick: TimeInterval = -1
    private var arcSinceTick = 0.0
    private var fingerVel = SIMD2<Double>(0, 0)
    private var fingerAt: TimeInterval = 0
    private var leadOffset = SIMD2<Double>(0, 0)

    private var press = 0.0, pressVel = 0.0
    private var hopT: Double?
    private var blinkT: Double?
    private var nextBlink: TimeInterval = 0
    private var settled = false                // facing you
    private var turning = false

    private(set) var face = DozbitFace.awake
    private var want = DozbitFace.awake
    private var resting = DozbitFace.sly
    private var petted = false
    private var caughtUntil: TimeInterval = 0
    private var trick: (trick: Trick, start: TimeInterval, next: Int)?
    var isPlaying: Bool { trick != nil }
    private var lastTrick = ""
    private var nextTrick: TimeInterval = 0

    /// Seconds, from any steady clock. Tests supply their own.
    private let clock: () -> TimeInterval
    private var now: TimeInterval { clock() }

    init(radius: Double, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.radius = radius
        self.clock = clock
        lastActive = clock()
    }

    /// True while anything is moving, so the display link knows to keep drawing
    /// at full rate. When false, only slow breathing is left.
    var isAnimating: Bool {
        pressed || velocity != .zero || spin != 0 || hopT != nil || blinkT != nil
            || abs(press) > 0.001 || abs(pressVel) > 0.01
            || simd_length(leadOffset) > 0.01 || !settled || turning || !face.isClose(to: want)
    }

    // MARK: Input

    /// Roll as if the ball's front surface moved by `d` view points, and
    /// scroll the frontmost app by the same motion.
    func drag(_ d: SIMD2<Double>) {
        trueOrientation = rotation(for: d) * trueOrientation
        wobble += d
        if !pressed || simd_length(wobble) > Self.wobbleLimit {
            wobble = .zero
            lastActive = now
            settled = false
        }
        if advanceDetent(simd_length(d)) { Ticker.shared.tick(intensity: 0.3) }
        scroll(d)
    }

    func twist(_ angle: Double) {
        trueOrientation = simd_quatf(angle: Float(angle), axis: DozbitCamera.forward * -1) * trueOrientation
        lastActive = now
        settled = false
    }

    /// Stop dead. Returns true if the ball was actually moving.
    @discardableResult
    func grab() -> Bool {
        let now = now
        lastActive = now
        let moving = simd_length(velocity) > 0 || spin != 0
        // A late event from the flick that started this roll must not catch it.
        guard moving, now - lastFlick > 0.1 else { return false }
        velocity = .zero
        spin = 0
        leadOffset = .zero
        endCoast()
        lastCatch = now
        pressVel -= 4
        Ticker.shared.tick(intensity: 0.5)
        return true
    }

    var recentlyCaught: Bool { now - lastCatch < 0.6 }

    func setPressed(_ down: Bool) {
        if down {
            if coasting { target?.dozbitScroll(.zero, phase: .momentumEnded); coasting = false }
            // Under a finger he only moves with it. Otherwise a roll that was
            // too fresh to catch would carry on after the finger lifts.
            velocity = .zero
            spin = 0
            wobble = .zero
            target?.dozbitScroll(.zero, phase: .began)
            // Touched in the middle of something? Look guilty.
            if trick != nil { caughtUntil = now + 0.5 }
        } else {
            target?.dozbitScroll(.zero, phase: .ended(coasting: false))
        }
        pressed = down
        lastActive = now
    }

    func fingerVelocity(_ v: SIMD2<Double>) {
        fingerVel = v
        fingerAt = now
    }

    func fling(_ v: SIMD2<Double>) {
        velocity = simd_length(v) < 60 ? .zero : v
        lastFlick = now
        if velocity != .zero {
            coasting = true
            target?.dozbitScroll(.zero, phase: .ended(coasting: true))
        }
    }

    func hop() {
        hopT = 0
        if settled { play(.wink, now) }
    }

    // MARK: Helpers

    private func rotation(for d: SIMD2<Double>) -> simd_quatf {
        let len = simd_length(d)
        guard len > 0.0001 else { return simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) }
        let axisCam = SIMD3<Float>(Float(-d.y), Float(d.x), 0) / Float(len)
        let axis = DozbitCamera.right * axisCam.x + DozbitCamera.up * axisCam.y
        return simd_quatf(angle: Float(len / radius), axis: simd_normalize(axis))
    }

    /// Detent clicks every 15° of travel.
    private func advanceDetent(_ len: Double) -> Bool {
        arcSinceTick += len
        let detent = radius * .pi / 12
        guard arcSinceTick >= detent else { return false }
        arcSinceTick.formTruncatingRemainder(dividingBy: detent)
        return true
    }

    /// `d` is ball-surface travel with y up; targets get content motion with y down.
    private func scroll(_ d: SIMD2<Double>) {
        let v = CGVector(dx: d.x * gain, dy: -d.y * gain)
        target?.dozbitScroll(v, phase: coasting ? .momentum : .changed)
    }

    private var coasting = false
    private func endCoast() {
        guard coasting else { return }
        coasting = false
        target?.dozbitScroll(.zero, phase: .momentumEnded)
    }

    // MARK: Time

    func step(dt: Double) {
        let clock = now

        // Coasting with friction; the faster it goes, the longer it rolls.
        if !pressed {
            if simd_length(velocity) > 0 {
                let coast = velocity * dt
                trueOrientation = rotation(for: coast) * trueOrientation
                if advanceDetent(simd_length(coast)) {
                    Ticker.shared.tick(intensity: simd_length(velocity) / radius / 30)
                }
                scroll(coast)
                velocity *= exp(-1.9 * dt)
                if simd_length(velocity) < 12 {
                    velocity = .zero
                    endCoast()
                }
                lastActive = clock
                settled = false
            }
            if spin != 0 {
                twist(spin * dt)
                spin *= exp(-2.5 * dt)
                if abs(spin) < 0.05 { spin = 0 }
            }
        }

        // Squish spring: pressed down while held, bouncy on release.
        pressVel += (260 * ((pressed ? 1 : 0) - press) - 13 * pressVel) * dt
        press += pressVel * dt

        if let h = hopT {
            let u = h / 0.34
            if u >= 1 { hopT = nil; pressVel += 7 } // land with a squash
            else { hopT = h + dt }
        }

        updateFace(clock: clock)
        face.ease(toward: want, dt: dt)

        turning = false
        if !pressed, velocity == .zero, spin == 0, settled || clock - lastActive > 1.6 {
            settleTowardViewer(dt: dt, clock: clock)
        }

        if settled, trick == nil, !pressed, blinkT == nil, clock > nextBlink {
            blinkT = 0
            nextBlink = clock + Double.random(in: 2.5...6.5)
        }
        if let b = blinkT { blinkT = b + dt > 0.17 ? nil : b + dt }

        // Draw the ball slightly ahead of a moving finger to hide latency;
        // a paused finger sees it settle exactly under it.
        let leadTarget = pressed && clock - fingerAt < 0.025 ? fingerVel * predictionLead : .zero
        leadOffset += (leadTarget - leadOffset) * (1 - exp(-60 * dt))
        let cap = radius * 0.6
        if simd_length(leadOffset) > cap { leadOffset = simd_normalize(leadOffset) * cap }
    }

    // MARK: Face

    /// Decide what face to pull. Fingers come first: tricks only run when
    /// nobody is touching him, and only ever change how he looks.
    private func updateFace(clock: TimeInterval) {
        if pressed || velocity != .zero || spin != 0 || !settled {
            trick = nil
            // A finger resting still for a moment is petting.
            if pressed && clock - lastActive > 0.6 { petted = true; want = .petted }
            else {
                if !pressed { petted = false }
                want = clock < caughtUntil ? .caught : .awake
            }
            return
        }
        if petted { petted = false; play(.recoil, clock) }
        guard var t = trick else {
            want = resting
            if clock > nextTrick, Settings.mischiefOn, 
               let pick = Trick.idle.filter({ $0.name != lastTrick }).randomElement() ?? Trick.idle.first {
                play(pick, clock)
            }
            return
        }
        while t.next < t.trick.beats.count, clock - t.start >= t.trick.beats[t.next].at {
            t.trick.beats[t.next].change(&want)
            t.next += 1
        }
        trick = t
        if clock - t.start >= t.trick.length {
            if t.trick.swapsWatch { resting = resting.eyes.x > 0 ? .sly : .slyOtherEye }
            lastTrick = t.trick.name
            trick = nil
            want = resting
            nextTrick = clock + Double.random(in: 5...13)
        }
    }

    func play(_ t: Trick, _ clock: TimeInterval) {
        trick = (t, clock, 0)
    }

    /// The orientation that faces the camera, turned by `turn` (yaw, nod, tilt).
    static func facing(turn: SIMD3<Double>) -> simd_quatf {
        let toCamera = simd_normalize(DozbitCamera.position)
        let z = simd_quatf(angle: Float(turn.x), axis: [0, 1, 0]).act(toCamera)
        let x = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), z))
        let facing = simd_quatf(simd_float3x3(columns: (x, simd_cross(z, x), z)))
        return facing * simd_quatf(angle: Float(turn.y), axis: [1, 0, 0]) * simd_quatf(angle: Float(turn.z), axis: [0, 0, 1])
    }

    /// When left alone, he turns to face you, without scrolling anything.
    private func settleTowardViewer(dt: Double, clock: TimeInterval) {
        var goal = Self.facing(turn: want.turn)
        let cur = trueOrientation
        if simd_dot(cur.vector, goal.vector) < 0 { goal = simd_quatf(vector: -goal.vector) }
        trueOrientation = simd_slerp(cur, goal, Float(1 - exp(-(settled ? 8.0 : 1.9) * dt)))
        let left = (cur.inverse * goal).angle
        turning = left > 0.002
        if !settled, left < 0.05 {
            settled = true
            nextBlink = clock + 1.2
            nextTrick = clock + Double.random(in: 3...7)
        }
    }

    // MARK: Pose

    /// The pose to draw now. Pass extra prediction (seconds) to lead a moving
    /// finger by more than the smoothed offset, used for input-driven frames.
    func pose(clock: TimeInterval) -> DozbitPose {
        var p = DozbitPose()
        var lead = leadOffset
        if pressed && clock - fingerAt < 0.025 { lead = fingerVel * predictionLead }
        p.orientation = rotation(for: lead) * trueOrientation

        var lift = 0.0
        if let h = hopT { let u = min(h / 0.34, 1); lift = 0.32 * 4 * u * (1 - u) }
        let k = Float(press)
        p.scale = [1 + 0.035 * k, 1 - 0.06 * k, 1 + 0.035 * k]
        p.lift = Float(-0.06 * press + lift)

        // Breathing, when he's (supposedly) asleep.
        let sleep = (1 - min(1, 3 * max(face.eyes.x, face.eyes.y))) * (1 - face.happy)
        let breath = Float(0.012 * sleep * sin(clock * 2.1))
        p.scale += [-0.5 * breath, breath, -0.5 * breath]

        p.face = face
        if let b = blinkT { p.face.eyes *= 1 - sin(.pi * min(b / 0.17, 1)) }

        // Roller tips: pink at rest, apricot with speed, lilac when petted.
        let speed = simd_length(velocity) / radius + abs(spin)
        let heat = min(1, speed / 14)
        let pink = SIMD3<Double>(1.00, 0.16, 0.27)
        let apricot = SIMD3<Double>(1.00, 0.55, 0.12)
        let lilac = SIMD3<Double>(0.62, 0.25, 1.00)
        var c = pink + (apricot - pink) * heat
        c = c + (lilac - c) * face.happy
        p.glow = SIMD3<Float>(c * (0.85 + 0.15 * sin(clock * 1.7) + 0.9 * heat))
        return p
    }
}

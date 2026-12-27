import XCTest
import simd
@testable import DozbitApp

@MainActor
private final class Recorder: DozbitScrollTarget {
    var phases: [DozbitScrollPhase] = []
    var total = CGVector.zero
    func dozbitScroll(_ delta: CGVector, phase: DozbitScrollPhase) {
        phases.append(phase)
        total.dx += delta.dx
        total.dy += delta.dy
    }
}

@MainActor
final class DozbitModelTests: XCTestCase {
    func testDragMovesContentWithTheFinger() {
        let dozbit = DozbitModel(radius: 50), page = Recorder()
        dozbit.target = page
        dozbit.setPressed(true)
        dozbit.drag([0, 10])   // finger up (y up) moves the content up (y down)
        dozbit.setPressed(false)
        XCTAssertEqual(page.phases, [.began, .changed, .ended(coasting: false)])
        XCTAssertLessThan(page.total.dy, 0)
    }

    func testFlickCoastsThenStops() {
        let dozbit = DozbitModel(radius: 50), page = Recorder()
        dozbit.target = page
        dozbit.fling([0, 800])
        XCTAssertTrue(dozbit.isCoasting)
        for _ in 0..<1200 { dozbit.step(dt: 1.0 / 120) }
        XCTAssertFalse(dozbit.isCoasting)
        XCTAssertTrue(page.phases.contains(.momentum))
        XCTAssertEqual(page.phases.last, .momentumEnded)
    }

    func testSlowReleaseDoesNotCoast() {
        let dozbit = DozbitModel(radius: 50)
        dozbit.fling([0, 30])
        XCTAssertFalse(dozbit.isCoasting)
    }

    // MARK: Mischief

    /// Runs him for `seconds` of pretend time, calling `each` every frame.
    private final class Clock { var t = 100.0 }
    private func run(_ d: DozbitModel, _ clock: Clock, _ seconds: Double, each: () -> Void = {}) {
        for _ in 0..<Int(seconds * 120) {
            clock.t += 1.0 / 120
            d.step(dt: 1.0 / 120)
            each()
        }
    }

    func testMischiefNeverScrolls() {
        let clock = Clock(), page = Recorder()
        let d = DozbitModel(radius: 50, clock: { clock.t })
        d.target = page
        var played = 0, was = false
        run(d, clock, 300) {
            if d.isPlaying && !was { played += 1 }
            was = d.isPlaying
        }
        XCTAssertGreaterThan(played, 10)
        XCTAssertTrue(page.phases.isEmpty)
    }

    func testTouchInterruptsATrickAtOnce() {
        let clock = Clock(), page = Recorder()
        let d = DozbitModel(radius: 50, clock: { clock.t })
        d.target = page
        while !d.isPlaying { run(d, clock, 0.1) }
        d.setPressed(true)
        d.drag([0, 10])
        XCTAssertEqual(page.phases, [.began, .changed])          // before any frame has passed
        XCTAssertEqual(page.total.dy, -10 * Settings.scrollGain, accuracy: 0.001)
        run(d, clock, 0.2)
        XCTAssertFalse(d.isPlaying)
        XCTAssertGreaterThan(d.face.eyes.min(), 0.9)              // caught!
    }

    func testRestingFingerIsPetting() {
        let clock = Clock()
        let d = DozbitModel(radius: 50, clock: { clock.t })
        d.setPressed(true)
        run(d, clock, 1.2)
        XCTAssertGreaterThan(d.face.happy, 0.9)
    }

    func testHeGoesQuietBetweenTricks() {
        let clock = Clock()
        let d = DozbitModel(radius: 50, clock: { clock.t })
        var still = 0
        run(d, clock, 60) { if !d.isAnimating { still += 1 } }
        XCTAssertGreaterThan(Double(still) / (60 * 120), 0.5)     // most frames can be skipped
    }
}

import XCTest
import simd
@testable import DozbitApp

/// What actually gets posted to other apps.
final class ScrollInjectorTests: XCTestCase {
    private struct Sent: Equatable { var phase, momentum, dy: Int64 }

    private func injector(_ out: @escaping (CGEvent) -> Void) -> ScrollInjector {
        let s = ScrollInjector()
        s.target = CGPoint(x: 500, y: 400)
        s.send = out
        return s
    }
    private func sent(_ e: CGEvent) -> Sent {
        Sent(phase: e.getIntegerValueField(.scrollWheelEventScrollPhase),
             momentum: e.getIntegerValueField(.scrollWheelEventMomentumPhase),
             dy: e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1))
    }

    func testTapsAndPettingPostNothing() {
        var events = 0
        let s = injector { _ in events += 1 }
        s.touchDown(); s.release(coasting: false)
        s.touchDown(); s.scroll(dx: 2, dy: -5); s.release(coasting: false)
        XCTAssertEqual(events, 0)
    }

    func testHeldBackTravelIsNotLost() {
        var log: [Sent] = []
        let s = injector { log.append(self.sent($0)) }
        s.touchDown()
        for _ in 0..<5 { s.scroll(dx: 0, dy: -4) }
        s.release(coasting: false)
        XCTAssertEqual(log.map(\.dy).reduce(0, +), 20)
        XCTAssertEqual(log.first?.phase, 1)
        XCTAssertEqual(log.last?.phase, 4)
    }

    func testNoWindowMeansNoEvents() {
        var events = 0
        let s = injector { _ in events += 1 }
        s.target = nil
        s.touchDown(); s.scroll(dx: 0, dy: -50); s.release(coasting: false)
        XCTAssertEqual(events, 0)
    }

    func testOwnEventsAreRecognised() {
        var event: CGEvent?
        let s = injector { event = $0 }
        s.scroll(dx: 0, dy: -50)
        XCTAssertTrue(ScrollInjector.isOwn(event))
        XCTAssertTrue(ScrollInjector.isOwn(NSEvent(cgEvent: event!)?.cgEvent))
        XCTAssertFalse(ScrollInjector.isOwn(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 5, wheel2: 0, wheel3: 0)))
    }

    func testAimStepsAsideForDozbitAndStaysOnScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1500, height: 1000)
        let him = CGRect(x: 655, y: 405, width: 190, height: 190)
        XCTAssertEqual(ScrollInjector.aim(at: screen, screens: [screen], avoid: []), CGPoint(x: 750, y: 500))
        let p = ScrollInjector.aim(at: screen, screens: [screen], avoid: [him])!
        XCTAssertFalse(him.contains(p))
        let hanging = CGRect(x: 1300, y: 0, width: 1000, height: 1000)
        XCTAssertTrue(screen.contains(ScrollInjector.aim(at: hanging, screens: [screen], avoid: [])!))
    }
}

@MainActor
final class TouchTests: XCTestCase {
    private final class Clock { var t = 100.0 }
    private func run(_ d: DozbitModel, _ clock: Clock, _ seconds: Double, each: () -> Void = {}) {
        for _ in 0..<Int(seconds * 120) { clock.t += 1.0 / 120; d.step(dt: 1.0 / 120); each() }
    }

    func testAWobblyTapStillWinks() {
        let clock = Clock(), d = DozbitModel(radius: 50, clock: { clock.t })
        run(d, clock, 5)
        d.setPressed(true); d.drag([0.8, 0.6]); run(d, clock, 0.1)
        d.setPressed(false); d.hop()
        XCTAssertTrue(d.isPlaying)
    }

    func testAnUnsteadyFingerStillPets() {
        let clock = Clock(), d = DozbitModel(radius: 50, clock: { clock.t })
        d.setPressed(true)
        var i = 0
        run(d, clock, 1.2) { i += 1; d.drag([i % 2 == 0 ? 0.4 : -0.4, 0]) }
        XCTAssertGreaterThan(d.face.happy, 0.9)
    }

    func testTouchingAFreshFlickStopsItForGood() {
        let clock = Clock(), d = DozbitModel(radius: 50, clock: { clock.t })
        d.fling([0, 900]); clock.t += 0.05          // too fresh for grab()
        d.setPressed(true); run(d, clock, 0.05); d.setPressed(false)
        let before = d.pose(clock: clock.t).orientation
        run(d, clock, 0.5)
        XCTAssertLessThan(abs((before.inverse * d.pose(clock: clock.t).orientation).angle), 0.01)
    }

    func testClicksSurviveAnOutputChange() throws {
        try XCTSkipUnless(Settings.soundOn)
        Ticker.shared.tick(intensity: 0)
        try XCTSkipUnless(Ticker.shared.isRunning, "no audio output here")
        Ticker.shared.simulateOutputChange()
        Thread.sleep(forTimeInterval: 0.05)
        Ticker.shared.tick(intensity: 0)            // used to stay silent from here on
        XCTAssertTrue(Ticker.shared.isRunning)
    }
}

import AppKit
import simd

/// Dozbit: a trackball that pretends to be asleep. He is also your scroll wheel.
///
/// - Swipe him: the surface sticks to your finger and the page scrolls with it.
/// - Flick him: he keeps rolling and the page coasts, ticking as he slows down.
/// - Touch him while he rolls: you catch him.
/// - Tap him: he hops, and winks.
/// - Twist with two fingers: he spins in place (just for fun).
/// - Rest a finger on him: he enjoys it, and denies it afterwards.
/// - Leave him alone: he gets up to things. See `DozbitTricks.swift`.
/// - Drag the rollers: move him somewhere else.
///
/// This class ties it together: it reads fingers, hands motion to
/// `DozbitModel`, and draws a frame as soon as something moved.
final class Dozbit: NSObject, Touchlet, PointerHandler {
    static let name = "Dozbit"
    static let blurb = "A trackball that pretends to be asleep"

    let preferredSize = CGSize(width: 190, height: 190)
    private let surface: TouchSurfaceView
    var view: NSView { surface }
    private let renderer: DozbitRenderer
    private let engine: DozbitModel
    /// Ball centre and radius in view points (the camera never moves).
    private let ballCenter: CGPoint
    private let ballRadius: Double

    private enum Mode { case idle, rolling, movingWindow }
    private var mode = Mode.idle
    private var pointers: [AnyHashable: CGPoint] = [:]
    private var samples: [(t: TimeInterval, d: SIMD2<Double>)] = []
    private var downTime: TimeInterval = 0
    private var downTravel = 0.0
    private var caughtOnDown = false
    private var windowGrab: (mouse: CGPoint, origin: CGPoint, point: CGPoint)?
    private var scrollSamples: [(t: TimeInterval, d: SIMD2<Double>)] = []

    // Frame scheduling
    private var link: CADisplayLink?
    private var lastStep: TimeInterval = 0
    private var lastRender: TimeInterval = 0
    private var idleTick = 0

    // Latency: touch event timestamp -> frame on screen.
    private var latencies: [Double] = []
    private var lastLatencyLog: TimeInterval = 0

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    override init() {
        (ballCenter, ballRadius) = DozbitCamera.ballOnScreen(size: preferredSize)
        engine = DozbitModel(radius: ballRadius)
        renderer = DozbitRenderer()!
        surface = TouchSurfaceView(frame: NSRect(origin: .zero, size: preferredSize))
        super.init()
        surface.metalLayer.device = renderer.device
        engine.target = MacScrollTarget.shared
        surface.handler = self
        surface.onScrollWheel = { [weak self] e in self?.trackpadScroll(e) }
        surface.onResize = { [weak self] in self?.render() }
    }

    func didAppear() {
        guard link == nil else { return }
        let l = surface.displayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
        render()
    }

    func didDisappear() {
        link?.invalidate()
        link = nil
        // Don't leave a scroll half finished, or resume it when he's back.
        surface.releaseAll()
        engine.stop()
    }

    // MARK: Frames

    /// Every display refresh: advance physics, and draw unless an input-driven
    /// frame was just drawn. At rest, he only breathes, at 30 fps.
    @objc private func tick(_ link: CADisplayLink) {
        advance()
        if !engine.isAnimating {
            idleTick += 1
            if idleTick % 4 != 0 { return }
        }
        if now - lastRender < 0.004 { return }
        render()
    }

    private func advance() {
        let t = now
        let dt = lastStep == 0 ? 1.0 / 120 : min(1.0 / 20, t - lastStep)
        lastStep = t
        if dt > 0 { engine.step(dt: dt) }
    }

    /// Draw now. With `inputTime`, measure how long until it reaches the screen.
    private func render(inputTime: TimeInterval? = nil) {
        lastRender = now
        let pose = engine.pose(clock: now)
        var presented: ((CFTimeInterval) -> Void)?
        if let inputTime {
            presented = { [weak self] t in
                DispatchQueue.main.async { self?.recordLatency(t - inputTime) }
            }
        }
        renderer.render(pose, to: surface.metalLayer, presented: presented)
    }

    private func recordLatency(_ l: Double) {
        guard l > 0, l < 0.2 else { return }
        latencies.append(l)
        if latencies.count > 60 { latencies.removeFirst(latencies.count - 60) }
        // Lead the finger by the measured touch-to-screen time.
        let med = latencies.sorted()[latencies.count / 2]
        engine.predictionLead = min(0.04, med)
        if now - lastLatencyLog > 2 {
            lastLatencyLog = now
            let v = latencies.sorted()
            EventLog.write(String(format: "touch-to-screen med=%.1fms min=%.1fms max=%.1fms lead=%.1fms n=%d",
                                  med * 1000, v.first! * 1000, v.last! * 1000, engine.predictionLead * 1000, v.count))
        }
    }

    /// The earliest contact signal from the panel: catch it now.
    func contact() {
        if engine.grab() { render() }
    }

    // MARK: Pointers

    func pointerBegan(_ id: AnyHashable, at p: CGPoint, time: TimeInterval) {
        if pointers.isEmpty {
            let inside = hypot(p.x - ballCenter.x, p.y - ballCenter.y) <= ballRadius * 1.1
            if inside {
                mode = .rolling
                caughtOnDown = engine.grab() || engine.recentlyCaught
                engine.setPressed(true)
                advance()
                render(inputTime: time)
                samples.removeAll()
                downTime = time
                downTravel = 0
            } else if let w = surface.window {
                mode = .movingWindow
                windowGrab = (NSEvent.mouseLocation, w.frame.origin, p)
            }
        }
        pointers[id] = p
    }

    func pointerMoved(_ id: AnyHashable, to p: CGPoint, time: TimeInterval) {
        guard let old = pointers[id] else { return }

        switch mode {
        case .movingWindow:
            pointers[id] = p
            if let g = windowGrab, let w = surface.window {
                let m = NSEvent.mouseLocation
                if m != g.mouse {
                    w.setFrameOrigin(CGPoint(x: g.origin.x + m.x - g.mouse.x, y: g.origin.y + m.y - g.mouse.y))
                } else {
                    // Touches may not move the cursor. `p` is relative to the
                    // window, which moves too: keep the grabbed point under the finger.
                    w.setFrameOrigin(CGPoint(x: w.frame.origin.x + p.x - g.point.x, y: w.frame.origin.y + p.y - g.point.y))
                }
            }
        case .rolling:
            let before = pointers
            pointers[id] = p
            let d: SIMD2<Double>
            if before.count >= 2 {
                // Two fingers: centroid rolls, the angle between them twists.
                let ids = Array(before.keys.prefix(2))
                let a0 = before[ids[0]]!, b0 = before[ids[1]]!
                let a1 = pointers[ids[0]]!, b1 = pointers[ids[1]]!
                d = SIMD2((a1.x + b1.x - a0.x - b0.x) / 2, (a1.y + b1.y - a0.y - b0.y) / 2)
                var dA = atan2(b1.y - a1.y, b1.x - a1.x) - atan2(b0.y - a0.y, b0.x - a0.x)
                if dA > .pi { dA -= 2 * .pi } else if dA < -.pi { dA += 2 * .pi }
                engine.twist(dA)
            } else {
                d = SIMD2(p.x - old.x, p.y - old.y)
            }
            engine.drag(d)
            render(inputTime: time)
            downTravel += simd_length(d)
            samples.append((time, d))
            samples.removeAll { time - $0.t > 0.09 }
            // Recent finger velocity (last ~30ms) drives the visual prediction.
            let recent = samples.filter { time - $0.t <= 0.03 }
            if let first = recent.first {
                let span = max(time - first.t + 1.0 / 120, 1.0 / 120)
                engine.fingerVelocity(recent.reduce(SIMD2<Double>.zero) { $0 + $1.d } / span)
            }
        case .idle:
            pointers[id] = p
        }
    }

    func pointerEnded(_ id: AnyHashable, at p: CGPoint, time: TimeInterval, cancelled: Bool) {
        guard pointers.removeValue(forKey: id) != nil else { return }
        guard pointers.isEmpty else { samples.removeAll(); return }

        if mode == .rolling {
            engine.fingerVelocity(.zero)
            engine.setPressed(false)
            // Flick: release velocity from the last ~90ms, unless the finger paused.
            if !cancelled, let last = samples.last, time - last.t < 0.05, let first = samples.first {
                let span = max(time - first.t, 1.0 / 120)
                engine.fling(samples.reduce(SIMD2<Double>.zero) { $0 + $1.d } / span)
            }
            let wasTap = time - downTime < 0.22 && downTravel < 5 && !cancelled
            if wasTap && !caughtOnDown { engine.hop() }
        }
        if mode == .movingWindow, let w = surface.window {
            (w as? TouchletPanel)?.keepOnScreen()
            w.saveFrame(usingName: w.frameAutosaveName)
        }
        mode = .idle
        windowGrab = nil
        samples.removeAll()
    }

    /// Scroll-style input (trackpad, or touch swipes the system turns into
    /// scrolls). The ball follows the finger 1:1; the system's own momentum is
    /// ignored so Dozbit coasts with its own physics and can be caught.
    private func trackpadScroll(_ e: NSEvent) {
        if e.momentumPhase != [] { return }
        if e.phase.contains(.mayBegin) || e.phase.contains(.began) {
            engine.grab()
            scrollSamples.removeAll()
        }
        var d = SIMD2<Double>(Double(e.scrollingDeltaX), Double(-e.scrollingDeltaY))
        if !e.hasPreciseScrollingDeltas { d *= 10 }
        // Natural scrolling means deltas already follow the finger.
        if !e.isDirectionInvertedFromDevice { d = -d }
        engine.drag(d)

        let t = e.timestamp
        if simd_length(d) > 0 { scrollSamples.append((t, d)) }
        scrollSamples.removeAll { t - $0.t > 0.09 }
        if e.phase.contains(.ended) || e.phase.contains(.cancelled) {
            ScrollInjector.shared.release(coasting: false)
        } else if e.phase == [] {
            // A plain mouse wheel has no phases: every notch is a whole gesture.
            ScrollInjector.shared.release(coasting: false)
        }
        if e.phase.contains(.ended), let first = scrollSamples.first, let last = scrollSamples.last, t - last.t < 0.05 {
            let span = max(t - first.t, 1.0 / 120)
            engine.fling(scrollSamples.reduce(SIMD2<Double>.zero) { $0 + $1.d } / span)
            scrollSamples.removeAll()
        }
    }
}

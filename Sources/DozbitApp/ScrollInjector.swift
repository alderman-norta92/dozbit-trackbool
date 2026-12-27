import AppKit
import ApplicationServices

/// Turns motion into real scroll events for whatever app you're working in.
/// The touchlet panel never activates, so the frontmost app keeps focus and we
/// aim the scroll at the middle of its front window.
///
/// Thread-safe: `scroll` can be called from any thread while a ball
/// coasts. The target window is looked up on the main thread twice a second.
final class ScrollInjector: @unchecked Sendable {
    static let shared = ScrollInjector()

    private let lock = NSLock()
    private var accumX = 0.0
    private var accumY = 0.0
    private var target: CGPoint?
    private var timer: Timer?

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Call once from the main thread.
    @MainActor func start() {
        refreshTarget()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshTarget() }
        }
    }

    // MARK: Gesture phases
    //
    // A trackpad doesn't just send deltas: it says when fingers land (mayBegin),
    // when a gesture starts, moves and ends, and then marks the coast as
    // momentum. Apps lean on that. WebKit re-times momentum to its own frames
    // (smooth coasting), rubber-bands at the ends, keeps a gesture latched to
    // one scroller and stops its momentum when fingers land. Unphased events
    // get none of that, so Dozbit speaks the same language.

    private enum Gesture { case idle, mayBegin, active, momentumPending, momentum }
    private var gesture = Gesture.idle

    // CGScrollPhase / CGMomentumScrollPhase raw values.
    private static let phaseBegan: Int64 = 1, phaseChanged: Int64 = 2, phaseEnded: Int64 = 4
    private static let phaseCancelled: Int64 = 8, phaseMayBegin: Int64 = 128
    private static let momBegin: Int64 = 1, momContinue: Int64 = 2, momEnd: Int64 = 3

    /// A finger landed on the ball: stop any coast and get ready, like resting
    /// two fingers on a trackpad. Also halts momentum the app started itself.
    func touchDown() {
        lock.lock(); defer { lock.unlock() }
        if gesture == .momentum { post(phase: 0, momentum: Self.momEnd) }
        if gesture == .active { post(phase: Self.phaseEnded, momentum: 0) }
        gesture = .mayBegin
        accumX = 0; accumY = 0
        post(phase: Self.phaseMayBegin, momentum: 0)
    }

    /// The finger left. If `coasting`, the following scrolls are momentum.
    func release(coasting: Bool) {
        lock.lock(); defer { lock.unlock() }
        switch gesture {
        case .active: post(phase: Self.phaseEnded, momentum: 0)
        case .mayBegin: post(phase: Self.phaseCancelled, momentum: 0)
        case .momentum: if coasting { return }; post(phase: 0, momentum: Self.momEnd)
        case .idle, .momentumPending: break
        }
        gesture = coasting ? .momentumPending : .idle
    }

    /// The coast ran out.
    func coastEnded() {
        lock.lock(); defer { lock.unlock() }
        if gesture == .momentum { post(phase: 0, momentum: Self.momEnd) }
        if gesture == .momentum || gesture == .momentumPending { gesture = .idle }
    }

    /// dx/dy are in points of "content movement": +dy moves the content up,
    /// +dx moves it right, like dragging the page with your finger.
    func scroll(dx: Double, dy: Double) {
        let invert = Settings.invertScroll ? -1.0 : 1.0
        lock.lock(); defer { lock.unlock() }
        // CG wheel semantics: wheel1 > 0 reveals the top (content moves down),
        // wheel2 > 0 reveals the left (content moves right).
        accumY += -dy * invert
        accumX += dx * invert
        let iy = Int32(accumY.rounded(.towardZero))
        let ix = Int32(accumX.rounded(.towardZero))
        guard iy != 0 || ix != 0 else { return }
        accumY -= Double(iy)
        accumX -= Double(ix)

        switch gesture {
        case .idle, .mayBegin:
            gesture = .active
            post(phase: Self.phaseBegan, momentum: 0, dy: iy, dx: ix)
        case .active:
            post(phase: Self.phaseChanged, momentum: 0, dy: iy, dx: ix)
        case .momentumPending:
            gesture = .momentum
            post(phase: 0, momentum: Self.momBegin, dy: iy, dx: ix)
        case .momentum:
            post(phase: 0, momentum: Self.momContinue, dy: iy, dx: ix)
        }
    }

    /// Call with the lock held.
    private func post(phase: Int64, momentum: Int64, dy: Int32 = 0, dx: Int32 = 0) {
        guard let event = CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel,
            wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0
        ) else { return }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        if let target { event.location = target }
        event.post(tap: .cghidEventTap)
    }

    /// Centre of the frontmost app's front window, in global CG coordinates.
    @MainActor private func refreshTarget() {
        var found: CGPoint?
        if let app = NSWorkspace.shared.frontmostApplication,
           app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
           let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for info in list {
                guard (info[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier,
                      (info[kCGWindowLayer as String] as? Int) == 0,
                      let b = info[kCGWindowBounds as String] as? [String: CGFloat],
                      let w = b["Width"], let h = b["Height"], w > 80, h > 80
                else { continue }
                found = CGPoint(x: (b["X"] ?? 0) + w / 2, y: (b["Y"] ?? 0) + h / 2)
                break
            }
        }
        lock.lock()
        if found != nil || NSWorkspace.shared.frontmostApplication?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            target = found
        }
        lock.unlock()
    }
}

/// Feeds Dozbit's scroll phases to the injector. Dozbit speaks in
/// content motion with y down; the injector takes y up.
@MainActor
final class MacScrollTarget: DozbitScrollTarget {
    static let shared = MacScrollTarget()

    func dozbitScroll(_ delta: CGVector, phase: DozbitScrollPhase) {
        let s = ScrollInjector.shared
        switch phase {
        case .began: s.touchDown()
        case .changed, .momentum: s.scroll(dx: delta.dx, dy: -delta.dy)
        case .ended(let coasting): s.release(coasting: coasting)
        case .momentumEnded: s.coastEnded()
        }
    }
}

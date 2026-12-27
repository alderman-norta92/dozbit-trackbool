import AppKit
import ApplicationServices

/// Turns motion into real scroll events for whatever app you're working in.
/// The touchlet panel never activates, so the frontmost app keeps focus and we
/// aim the scroll at the middle of its front window.
///
/// Thread-safe: `scroll` can be called from any thread while a ball
/// coasts. The target window is looked up on the main thread while he's in use.
///
/// macOS 27.3 shows an indicator (at the notch, or in the menu bar) for a while
/// after an app posts events like these. That's the system being open about who
/// is controlling what, so Dozbit doesn't fight it; he just posts nothing until
/// there is something to scroll. Taps and petting never touch other apps.
final class ScrollInjector: @unchecked Sendable {
    static let shared = ScrollInjector()

    private let lock = NSLock()
    private var accumX = 0.0
    private var accumY = 0.0
    /// Where scrolls go. With no window to scroll, nothing is posted.
    var target: CGPoint?
    private var lastRefresh: TimeInterval = -1
    /// Tests swap this to see what would be posted.
    var send: (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }

    /// Marks our own events, so Dozbit never reacts to a scroll he sent himself.
    static let signature: Int64 = 0x444F5A42 // "DOZB"
    static func isOwn(_ event: CGEvent?) -> Bool {
        event?.getIntegerValueField(.eventSourceUserData) == signature
    }

    /// How far a new touch must scroll before anything is posted, in page
    /// points. A tap always wobbles a little; that shouldn't nudge the page.
    /// Nothing is lost: the held-back travel is sent with the first event.
    static let slop = 10.0

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Look up the target window again if the last look is getting old.
    @MainActor func refreshTargetIfStale() {
        let now = ProcessInfo.processInfo.systemUptime
        guard lastRefresh < 0 || now - lastRefresh > 0.5 else { return }
        lastRefresh = now
        refreshTarget()
    }

    // MARK: Gesture phases
    //
    // A trackpad doesn't just send deltas: it says when a gesture starts, moves
    // and ends, and then marks the coast as momentum. Apps lean on that. WebKit re-times momentum to its own frames
    // (smooth coasting), rubber-bands at the ends, keeps a gesture latched to
    // one scroller and stops its momentum when fingers land. Unphased events
    // get none of that, so Dozbit speaks the same language.

    private enum Gesture { case idle, touching, active, momentumPending, momentum }
    private var gesture = Gesture.idle

    // CGScrollPhase / CGMomentumScrollPhase raw values.
    private static let phaseBegan: Int64 = 1, phaseChanged: Int64 = 2, phaseEnded: Int64 = 4
    private static let momBegin: Int64 = 1, momContinue: Int64 = 2, momEnd: Int64 = 3

    /// A finger landed on the ball: end any coast and get ready. Posts nothing
    /// if there was nothing to end.
    func touchDown() {
        lock.lock(); defer { lock.unlock() }
        if gesture == .momentum { post(phase: 0, momentum: Self.momEnd) }
        if gesture == .active { post(phase: Self.phaseEnded, momentum: 0) }
        gesture = .touching
        accumX = 0; accumY = 0
    }

    /// The finger left. If `coasting`, the following scrolls are momentum.
    func release(coasting: Bool) {
        lock.lock(); defer { lock.unlock() }
        switch gesture {
        case .active: post(phase: Self.phaseEnded, momentum: 0)
        case .momentum: if coasting { return }; post(phase: 0, momentum: Self.momEnd)
        case .idle, .touching, .momentumPending: break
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
        if gesture == .touching, hypot(accumX, accumY) < Self.slop { return }
        let iy = Int32(accumY.rounded(.towardZero))
        let ix = Int32(accumX.rounded(.towardZero))
        guard iy != 0 || ix != 0 else { return }
        accumY -= Double(iy)
        accumX -= Double(ix)

        switch gesture {
        case .idle, .touching:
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
        guard let target, let event = CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel,
            wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0
        ) else { return }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        event.setIntegerValueField(.eventSourceUserData, value: Self.signature)
        event.location = target
        send(event)
    }

    /// The middle of the part of `window` that's on a screen, stepping aside if
    /// one of `avoid` (Dozbit himself) is sitting there: a scroll goes to
    /// whatever is on top at that point.
    static func aim(at window: CGRect, screens: [CGRect], avoid: [CGRect]) -> CGPoint? {
        let parts = screens.map { $0.intersection(window) }.filter { !$0.isEmpty }
        guard let r = parts.max(by: { $0.width * $0.height < $1.width * $1.height }) else { return nil }
        for (x, y) in [(0.5, 0.5), (0.25, 0.5), (0.75, 0.5), (0.5, 0.25), (0.5, 0.75),
                       (0.2, 0.2), (0.8, 0.2), (0.2, 0.8), (0.8, 0.8)] {
            let p = CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y)
            if !avoid.contains(where: { $0.contains(p) }) { return p }
        }
        return nil
    }

    /// Find the frontmost app's front window, in global CG coordinates.
    @MainActor private func refreshTarget() {
        let me = ProcessInfo.processInfo.processIdentifier
        var found: CGPoint?
        if let app = NSWorkspace.shared.frontmostApplication,
           app.processIdentifier != me,
           let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            func bounds(_ info: [String: Any]) -> CGRect? {
                (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
            }
            var ids = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
            CGGetActiveDisplayList(16, &ids, &count)
            let screens = ids.prefix(Int(count)).map { CGDisplayBounds($0) }
            let own = list.filter { ($0[kCGWindowOwnerPID as String] as? pid_t) == me }.compactMap(bounds)
            for info in list {
                guard (info[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier,
                      (info[kCGWindowLayer as String] as? Int) == 0,
                      let b = bounds(info), b.width > 80, b.height > 80
                else { continue }
                found = Self.aim(at: b, screens: screens, avoid: own)
                break
            }
        }
        lock.lock()
        if found != nil || NSWorkspace.shared.frontmostApplication?.processIdentifier != me {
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
        s.refreshTargetIfStale()
        switch phase {
        case .began: s.touchDown()
        case .changed, .momentum: s.scroll(dx: delta.dx, dy: -delta.dy)
        case .ended(let coasting): s.release(coasting: coasting)
        case .momentumEnded: s.coastEnded()
        }
    }
}

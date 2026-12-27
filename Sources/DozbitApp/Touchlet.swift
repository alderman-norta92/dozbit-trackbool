import AppKit

/// A touchlet is a small designed object that floats above your apps and is
/// meant to be touched. It has a job (scroll, adjust, switch...) and a personality.
@MainActor
protocol Touchlet: AnyObject {
    /// Shown in the menu bar.
    static var name: String { get }
    /// One line on what it does and how it feels.
    static var blurb: String { get }

    init()
    var view: NSView { get }
    var preferredSize: CGSize { get }

    /// Called when the touchlet's panel is shown or hidden.
    func didAppear()
    func didDisappear()

    /// The earliest sign that a finger landed on the panel, delivered before
    /// normal event routing. Use it for things that must feel instant,
    /// like catching a spinning ball.
    func contact()
}

extension Touchlet {
    func didAppear() {}
    func didDisappear() {}
    func contact() {}
}

/// Everything that can be summoned from the menu bar. Add new touchlets here.
@MainActor
enum TouchletRegistry {
    static let all: [any Touchlet.Type] = [
        Dozbit.self,
    ]
}

/// A borderless floating panel that never steals focus, so the app you're
/// working in stays frontmost while you touch the touchlet.
final class TouchletPanel: NSPanel {
    let touchlet: any Touchlet

    init(touchlet: any Touchlet) {
        self.touchlet = touchlet
        let size = touchlet.preferredSize
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        isFloatingPanel = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = touchlet.view

        let autosave = "touchlet.\(type(of: touchlet).name)"
        if !setFrameUsingName(autosave), let screen = NSScreen.main {
            let vf = screen.visibleFrame
            setFrameOrigin(NSPoint(x: vf.maxX - size.width - 40, y: vf.minY + 40))
        }
        setFrameAutosaveName(autosave)
        keepOnScreen()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    /// A display was unplugged, or changed size: don't get left behind.
    @objc private func screensChanged() { keepOnScreen() }

    /// Pull the panel fully back inside the visible area of its screen
    /// (never under the Dock or the menu bar, never off an edge).
    func keepOnScreen() {
        let screen = self.screen ?? NSScreen.screens.first { $0.frame.intersects(frame) } ?? NSScreen.main
        guard let vf = screen?.visibleFrame else { return }
        var o = frame.origin
        o.x = min(max(o.x, vf.minX), vf.maxX - frame.width)
        o.y = min(max(o.y, vf.minY), vf.maxY - frame.height)
        if o != frame.origin { setFrameOrigin(o) }
    }

    override func sendEvent(_ event: NSEvent) {
        EventLog.write(EventLog.describe(event))
        // A scroll we posted that landed on ourselves would feed back forever.
        if event.type == .scrollWheel, ScrollInjector.isOwn(event.cgEvent) { return }
        if Self.isContact(event) { touchlet.contact() }
        super.sendEvent(event)
    }

    private static func isContact(_ e: NSEvent) -> Bool {
        switch e.type {
        case .leftMouseDown, .rightMouseDown:
            return true
        case .directTouch, .gesture:
            return !e.touches(matching: .began, in: nil).isEmpty
        case .scrollWheel:
            return e.phase.contains(.mayBegin) || e.phase.contains(.began)
        default:
            return false
        }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Unified pointer stream: direct finger touches first, with the mouse as a
/// fallback so a touchlet also works on a non-touch display.
@MainActor
protocol PointerHandler: AnyObject {
    func pointerBegan(_ id: AnyHashable, at p: CGPoint, time: TimeInterval)
    func pointerMoved(_ id: AnyHashable, to p: CGPoint, time: TimeInterval)
    func pointerEnded(_ id: AnyHashable, at p: CGPoint, time: TimeInterval, cancelled: Bool)
}

enum PointerRouting {
    static let mouseID: AnyHashable = "mouse"

    /// Touches may also arrive promoted to mouse events. Ignore mouse input
    /// while (or just after) real touches are flowing, so nothing counts twice.
    static func shouldIgnoreMouse(_ event: NSEvent, lastTouchTime: TimeInterval, activeTouches: Int) -> Bool {
        if activeTouches > 0 { return true }
        if event.timestamp - lastTouchTime < 0.35 { return true }
        if event.subtype == .touch && lastTouchTime > 0 { return true }
        return false
    }
}

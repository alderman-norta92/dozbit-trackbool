import AppKit
import QuartzCore

/// A Metal-backed view that turns direct finger touches (and, as a fallback,
/// the mouse) into a single pointer stream for a touchlet. The touchlet draws
/// into `metalLayer` itself, whenever it likes: there is no render loop here.
final class TouchSurfaceView: NSView {
    weak var handler: PointerHandler?
    /// Called when the drawable size or scale changes.
    var onResize: (() -> Void)?

    private var lastTouchTime: TimeInterval = 0
    private var activeTouches = Set<AnyHashable>()
    private var mouseDown = false

    var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        allowedTouchTypes = [.direct]
        wantsRestingTouches = true
        if #available(macOS 27, *) { exclusiveGestureBehavior = .exclusive }
        addGestureRecognizer(DirectTouchRecognizer())
    }

    required init?(coder: NSCoder) { fatalError() }

    override func makeBackingLayer() -> CALayer {
        let l = CAMetalLayer()
        l.isOpaque = false
        l.framebufferOnly = true
        l.pixelFormat = .bgra8Unorm_srgb
        l.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        // Present as soon as a frame is ready; the compositor picks up the
        // newest one. Don't wait for vsync inside our own process.
        l.displaySyncEnabled = false
        l.maximumDrawableCount = 3
        l.allowsNextDrawableTimeout = true
        return l
    }

    override var wantsUpdateLayer: Bool { true }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableSize()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateDrawableSize()
    }

    private func updateDrawableSize() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        onResize?()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Direct touch
    //
    // On macOS 27, screen touches are delivered only to gesture recognizers
    // (NSResponder's touches methods are for trackpads and the Touch Bar).
    // Without one, the system turns a finger into mouse clicks, and it holds a
    // tap back until the finger lifts. DirectTouchRecognizer claims the touch
    // the instant it lands and passes every finger straight through.

    fileprivate func directBegan(_ t: NSTouch, _ e: NSEvent) {
        lastTouchTime = e.timestamp
        activeTouches.insert(id(t))
        handler?.pointerBegan(id(t), at: t.location(in: self), time: e.timestamp)
    }

    fileprivate func directMoved(_ t: NSTouch, _ e: NSEvent) {
        lastTouchTime = e.timestamp
        handler?.pointerMoved(id(t), to: t.location(in: self), time: e.timestamp)
    }

    fileprivate func directEnded(_ t: NSTouch, _ e: NSEvent, cancelled: Bool) {
        lastTouchTime = e.timestamp
        activeTouches.remove(id(t))
        handler?.pointerEnded(id(t), at: t.location(in: self), time: e.timestamp, cancelled: cancelled)
    }

    var hasActiveTouches: Bool { !activeTouches.isEmpty }

    /// Let go of everything, for when the system stops telling us about a
    /// finger (or the panel is hidden under it).
    func releaseAll() {
        let time = ProcessInfo.processInfo.systemUptime
        var ids = activeTouches
        if mouseDown { ids.insert(PointerRouting.mouseID) }
        activeTouches.removeAll()
        mouseDown = false
        for id in ids { handler?.pointerEnded(id, at: .zero, time: time, cancelled: true) }
    }

    private func id(_ t: NSTouch) -> AnyHashable { AnyHashable(t.identity as! NSObject) }

    // MARK: Mouse fallback

    private func point(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }

    override func mouseDown(with event: NSEvent) {
        guard !PointerRouting.shouldIgnoreMouse(event, lastTouchTime: lastTouchTime, activeTouches: activeTouches.count) else { return }
        mouseDown = true
        handler?.pointerBegan(PointerRouting.mouseID, at: point(event), time: event.timestamp)
    }

    override func mouseDragged(with event: NSEvent) {
        guard mouseDown else { return }
        handler?.pointerMoved(PointerRouting.mouseID, to: point(event), time: event.timestamp)
    }

    override func mouseUp(with event: NSEvent) {
        guard mouseDown else { return }
        mouseDown = false
        handler?.pointerEnded(PointerRouting.mouseID, at: point(event), time: event.timestamp, cancelled: false)
    }

    /// Two-finger trackpad scrolling over the touchlet also spins it.
    var onScrollWheel: ((NSEvent) -> Void)?
    override func scrollWheel(with event: NSEvent) { onScrollWheel?(event) }
}

final class DirectTouchRecognizer: NSGestureRecognizer {
    init() {
        super.init(target: nil, action: nil)
        allowedTouchTypes = [.direct]
    }

    required init?(coder: NSCoder) { fatalError() }

    private var surface: TouchSurfaceView? { view as? TouchSurfaceView }

    override func reset() {
        super.reset()
        if surface?.hasActiveTouches == true { surface?.releaseAll() }
    }

    override func touchesBegan(with event: NSEvent) {
        EventLog.write("touch began lag=\(Int((ProcessInfo.processInfo.systemUptime - event.timestamp) * 1000))ms")
        for t in event.touches(matching: .began, in: view) where t.type == .direct {
            surface?.directBegan(t, event)
        }
        if state == .possible { state = .began }
    }

    override func touchesMoved(with event: NSEvent) {
        EventLog.write("touch moved lag=\(Int((ProcessInfo.processInfo.systemUptime - event.timestamp) * 1000))ms")
        for t in event.touches(matching: .moved, in: view) where t.type == .direct {
            surface?.directMoved(t, event)
        }
        if state == .began || state == .changed { state = .changed }
    }

    override func touchesEnded(with event: NSEvent) {
        for t in event.touches(matching: .ended, in: view) where t.type == .direct {
            surface?.directEnded(t, event, cancelled: false)
        }
        if surface?.hasActiveTouches == false { state = .ended }
    }

    override func touchesCancelled(with event: NSEvent) {
        for t in event.touches(matching: .cancelled, in: view) where t.type == .direct {
            surface?.directEnded(t, event, cancelled: true)
        }
        if surface?.hasActiveTouches == false { state = .cancelled }
    }
}

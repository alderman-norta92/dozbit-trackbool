import AppKit
import ImageIO
import simd

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var panels: [String: TouchletPanel] = [:]

    func applicationDidFinishLaunching(_ note: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "circle.dotted.circle", accessibilityDescription: "Dozbit")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        for type in TouchletRegistry.all where Settings.isVisible(type.name) {
            show(type)
        }
        if !ScrollInjector.isTrusted { ScrollInjector.requestTrust() }
    }

    func applicationWillTerminate(_ note: Notification) {
        for panel in panels.values { panel.touchlet.didDisappear() }
    }

    private func show(_ type: any Touchlet.Type) {
        let panel = panels[type.name] ?? TouchletPanel(touchlet: type.init())
        panels[type.name] = panel
        panel.orderFrontRegardless()
        panel.touchlet.didAppear()
        Settings.setVisible(type.name, true)
    }

    private func hide(_ type: any Touchlet.Type) {
        guard let panel = panels[type.name] else { return }
        panel.touchlet.didDisappear()
        panel.orderOut(nil)
        Settings.setVisible(type.name, false)
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for (i, type) in TouchletRegistry.all.enumerated() {
            let item = NSMenuItem(title: "Show \(type.name)", action: #selector(toggleTouchlet(_:)), keyEquivalent: "")
            item.tag = i
            item.target = self
            item.toolTip = type.blurb
            item.state = panels[type.name]?.isVisible == true ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let sound = NSMenuItem(title: "Detent Clicks", action: #selector(toggleSound), keyEquivalent: "")
        sound.target = self
        sound.state = Settings.soundOn ? .on : .off
        menu.addItem(sound)

        let mischief = NSMenuItem(title: "Mischief", action: #selector(toggleMischief), keyEquivalent: "")
        mischief.target = self
        mischief.state = Settings.mischiefOn ? .on : .off
        menu.addItem(mischief)

        let invert = NSMenuItem(title: "Reverse Scroll Direction", action: #selector(toggleInvert), keyEquivalent: "")
        invert.target = self
        invert.state = Settings.invertScroll ? .on : .off
        menu.addItem(invert)

        let speed = NSMenuItem(title: "Scroll Speed", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for (name, gain) in [("Gentle", 2.0), ("Normal", 4.0), ("Zippy", 8.0)] {
            let it = NSMenuItem(title: name, action: #selector(setSpeed(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = gain
            it.state = Settings.scrollGain == gain ? .on : .off
            sub.addItem(it)
        }
        speed.submenu = sub
        menu.addItem(speed)

        menu.addItem(.separator())
        if !ScrollInjector.isTrusted {
            let ax = NSMenuItem(title: "Allow Scrolling…", action: #selector(askTrust), keyEquivalent: "")
            ax.target = self
            menu.addItem(ax)
        }
        menu.addItem(NSMenuItem(title: "Quit Dozbit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @objc private func toggleTouchlet(_ sender: NSMenuItem) {
        let type = TouchletRegistry.all[sender.tag]
        if panels[type.name]?.isVisible == true { hide(type) } else { show(type) }
    }

    @objc private func toggleSound() { Settings.soundOn.toggle() }
    @objc private func toggleMischief() { Settings.mischiefOn.toggle() }
    @objc private func toggleInvert() { Settings.invertScroll.toggle() }
    @objc private func setSpeed(_ sender: NSMenuItem) { Settings.scrollGain = sender.representedObject as? Double ?? 4 }
    @objc private func askTrust() {
        ScrollInjector.requestTrust()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

/// `Dozbit --snapshot out.png [face] [yaw pitch size]` renders him offscreen.
/// Faces: sly, other, awake, asleep, caught, petted.
@MainActor
func snapshot(_ a: [String]) {
    let faces: [String: DozbitFace] = ["sly": .sly, "other": .slyOtherEye, "awake": .awake,
                                       "asleep": .asleep, "caught": .caught, "petted": .petted]
    func number(_ i: Int, _ d: Double) -> Double { i < a.count ? Double(a[i]) ?? d : d }
    var pose = DozbitPose()
    pose.face = a.count > 1 ? faces[a[1]] ?? .sly : .sly
    pose.orientation = DozbitModel.facing(turn: pose.face.turn + [number(2, 0), number(3, 0), 0])
    if pose.face.happy > 0 { pose.glow = [0.62, 0.25, 1.00] }
    guard let img = DozbitRenderer()?.snapshot(pose, size: Int(number(4, 900))) else { print("render failed"); exit(1) }
    try! NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[0]))
}

/// `Dozbit --film out.png [trick] [size]` records a trick as an animated PNG,
/// so you can see one you're writing without waiting for him to do it.
/// Tricks: nap, watch, lookout, wink, recoil.
@MainActor
func film(_ a: [String]) {
    let tricks = Trick.idle + [.wink, .recoil]
    let trick = tricks.first { a.count > 1 && $0.name == a[1] } ?? .falseNap
    let size = a.count > 2 ? Int(a[2]) ?? 320 : 320, fps = 16.0
    var t = 0.0
    let model = DozbitModel(radius: 50, clock: { t })
    func run(_ seconds: Double) { for _ in 0..<Int(seconds * 240) { t += 1.0 / 240; model.step(dt: 1.0 / 240) } }
    run(4.5)
    model.play(trick, t)
    let frames = Int((trick.length + 0.8) * fps)
    guard let renderer = DozbitRenderer(),
          let out = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[0]) as CFURL, "public.png" as CFString, frames, nil)
    else { print("film failed"); exit(1) }
    CGImageDestinationSetProperties(out, [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGLoopCount: 0]] as CFDictionary)
    for _ in 0..<frames {
        if let img = renderer.snapshot(model.pose(clock: t), size: size) {
            CGImageDestinationAddImage(out, img, [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGDelayTime: 1 / fps]] as CFDictionary)
        }
        run(1 / fps)
    }
    if !CGImageDestinationFinalize(out) { print("film failed"); exit(1) }
}

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--film"), i + 1 < args.count {
    MainActor.assumeIsolated { film(Array(args[(i + 1)...])) }
    exit(0)
}
if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    MainActor.assumeIsolated { snapshot(Array(args[(i + 1)...])) }
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.run()

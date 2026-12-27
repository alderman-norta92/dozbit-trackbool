import Foundation

enum Settings {
    private static let d = UserDefaults.standard

    static var soundOn: Bool {
        get { d.object(forKey: "soundOn") as? Bool ?? true }
        set { d.set(newValue, forKey: "soundOn") }
    }

    /// Whether Dozbit gets up to things while he's left alone.
    static var mischiefOn: Bool {
        get { d.object(forKey: "mischiefOn") as? Bool ?? true }
        set { d.set(newValue, forKey: "mischiefOn") }
    }

    static var invertScroll: Bool {
        get { d.bool(forKey: "invertScroll") }
        set { d.set(newValue, forKey: "invertScroll") }
    }

    /// Page points scrolled per point of ball surface travel.
    static var scrollGain: Double {
        get { d.object(forKey: "scrollGain") as? Double ?? 4 }
        set { d.set(newValue, forKey: "scrollGain") }
    }

    static func isVisible(_ name: String) -> Bool {
        d.object(forKey: "visible.\(name)") as? Bool ?? true
    }

    static func setVisible(_ name: String, _ v: Bool) {
        d.set(v, forKey: "visible.\(name)")
    }
}

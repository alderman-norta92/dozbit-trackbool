import AppKit

/// Diagnostic trace of the events Dozbit's own panel receives, for tuning latency.
/// Off unless you run `defaults write studio.darkroom.dozbit eventLog -bool YES`
/// and relaunch. Writes ~/Library/Logs/Dozbit.log, cleared on launch.
enum EventLog {
    static let enabled = UserDefaults.standard.bool(forKey: "eventLog")
    private static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Dozbit.log")
    nonisolated(unsafe) private static var handle: FileHandle? = {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        return try? FileHandle(forWritingTo: url)
    }()

    static func write(_ line: @autoclosure () -> String) {
        guard enabled else { return }
        let t = String(format: "%.4f", ProcessInfo.processInfo.systemUptime)
        handle?.write("\(t) \(line())\n".data(using: .utf8)!)
    }

    static func describe(_ e: NSEvent) -> String {
        var s = "type=\(e.type.rawValue) lag=\(Int((ProcessInfo.processInfo.systemUptime - e.timestamp) * 1000))ms"
        switch e.type {
        case .scrollWheel:
            s += " phase=\(e.phase.rawValue) mom=\(e.momentumPhase.rawValue) dy=\(e.scrollingDeltaY) dx=\(e.scrollingDeltaX) precise=\(e.hasPreciseScrollingDeltas)"
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
            s += " subtype=\(e.subtype.rawValue)"
        default:
            break
        }
        return s
    }
}

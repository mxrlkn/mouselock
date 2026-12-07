import SwiftUI

@main
struct mouselockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject var appState = AppState.shared

    var body: some Scene {
        WindowGroup {
            ContentView(appState: appState)
        }
    }
}

class AppState: ObservableObject {
    static let shared = AppState();

    @Published var games: Dictionary<String, String> = [
        "com.riotgames.LeagueofLegends.GameClient": "1/League of Legends"
    ];

    @Published var width: String = UserDefaults.standard.string(forKey: "width") ?? "1920" {
        didSet {UserDefaults.standard.set(self.width, forKey: "width")}
    };
    @Published var height: String = UserDefaults.standard.string(forKey: "height") ?? "1080" {
        didSet {UserDefaults.standard.set(self.height, forKey: "height")}
    };
    @Published var active: Bool = UserDefaults.standard.bool(forKey: "active") {
        didSet {UserDefaults.standard.set(self.active, forKey: "active")}
    };
    @Published var activegames: Dictionary<String, Bool> = UserDefaults.standard.dictionary(forKey: "activegames") as? [String: Bool] ?? [:] {
        didSet {UserDefaults.standard.set(self.activegames, forKey: "activegames")}
    };
    /// true = clamp mode (default), false = legacy mode (original delta re-applying algorithm).
    @Published var safeMode: Bool = UserDefaults.standard.object(forKey: "safeMode") as? Bool ?? true {
        didSet {UserDefaults.standard.set(self.safeMode, forKey: "safeMode")}
    };
    /// Write every mouse event to ~/Library/Logs/Mouselock/*.csv (for bug reports).
    @Published var debugLog: Bool = UserDefaults.standard.bool(forKey: "debugLog") {
        didSet {
            UserDefaults.standard.set(self.debugLog, forKey: "debugLog")
            if debugLog { MouseLogger.shared.start() } else { MouseLogger.shared.stop() }
        }
    };

    /// Parsed lock size; nil when the field is empty or not a number.
    var lockWidth: CGFloat? { Double(width.trimmingCharacters(in: .whitespaces)).map { CGFloat($0) } }
    var lockHeight: CGFloat? { Double(height.trimmingCharacters(in: .whitespaces)).map { CGFloat($0) } }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    // legacy mode state
    var lastTime: TimeInterval = 0;
    var lastDeltaX: CGFloat = 0;
    var lastDeltaY: CGFloat = 0;

    // clamp mode state: bounds of the game window, CoreGraphics global coords (top-left origin)
    var lockBounds: CGRect? = nil
    var lockBoundsTime: TimeInterval = 0
    var lockBoundsSource = "main"

    // After CGWarpMouseCursorPosition macOS ignores physical mouse input for ~250 ms
    // ("local events suppression"), which makes the cursor stick at the edges.
    let eventSource = CGEventSource(stateID: .combinedSessionState)

    func applicationDidFinishLaunching(_ notification: Notification) {

        // remove stale games from activegames
        for (key, _) in AppState.shared.activegames {
            if (AppState.shared.games[key] == nil) {
                AppState.shared.activegames.removeValue(forKey: key);
            }
        }

        if AppState.shared.debugLog { MouseLogger.shared.start() }
        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in MouseLogger.shared.flush() }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            self.lockBounds = nil
            MouseLogger.shared.comment("screens changed: " + MouseLogger.screensDescription())
        }

        // .otherMouseDragged = moving while holding the middle or a side button (e.g. push-to-talk);
        // without it the cursor is not confined while one of those buttons is held.
        NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged], handler: {(event: NSEvent) in
            if AppState.shared.safeMode {
                self.handleClamp(event)
            } else if event.type != .otherMouseDragged {
                // legacy mode keeps its original behaviour
                self.handleLegacy(event)
            }
        });
    }

    func frontBundleId() -> String {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
    }

    func isLockActive() -> Bool {
        AppState.shared.active || (AppState.shared.activegames[frontBundleId()] ?? false)
    }

    // MARK: - Clamp mode (default)
    //
    // Reads the real cursor position and only warps when it leaves the lock rectangle.
    // It never re-applies mouse deltas, so it cannot drift or push against the user.
    // Works in CoreGraphics global coordinates (the same ones CGWarpMouseCursorPosition
    // uses), so it behaves correctly with several monitors.

    /// Rectangle to lock into. Never follows the cursor to another monitor: it is the game's
    /// window if it can be found, otherwise the last known bounds, otherwise the main display.
    func currentLockBounds() -> CGRect {
        let now = ProcessInfo.processInfo.systemUptime
        if let b = lockBounds, now - lockBoundsTime < 1.0 { return b }

        var best: CGRect? = nil
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
           let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for w in list {
                guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid,
                      let bd = w[kCGWindowBounds as String] as? NSDictionary,
                      let r = CGRect(dictionaryRepresentation: bd),
                      r.width >= 640, r.height >= 480 else { continue }
                if best == nil || r.width * r.height > best!.width * best!.height { best = r }
            }
        }

        let result: CGRect
        if let b = best {
            result = b; lockBoundsSource = "window"
        } else if let prev = lockBounds {
            result = prev; lockBoundsSource = "previous"
        } else {
            result = CGDisplayBounds(CGMainDisplayID()); lockBoundsSource = "main"
        }
        lockBounds = result
        lockBoundsTime = now
        return result
    }

    func handleClamp(_ event: NSEvent) {
        guard isLockActive() else {
            MouseLogger.shared.event(mode: "clamp", app: frontBundleId(), event: event, note: "inactive")
            return
        }

        let p = CGEvent(source: nil)?.location ?? .zero
        let b = currentLockBounds()

        let w = min(AppState.shared.lockWidth ?? b.width, b.width)
        let h = min(AppState.shared.lockHeight ?? b.height, b.height)
        // inset by 1 so the cursor never touches the very edge of the screen
        let rect = CGRect(x: b.midX - w / 2, y: b.midY - h / 2, width: w, height: h).insetBy(dx: 1, dy: 1)

        let tx = clamp(p.x, minValue: rect.minX, maxValue: rect.maxX - 1)
        let ty = clamp(p.y, minValue: rect.minY, maxValue: rect.maxY - 1)
        let needWarp = tx != p.x || ty != p.y

        MouseLogger.shared.event(mode: "clamp", app: frontBundleId(), event: event, cursor: p,
                                 target: CGPoint(x: tx, y: ty), warped: needWarp,
                                 note: (needWarp ? "clamp-" : "inside-") + lockBoundsSource, rect: rect)

        if needWarp {
            eventSource?.localEventsSuppressionInterval = 0
            CGWarpMouseCursorPosition(CGPoint(x: tx, y: ty))
            CGAssociateMouseAndMouseCursorPosition(1)
        }
    }

    // MARK: - Legacy mode (original algorithm, unchanged)

    func handleLegacy(_ event: NSEvent) {
        if (self.lastTime != 0) { // ignore old events
            if (event.timestamp <= self.lastTime) {
                MouseLogger.shared.event(mode: "legacy", app: frontBundleId(), event: event, note: "dropped_old_event")
                self.lastDeltaX = 0;
                self.lastDeltaY = 0;
                return;
            }
        }

        // pause if not activated
        if !isLockActive() {
            MouseLogger.shared.event(mode: "legacy", app: frontBundleId(), event: event, note: "inactive")
            return;
        }

        // mouse lock
        let deltaX = event.deltaX - self.lastDeltaX;
        let deltaY = event.deltaY - self.lastDeltaY;
        let x = event.locationInWindow.flipped.x;
        let y = event.locationInWindow.flipped.y;

        let window = (NSScreen.main?.frame.size)!

        let width = AppState.shared.lockWidth ?? window.width
        let height = AppState.shared.lockHeight ?? window.height

        // add 1 to be sure we're completely inside window
        let widthCut = ((window.width - width) / 2) + 1;
        let heightCut = ((window.height - height) / 2) + 1;

        // confine points to width and height
        let xPoint = clamp(x + deltaX, minValue: widthCut, maxValue: window.width - widthCut);
        let yPoint = clamp(y + deltaY, minValue: heightCut, maxValue: window.height - heightCut);

        MouseLogger.shared.event(mode: "legacy", app: frontBundleId(), event: event,
                                 cursor: CGPoint(x: x, y: y), target: CGPoint(x: xPoint, y: yPoint), warped: true,
                                 note: String(format: "warp last=(%.2f %.2f)", lastDeltaX, lastDeltaY),
                                 rect: CGRect(x: widthCut, y: heightCut, width: window.width - 2 * widthCut, height: window.height - 2 * heightCut))

        // save old deltas
        self.lastDeltaX = xPoint - x;
        self.lastDeltaY = yPoint - y;

        // this algorithm was designed around the default 250 ms freeze after a warp
        eventSource?.localEventsSuppressionInterval = 0.25
        CGWarpMouseCursorPosition(CGPoint(x: xPoint, y: yPoint));
        self.lastTime = ProcessInfo.processInfo.systemUptime;
    }
}

// MARK: - Debug log

/// Optional CSV log of every mouse event, written to ~/Library/Logs/Mouselock/.
/// Off by default; enable it from the Debug section to attach a log to a bug report.
final class MouseLogger {
    static let shared = MouseLogger()
    private let queue = DispatchQueue(label: "mouselock.logger")
    private var handle: FileHandle?
    private var buffer = ""
    private let keepFiles = 5

    static let header = "uptime,event_ts,mode,front_app,cursor_x,cursor_y,dx,dy,target_x,target_y,warped,note,rect\n"

    var logDir: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Mouselock")
    }

    var isRunning: Bool { AppState.shared.debugLog }

    func start() {
        queue.async {
            guard self.handle == nil else { return }
            let fm = FileManager.default
            try? fm.createDirectory(at: self.logDir, withIntermediateDirectories: true)
            self.pruneOldLogs()
            let fmt = DateFormatter(); fmt.dateFormat = "yyyyMMdd-HHmmss"
            let url = self.logDir.appendingPathComponent("mouselock-\(fmt.string(from: Date())).csv")
            fm.createFile(atPath: url.path, contents: nil)
            self.handle = try? FileHandle(forWritingTo: url)
            self.buffer = MouseLogger.header + "# " + MouseLogger.screensDescription() + "\n"
        }
    }

    func stop() {
        queue.async {
            self.flushLocked()
            try? self.handle?.close()
            self.handle = nil
        }
    }

    func flush() { queue.async { self.flushLocked() } }

    func comment(_ text: String) {
        guard isRunning else { return }
        append("# " + text)
    }

    func event(mode: String, app: String, event: NSEvent, cursor: CGPoint? = nil, target: CGPoint? = nil,
               warped: Bool = false, note: String, rect: CGRect? = nil) {
        guard isRunning else { return }
        let now = ProcessInfo.processInfo.systemUptime
        func f(_ v: CGFloat?) -> String { v.map { String(format: "%.1f", $0) } ?? "" }
        let r = rect.map { String(format: "%.0f %.0f %.0fx%.0f", $0.origin.x, $0.origin.y, $0.width, $0.height) } ?? ""
        append(String(format: "%.4f,%.4f,", now, event.timestamp) +
               [mode, app, f(cursor?.x), f(cursor?.y), String(format: "%.2f,%.2f", event.deltaX, event.deltaY),
                f(target?.x), f(target?.y), warped ? "1" : "0", note, "\"\(r)\""].joined(separator: ","))
    }

    private func append(_ line: String) {
        queue.async {
            guard self.handle != nil else { return }
            self.buffer += line + "\n"
            if self.buffer.utf8.count > 64_000 { self.flushLocked() }
        }
    }

    private func flushLocked() {
        guard let h = handle, !buffer.isEmpty else { return }
        h.write(buffer.data(using: .utf8)!)
        buffer = ""
    }

    private func pruneOldLogs() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: logDir, includingPropertiesForKeys: nil)
            .filter({ $0.pathExtension == "csv" })
            .sorted(by: { $0.lastPathComponent > $1.lastPathComponent }) else { return }
        for old in files.dropFirst(keepFiles - 1) { try? fm.removeItem(at: old) }
    }

    static func screensDescription() -> String {
        NSScreen.screens.enumerated().map { i, s in
            let f = s.frame
            return "screen\(i) frame=(\(f.origin.x) \(f.origin.y) \(f.width)x\(f.height)) scale=\(s.backingScaleFactor)"
        }.joined(separator: " | ")
    }
}


public func clamp<T>(_ value: T, minValue: T, maxValue: T) -> T where T : Comparable {
    return min(max(value, minValue), maxValue)
}

extension NSPoint {
    var flipped: NSPoint {
        let frame = (NSScreen.main?.frame)!
        let y = frame.size.height - self.y
        return NSPoint(x: self.x, y: y)
    }
}

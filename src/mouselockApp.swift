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
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var eventTap: CFMachPort?

    func applicationDidFinishLaunching(_ notification: Notification) {

        // remove stale games from activegames
        for (key, _) in AppState.shared.activegames {
            if (AppState.shared.games[key] == nil) {
                AppState.shared.activegames.removeValue(forKey: key);
            }
        }

        if (startEventTap() == false) {
            // needs accessibility permission; prompt and retry until granted
            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary);
            Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { timer in
                if (self.startEventTap()) {
                    timer.invalidate();
                }
            }
        }
    }

    func startEventTap() -> Bool {
        let mask: CGEventMask =
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue) |
            (1 << CGEventType.rightMouseDragged.rawValue);

        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                return Unmanaged<AppDelegate>.fromOpaque(refcon!).takeUnretainedValue().handle(type: type, event: event);
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false;
        }

        eventTap = tap;
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0);
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes);
        CGEvent.tapEnable(tap: tap, enable: true);
        return true;
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // the system disables the tap if the callback stalls; turn it back on
        if (type == .tapDisabledByTimeout || type == .tapDisabledByUserInput) {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true);
            }
            return Unmanaged.passUnretained(event);
        }

        // pause if not activated
        if (AppState.shared.active == false && (AppState.shared.activegames[(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "")] ?? false) == false) {
            return Unmanaged.passUnretained(event);
        }

        let screen = CGDisplayBounds(CGMainDisplayID());

        let width = CGFloat(Int(AppState.shared.width) ?? Int(screen.width));
        let height = CGFloat(Int(AppState.shared.height) ?? Int(screen.height));

        // add 1 to be sure we're completely inside window
        let widthCut = ((screen.width - width) / 2) + 1;
        let heightCut = ((screen.height - height) / 2) + 1;

        let location = event.location;
        let clamped = CGPoint(
            x: clamp(location.x, minValue: screen.minX + widthCut, maxValue: screen.maxX - widthCut),
            y: clamp(location.y, minValue: screen.minY + heightCut, maxValue: screen.maxY - heightCut)
        );

        // only touch the event when the cursor actually leaves the allowed area
        if (clamped != location) {
            event.location = clamped;
            CGWarpMouseCursorPosition(clamped);
            // re-associate to cancel the post-warp suppression of hardware events
            CGAssociateMouseAndMouseCursorPosition(1);
        }

        return Unmanaged.passUnretained(event);
    }
}


public func clamp<T>(_ value: T, minValue: T, maxValue: T) -> T where T : Comparable {
    return min(max(value, minValue), maxValue)
}

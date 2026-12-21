import AppKit

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) }
    }

    /// Stable across reboots, re-plugging and rearranging (unlike `CGDirectDisplayID`).
    var stableID: String? {
        guard let id = displayID, let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    /// The screen with the menu bar; AppKit's global coordinates are relative to it.
    static var primary: NSScreen? { screens.first }

    static var placementDisplays: [PlacementDisplay] {
        screens.map { s in
            PlacementDisplay(id: s.stableID, name: s.localizedName, visibleFrame: s.visibleFrame,
                             isBuiltIn: s.displayID.map { CGDisplayIsBuiltin($0) != 0 } ?? false)
        }
    }
}

/// Watches whether some other app is covering the given screen entirely:
/// native full-screen spaces, and also in-place full screen (games, slideshows, video players).
/// Uses only window bounds/layers from CGWindowList, which needs no Screen Recording permission.
final class FullScreenWatcher {
    var onChange: ((Bool) -> Void)?
    private(set) var isFullScreen = false

    private let screen: () -> NSScreen?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    init(screen: @escaping () -> NSScreen?) {
        self.screen = screen
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.didActivateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.check()
                // Space switches animate; look again once they've settled.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { self?.check() }
            })
        }
        // Catches apps going full screen without a space change (e.g. a video's ⛶ button).
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in self?.check() }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    deinit {
        timer?.invalidate()
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
    }

    func check() {
        guard let screen = screen() else { return }
        let now = Self.isCovered(screen)
        guard now != isFullScreen else { return }
        isFullScreen = now
        onChange?(now)
    }

    static func isCovered(_ screen: NSScreen) -> Bool {
        guard let primary = NSScreen.primary,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return false }
        // CGWindowList uses top-left origin on the primary screen; AppKit uses bottom-left.
        let f = screen.frame
        let target = CGRect(x: f.minX, y: primary.frame.maxY - f.maxY, width: f.width, height: f.height)
        let me = ProcessInfo.processInfo.processIdentifier
        return list.contains { w in
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  (w[kCGWindowOwnerPID as String] as? pid_t) != me,
                  ((w[kCGWindowAlpha as String] as? Double) ?? 1) > 0,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b) else { return false }
            return r.minX <= target.minX + 1 && r.minY <= target.minY + 1
                && r.maxX >= target.maxX - 1 && r.maxY >= target.maxY - 1
        }
    }
}

import CoreGraphics

/// The bits of a CGWindowList entry needed to detect full screen, so the logic can be checked headless.
struct WindowInfo {
    let pid: pid_t
    let layer: Int
    let alpha: Double
    let bounds: CGRect         // CGWindowList coordinates: top-left origin

    init(pid: pid_t, layer: Int, alpha: Double = 1, bounds: CGRect) {
        self.pid = pid
        self.layer = layer
        self.alpha = alpha
        self.bounds = bounds
    }

    init?(_ w: [String: Any]) {
        guard let pid = w[kCGWindowOwnerPID as String] as? pid_t,
              let layer = w[kCGWindowLayer as String] as? Int,
              let b = w[kCGWindowBounds as String] as? [String: Any],
              let bounds = CGRect(dictionaryRepresentation: b as CFDictionary) else { return nil }
        self.init(pid: pid, layer: layer, alpha: w[kCGWindowAlpha as String] as? Double ?? 1, bounds: bounds)
    }
}

enum FullScreenDetection {
    /// `screen` is in the same top-left coordinates as the windows.
    static func isCovered(screen: CGRect, windows: [WindowInfo], dockPIDs: Set<pid_t>, me: pid_t) -> Bool {
        windows.contains { w in
            guard w.pid != me, w.alpha > 0, covers(w.bounds, screen) else { return false }
            // In-place full screen (games, slideshows, video players).
            if w.layer == 0 { return true }
            // Native full screen: the Dock puts a black backdrop just above the wallpaper of
            // full-screen spaces only. The app's own windows can't be relied on: on displays with
            // a notch they stop below it, and Chrome splits its toolbar into a separate window.
            return dockPIDs.contains(w.pid) && w.layer > desktopLevel && w.layer < desktopIconLevel
        }
    }

    private static let desktopLevel = Int(CGWindowLevelForKey(.desktopWindow))
    private static let desktopIconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))

    private static func covers(_ r: CGRect, _ target: CGRect) -> Bool {
        r.minX <= target.minX + 1 && r.minY <= target.minY + 1
            && r.maxX >= target.maxX - 1 && r.maxY >= target.maxY - 1
    }
}

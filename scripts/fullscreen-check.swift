// Headless check of full-screen detection, using window lists seen on a notched MacBook. Run: scripts/check.sh
import CoreGraphics
import Foundation

var failures = 0
func expect(_ cond: @autoclosure () -> Bool, _ msg: String, line: Int = #line) {
    if cond() { print("ok   \(msg)") } else { print("FAIL \(msg) (line \(line))"); failures += 1 }
}

let me: pid_t = 1, dock: pid_t = 2, app: pid_t = 3
let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
let other = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
func covered(_ w: [WindowInfo], _ s: CGRect = screen) -> Bool {
    FullScreenDetection.isCovered(screen: s, windows: w, dockPIDs: [dock], me: me)
}
let desktop = [
    WindowInfo(pid: dock, layer: 20, bounds: screen),              // the Dock itself
    WindowInfo(pid: 4, layer: -2147483603, bounds: screen),        // Finder desktop icons
    WindowInfo(pid: dock, layer: -2147483624, bounds: screen),     // wallpaper
]
let backdrop = WindowInfo(pid: dock, layer: -2147483622, bounds: screen)
// Chrome in native full screen: separate toolbar and content windows, both below the notch.
let chrome = [
    WindowInfo(pid: app, layer: 0, bounds: CGRect(x: 0, y: 37, width: 1512, height: 47)),
    WindowInfo(pid: app, layer: 0, bounds: CGRect(x: 0, y: 84, width: 1512, height: 898)),
]

expect(!covered(desktop), "plain desktop")
expect(!covered(desktop + [WindowInfo(pid: app, layer: 0, bounds: CGRect(x: 0, y: 37, width: 1512, height: 945))]),
       "maximised below the menu bar is not full screen")
expect(covered(chrome + [backdrop]), "Chrome native full screen on a notched display")
expect(!covered(chrome + [backdrop], other), "full screen on another display doesn't count")
expect(covered(desktop + [WindowInfo(pid: app, layer: 0, bounds: screen)]), "in-place full screen")
expect(!covered(desktop + [WindowInfo(pid: app, layer: 0, alpha: 0, bounds: screen)]), "invisible window ignored")
expect(!covered(desktop + [WindowInfo(pid: me, layer: 0, bounds: screen)]), "own window ignored")

print(failures == 0 ? "\nall full-screen checks passed" : "\n\(failures) full-screen check(s) failed")
exit(failures == 0 ? 0 : 1)

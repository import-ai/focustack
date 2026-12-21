// Headless check of the per-display placement memory. Run: scripts/check.sh
import CoreGraphics
import Foundation

var failures = 0
func expect(_ cond: @autoclosure () -> Bool, _ msg: String, line: Int = #line) {
    if cond() { print("ok   \(msg)") } else { print("FAIL \(msg) (line \(line))"); failures += 1 }
}

// External main display at the origin, built-in to its left (like a MacBook next to a monitor).
let external = PlacementDisplay(id: "EXT", name: "Monitor",
                                visibleFrame: CGRect(x: 0, y: 64, width: 1920, height: 991), isBuiltIn: false)
let builtIn = PlacementDisplay(id: "BUILTIN", name: "Built-in",
                               visibleFrame: CGRect(x: -1512, y: 0, width: 1512, height: 950), isBuiltIn: true)
let both = [external, builtIn]
let size = CGSize(width: 320, height: 30)
let margin: CGFloat = 12

var m = PlacementMemory()
let first = m.frame(size: size, in: both, margin: margin)!
expect(builtIn.visibleFrame.contains(first), "no preference: built-in display, like omnibox-pet")
expect(first.maxX == builtIn.visibleFrame.maxX - margin && first.maxY == builtIn.visibleFrame.maxY - margin,
       "no remembered position: top-right corner")
expect(m.frame(size: size, in: [external], margin: margin).map(external.visibleFrame.contains) == true,
       "no built-in (lid closed): first display")

// Drag onto the external display.
let onExternal = CGRect(x: 100, y: 800, width: 320, height: 30)
m.record(frame: onExternal, displays: both, prefer: true)
expect(m.preferredDisplayID == "EXT", "drag makes that display preferred")
expect(m.frame(size: size, in: both, margin: margin) == onExternal, "restored on preferred display")
expect(m.byDisplay["EXT"]?.anchoredRight == false, "left half anchors left")

// Unplug: falls back to built-in, preference kept.
let unplugged = m.frame(size: size, in: [builtIn], margin: margin)!
expect(builtIn.visibleFrame.contains(unplugged), "preferred gone: built-in display")
expect(m.preferredDisplayID == "EXT", "preference kept while unplugged")

// Remember a position on the built-in display without changing the preference.
let onBuiltIn = CGRect(x: -1400, y: 500, width: 320, height: 30)
m.record(frame: onBuiltIn, displays: [builtIn], prefer: false)
expect(m.preferredDisplayID == "EXT", "record without prefer keeps preference")
expect(m.frame(size: size, in: [builtIn], margin: margin) == onBuiltIn, "built-in uses its own remembered position")

// Replug: back to the external display at its own position.
expect(m.frame(size: size, in: both, margin: margin) == onExternal, "replugged: back on preferred display")

// Rearranged: external moves to the right of the built-in; position follows the display.
let moved = PlacementDisplay(id: "EXT", name: "Monitor",
                             visibleFrame: CGRect(x: 1512, y: 64, width: 1920, height: 991), isBuiltIn: false)
expect(m.frame(size: size, in: [builtIn, moved], margin: margin) == onExternal.offsetBy(dx: 1512, dy: 0),
       "rearranged displays: position relative to the display")

// Wider widget than remembered still stays on screen; right-anchored keeps right edge.
let rightEdge = CGRect(x: 1920 - 13 - 320, y: 1055 - 19 - 30, width: 320, height: 30)
m.record(frame: rightEdge, displays: both, prefer: true)
let wide = m.frame(size: CGSize(width: 400, height: 300), in: both, margin: margin)!
expect(wide.maxX == rightEdge.maxX && wide.maxY == rightEdge.maxY, "right-anchored keeps top-right edge on resize")

// Round-trips through JSON.
let data = try JSONEncoder().encode(m)
let decoded = try JSONDecoder().decode(PlacementMemory.self, from: data)
expect(decoded == m, "codable round-trip")

print(failures == 0 ? "\nall placement checks passed" : "\n\(failures) placement check(s) failed")
exit(failures == 0 ? 0 : 1)

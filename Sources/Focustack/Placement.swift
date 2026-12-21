import CoreGraphics
import Foundation

/// Where the widget sits on one display, relative to its visible frame,
/// so it survives rearranging displays and resolution changes.
struct Placement: Codable, Equatable {
    var displayName: String    // for humans reading the defaults
    var anchoredRight: Bool
    var edgeInset: Double      // from the visible frame's left (or right, if anchoredRight) edge
    var topInset: Double       // from the visible frame's top edge
}

/// A connected display, decoupled from NSScreen so the logic can be checked headless.
struct PlacementDisplay {
    let id: String?            // NSScreen.stableID
    let name: String
    let visibleFrame: CGRect
    let isBuiltIn: Bool
}

/// Same model as omnibox-pet: a position remembered per display, plus a preferred display
/// (the one the widget was last dragged onto). If the preferred display isn't connected,
/// use the built-in display (or the first one) at the position remembered for it; the
/// preference is kept, so reconnecting the preferred display brings the widget back.
struct PlacementMemory: Codable, Equatable {
    var preferredDisplayID: String?
    var byDisplay: [String: Placement] = [:]

    static func fallback(in displays: [PlacementDisplay]) -> PlacementDisplay? {
        displays.first(where: \.isBuiltIn) ?? displays.first
    }

    func targetDisplay(in displays: [PlacementDisplay]) -> PlacementDisplay? {
        displays.first { $0.id != nil && $0.id == preferredDisplayID } ?? Self.fallback(in: displays)
    }

    /// Frame for a widget of `size`; top-right corner (inset by `margin`) on displays with no remembered position.
    func frame(size: CGSize, in displays: [PlacementDisplay], margin: CGFloat) -> CGRect? {
        guard let display = targetDisplay(in: displays) else { return nil }
        let vf = display.visibleFrame
        var f: CGRect
        if let id = display.id, let p = byDisplay[id] {
            let x = p.anchoredRight ? vf.maxX - p.edgeInset - size.width : vf.minX + p.edgeInset
            f = CGRect(x: x, y: vf.maxY - p.topInset - size.height, width: size.width, height: size.height)
        } else {
            f = CGRect(x: vf.maxX - size.width - margin, y: vf.maxY - size.height - margin,
                       width: size.width, height: size.height)
        }
        f.origin.x = min(max(f.minX, vf.minX), vf.maxX - f.width)
        f.origin.y = min(max(f.minY, vf.minY), vf.maxY - f.height)
        return f
    }

    /// Remember `frame` for the display it mostly sits on. `prefer`: the user put it there,
    /// so that display also becomes the preferred one.
    mutating func record(frame: CGRect, displays: [PlacementDisplay], prefer: Bool) {
        guard let display = Self.display(containing: frame, in: displays), let id = display.id else { return }
        let vf = display.visibleFrame
        let right = frame.midX > vf.midX
        byDisplay[id] = Placement(displayName: display.name, anchoredRight: right,
                                  edgeInset: right ? vf.maxX - frame.maxX : frame.minX - vf.minX,
                                  topInset: vf.maxY - frame.maxY)
        if prefer { preferredDisplayID = id }
    }

    static func display(containing frame: CGRect, in displays: [PlacementDisplay]) -> PlacementDisplay? {
        func area(_ d: PlacementDisplay) -> CGFloat {
            let r = d.visibleFrame.intersection(frame)
            return r.isNull ? 0 : r.width * r.height
        }
        return displays.filter { area($0) > 0 }.max { area($0) < area($1) }
    }
}

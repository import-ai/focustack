import AppKit
import SwiftUI

struct Banner: Equatable {
    let id = UUID()
    let title: String
    let detail: String?
}

final class WidgetModel: ObservableObject {
    @Published var expanded = false
    /// One-click "fold everything", pinned todos included. Remembered across launches.
    @Published var collapsed = UserDefaults.standard.bool(forKey: WidgetModel.collapsedKey) {
        didSet { UserDefaults.standard.set(collapsed, forKey: Self.collapsedKey) }
    }
    /// "已完成" list under the others; transient like `expanded`.
    @Published var doneExpanded = false
    @Published var banner: Banner?
    private var hideWork: DispatchWorkItem?

    private static let collapsedKey = "widgetCollapsed"

    func show(_ title: String, _ detail: String? = nil, seconds: Double = 8) {
        hideWork?.cancel()
        banner = Banner(title: title, detail: detail)
        let work = DispatchWorkItem { [weak self] in self?.banner = nil }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}

// MARK: - Window controller

/// Always-on-top desktop widget. Hides itself while another app is full screen on its display.
final class WidgetController {
    private let panel: KeyPanel
    private let host: NSView
    private var dragStart: (mouse: NSPoint, origin: NSPoint)?
    private var observers: [NSObjectProtocol] = []
    private var placement: Placement?
    private var fullScreen: FullScreenWatcher!
    private var wantsVisible = false

    private static let placementKey = "widgetPlacement"
    private static let legacyPositionKey = "widgetPosition"
    private static let legacyBundleID = "pro.omnibox.focus-stack"
    private static let margin: CGFloat = 12

    init(store: Store, model: WidgetModel, actions: WidgetActions) {
        panel = makeFloatingPanel(overFullScreen: false)
        let hostingView = FirstMouseHostingView(rootView: AnyView(EmptyView()))
        host = hostingView

        let root = WidgetView(
            store: store, model: model, actions: actions,
            onDrag: { [weak self] ended in self?.handleDrag(ended: ended) }
        )
        // Only report intrinsic size; we resize the window ourselves (keeping the anchor edge).
        hostingView.sizingOptions = [.intrinsicContentSize]
        hostingView.rootView = AnyView(root)

        var size = hostingView.fittingSize
        if size.width < 1 || size.height < 1 { size = CGSize(width: 200, height: 36) }
        hostingView.frame = NSRect(origin: .zero, size: size)
        let container = makeBlurContainer(hostingView)
        container.frame = hostingView.frame
        panel.contentView = container
        panel.setFrame(NSRect(origin: .zero, size: size), display: false)
        placement = loadPlacement()
        panel.setFrame(targetFrame(size: size), display: false)
        hostingView.onIntrinsicSizeChange = { [weak self] size in self?.fit(size) }

        // Displays plugged/unplugged/rearranged: go back to the preferred display if it's there.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, self.dragStart == nil else { return }
            self.panel.setFrame(self.targetFrame(size: self.panel.frame.size), display: true)
            self.fullScreen.check()
        })

        fullScreen = FullScreenWatcher(screen: { [weak self] in
            guard let self else { return nil }
            return self.panel.screen ?? self.screenFor(self.panel.frame)
        })
        fullScreen.onChange = { [weak self] _ in self?.updateVisibility() }
    }

    func show() {
        wantsVisible = true
        fullScreen.check()
        updateVisibility()
    }

    private func updateVisibility() {
        if wantsVisible && !fullScreen.isFullScreen {
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
    }

    /// Debug helper: render the widget's own window content to a PNG.
    func snapshot(to url: URL) {
        guard let view = panel.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    // MARK: Positioning
    /// Where the widget lives, relative to a specific display, so it goes back there
    /// when that display is reconnected (and survives rearranging displays).
    struct Placement: Codable, Equatable {
        var displayID: String      // NSScreen.stableID
        var displayName: String    // for humans reading the defaults
        var anchoredRight: Bool
        var edgeInset: Double      // from the visible frame's left (or right, if anchoredRight) edge
        var topInset: Double       // from the visible frame's top edge
    }

    /// Pre-0.2 format: absolute global coordinates.
    private struct LegacyPosition: Codable {
        var edgeX: Double
        var top: Double
        var anchoredRight: Bool
    }

    private func loadPlacement() -> Placement? {
        let d = UserDefaults.standard
        if let data = d.data(forKey: Self.placementKey),
           let p = try? JSONDecoder().decode(Placement.self, from: data) {
            return p
        }
        // Carry over the position saved by FocusStack (old bundle id) or an older build.
        let legacy = d.data(forKey: Self.legacyPositionKey)
            ?? UserDefaults(suiteName: Self.legacyBundleID)?.data(forKey: Self.legacyPositionKey)
        guard let legacy, let pos = try? JSONDecoder().decode(LegacyPosition.self, from: legacy) else { return nil }
        let size = panel.frame.size
        let x = pos.anchoredRight ? pos.edgeX - size.width : pos.edgeX
        let frame = NSRect(x: x, y: pos.top - size.height, width: size.width, height: size.height)
        guard NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }),
              let p = placement(for: clamped(frame)) else { return nil }
        save(p)
        return p
    }

    private func save(_ p: Placement) {
        placement = p
        if let data = try? JSONEncoder().encode(p) {
            UserDefaults.standard.set(data, forKey: Self.placementKey)
        }
    }

    private func placement(for frame: NSRect) -> Placement? {
        guard let screen = screenFor(frame), let id = screen.stableID else { return nil }
        let vf = screen.visibleFrame
        let right = frame.midX > vf.midX
        return Placement(displayID: id, displayName: screen.localizedName, anchoredRight: right,
                         edgeInset: right ? vf.maxX - frame.maxX : frame.minX - vf.minX,
                         topInset: vf.maxY - frame.maxY)
    }

    /// The preferred display if it's connected, otherwise the main display (preference kept).
    private func targetFrame(size: CGSize) -> NSRect {
        if let p = placement, let screen = NSScreen.screens.first(where: { $0.stableID == p.displayID }) {
            let vf = screen.visibleFrame
            let x = p.anchoredRight ? vf.maxX - p.edgeInset - size.width : vf.minX + p.edgeInset
            return clamped(NSRect(x: x, y: vf.maxY - p.topInset - size.height,
                                  width: size.width, height: size.height), to: screen)
        }
        // Default: top-right corner of the main (menu bar) display.
        let vf = (NSScreen.primary ?? NSScreen.main)?.visibleFrame ?? .zero
        return NSRect(x: vf.maxX - size.width - Self.margin,
                      y: vf.maxY - size.height - Self.margin,
                      width: size.width, height: size.height)
    }

    private func screenFor(_ frame: NSRect) -> NSScreen? {
        NSScreen.screens.max { a, b in
            a.visibleFrame.intersection(frame).area < b.visibleFrame.intersection(frame).area
        } ?? NSScreen.main
    }

    private func isAnchoredRight(_ frame: NSRect) -> Bool {
        guard let vf = screenFor(frame)?.visibleFrame else { return true }
        return frame.midX > vf.midX
    }

    private func clamped(_ frame: NSRect, to screen: NSScreen? = nil) -> NSRect {
        guard let vf = (screen ?? screenFor(frame))?.visibleFrame else { return frame }
        var f = frame
        f.origin.x = min(max(f.minX, vf.minX), vf.maxX - f.width)
        f.origin.y = min(max(f.minY, vf.minY), vf.maxY - f.height)
        return f
    }

    /// Resize to the SwiftUI content, keeping the top edge and the nearer side edge fixed.
    private func fit(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let old = panel.frame
        guard abs(old.width - size.width) > 0.5 || abs(old.height - size.height) > 0.5 else { return }
        let right = isAnchoredRight(old)
        let x = right ? old.maxX - size.width : old.minX
        let frame = clamped(NSRect(x: x, y: old.maxY - size.height, width: size.width, height: size.height))
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
        if ProcessInfo.processInfo.environment["FOCUSTACK_DEBUG"] == "1" {
            DispatchQueue.main.async { [self] in
                NSLog("FS window=\(panel.frame.size) container=\(panel.contentView?.frame ?? .zero) host=\(host.frame)")
            }
        }
    }

    private func handleDrag(ended: Bool) {
        let mouse = NSEvent.mouseLocation
        if ended {
            dragStart = nil
            panel.setFrame(clamped(panel.frame), display: true)
            if let p = placement(for: panel.frame) { save(p) }
            fullScreen.check()
            return
        }
        if dragStart == nil { dragStart = (mouse, panel.frame.origin) }
        guard let start = dragStart else { return }
        panel.setFrameOrigin(NSPoint(x: start.origin.x + mouse.x - start.mouse.x,
                                     y: start.origin.y + mouse.y - start.mouse.y))
    }
}

private extension NSRect {
    var area: CGFloat { isNull ? 0 : width * height }
}


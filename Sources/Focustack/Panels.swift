import AppKit
import SwiftUI

/// Borderless panels can't become key by default; we need key for text input.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    /// The app has no main menu (no Edit menu), so standard editing shortcuts would
    /// go nowhere. Route them to the first responder (the text field's editor) directly.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, let action = Self.editingAction(for: event),
           NSApp.sendAction(action, to: nil, from: self) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    static func editingAction(for event: NSEvent) -> Selector? {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased()
        if flags == .command {
            switch key {
            case "a": return #selector(NSText.selectAll(_:))
            case "c": return #selector(NSText.copy(_:))
            case "v": return #selector(NSText.paste(_:))
            case "x": return #selector(NSText.cut(_:))
            case "z": return Selector(("undo:"))
            default: return nil
            }
        }
        if flags == [.command, .shift], key == "z" {
            return Selector(("redo:"))
        }
        return nil
    }
}

/// Lets clicks on an inactive (non-activating) panel hit SwiftUI controls immediately.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    /// Called (async, on main) whenever SwiftUI's ideal size may have changed.
    var onIntrinsicSizeChange: ((CGSize) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        reportSize(reason: "invalidate")
    }

    override func layout() {
        super.layout()
        reportSize(reason: "layout")
    }

    func reportSize(reason _: String) {
        guard onIntrinsicSizeChange != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let size = self.fittingSize
            self.onIntrinsicSizeChange?(size)
        }
    }
}

/// Floating, non-activating panel that sits above normal app windows.
/// `overFullScreen: false` keeps it out of full-screen spaces.
func makeFloatingPanel(overFullScreen: Bool) -> KeyPanel {
    let p = KeyPanel(contentRect: .zero,
                     styleMask: [.borderless, .nonactivatingPanel],
                     backing: .buffered, defer: false)
    p.isFloatingPanel = true
    p.level = .floating
    p.backgroundColor = .clear
    p.isOpaque = false
    p.hasShadow = true
    p.hidesOnDeactivate = false
    p.collectionBehavior = overFullScreen
        ? [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        : [.canJoinAllSpaces, .ignoresCycle]
    return p
}

/// Blur view that always pins its subviews to its bounds.
/// (Autoresizing masks drift when the panel starts at zero size, so lay out explicitly.)
final class FillEffectView: NSVisualEffectView {
    override func layout() {
        super.layout()
        for v in subviews where v.frame != bounds { v.frame = bounds }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        for v in subviews where v.frame != bounds { v.frame = bounds }
    }
}

/// Blurred rounded background hosting `view`, sized to fill the panel.
func makeBlurContainer(_ view: NSView, cornerRadius: CGFloat = 12) -> NSVisualEffectView {
    let effect = FillEffectView()
    effect.material = .popover
    effect.blendingMode = .behindWindow
    effect.state = .active
    effect.maskImage = roundedMask(radius: cornerRadius)
    view.translatesAutoresizingMaskIntoConstraints = true
    view.autoresizingMask = []
    effect.addSubview(view)
    return effect
}

private func roundedMask(radius: CGFloat) -> NSImage {
    let edge = radius * 2 + 1
    let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
        NSColor.black.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        return true
    }
    image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
    image.resizingMode = .stretch
    return image
}

func screenWithMouse() -> NSScreen? {
    let mouse = NSEvent.mouseLocation
    return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
}

// MARK: - Spotlight-style input panel

final class InputPanelController: NSObject, NSWindowDelegate {
    private let store: Store
    private var panel: KeyPanel?
    var onAdded: ((_ pinned: Bool) -> Void)?

    init(store: Store) {
        self.store = store
    }

    func show(pinned: Bool) {
        close()
        // Explicitly summoned by hotkey, so allowed over full-screen apps too.
        let p = makeFloatingPanel(overFullScreen: true)
        p.level = .modalPanel
        p.isMovableByWindowBackground = true
        let view = InputView(
            pinned: pinned,
            onSubmit: { [weak self] title in
                guard let self else { return }
                self.store.add(title, pinned: pinned)
                self.close()
                self.onAdded?(pinned)
            },
            onCancel: { [weak self] in self?.close() }
        )
        let host = FirstMouseHostingView(rootView: view)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let container = makeBlurContainer(host, cornerRadius: 14)
        container.frame = host.frame
        p.setContentSize(size)
        p.contentView = container
        if let vf = screenWithMouse()?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: vf.midX - size.width / 2,
                                     y: vf.maxY - vf.height * 0.22 - size.height))
        }
        p.delegate = self
        p.makeKeyAndOrderFront(nil)
        panel = p
    }

    func close() {
        let p = panel
        panel = nil
        p?.delegate = nil
        p?.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }
}

struct InputView: View {
    let pinned: Bool
    let onSubmit: (String) -> Void
    let onCancel: () -> Void

    @State private var title = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(pinned ? "📌 添加并 Pin（始终显示）" : "✏️ 添加待办")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("想到什么就写什么", text: $title)
                .textFieldStyle(.plain)
                .font(.system(size: 22))
                .focused($focused)
                .onSubmit {
                    if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }
                    onSubmit(title)
                }
            Text("↩ 确认　⎋ 取消")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(18)
        .frame(width: 520, alignment: .leading)
        .onExitCommand(perform: onCancel)
        .onAppear { DispatchQueue.main.async { focused = true } }
    }
}

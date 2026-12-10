import AppKit
import Carbon

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    let model = WidgetModel()
    private var widget: WidgetController!
    private var inputPanel: InputPanelController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        inputPanel = InputPanelController(store: store)
        inputPanel.onAdded = { [weak self] pinned in
            self?.model.show(pinned ? "📌 已添加并 Pin" : "✓ 已添加", nil, seconds: 1.5)
        }

        let actions = WidgetActions(
            openDataFolder: { [weak self] in
                guard let self else { return }
                NSWorkspace.shared.open(self.store.directory)
            },
            quit: { NSApp.terminate(nil) }
        )
        widget = WidgetController(store: store, model: model, actions: actions)
        widget.show()
        let env = ProcessInfo.processInfo.environment
        if env["FOCUSTACK_EXPANDED"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.model.collapsed = false
                self.model.expanded = true
            }
        }
        if let dir = env["FOCUSTACK_SNAPSHOT_DIR"] {
            // Debug: write collapsed / expanded / done / minimized PNGs, then quit.
            let base = URL(fileURLWithPath: dir, isDirectory: true)
            let wasCollapsed = model.collapsed
            model.collapsed = false
            let shots: [(String, () -> Void)] = [
                ("collapsed.png", {}),
                ("expanded.png", { self.model.expanded = true }),
                ("done.png", { self.model.doneExpanded = true }),
                ("minimized.png", { self.model.collapsed = true }),
            ]
            func take(_ i: Int) {
                guard i < shots.count else {
                    self.model.collapsed = wasCollapsed
                    NSApp.terminate(nil)
                    return
                }
                shots[i].1()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    self.widget.snapshot(to: base.appendingPathComponent(shots[i].0))
                    take(i + 1)
                }
            }
            take(0)
        }

        registerHotKeys()
    }

    private func registerHotKeys() {
        let hk = HotKeyCenter.shared
        var failed: [String] = []
        if !hk.register(id: 1, keyCode: kVK_Space, modifiers: optionKey, handler: { [weak self] in
            self?.inputPanel.show(pinned: false)
        }) { failed.append("⌥Space") }
        if !hk.register(id: 2, keyCode: kVK_Space, modifiers: optionKey | shiftKey, handler: { [weak self] in
            self?.inputPanel.show(pinned: true)
        }) { failed.append("⌥⇧Space") }
        if !failed.isEmpty {
            model.show("快捷键注册失败", "\(failed.joined(separator: "、")) 可能被其他应用占用了。", seconds: 15)
        }
    }
}

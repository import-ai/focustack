import SwiftUI
import ServiceManagement

struct WidgetActions {
    var openDataFolder: () -> Void
    var quit: () -> Void
}

/// The widget content: header, pinned todos (always visible), the rest (foldable).
struct WidgetView: View {
    @ObservedObject var store: Store
    @ObservedObject var model: WidgetModel
    let actions: WidgetActions
    let onDrag: (_ ended: Bool) -> Void

    static let width: CGFloat = 320
    private static let scrollThreshold = 12

    @State private var newTitle = ""
    @State private var fading: Set<UUID> = []
    @State private var editingID: UUID?

    var body: some View {
        let pinned = store.pinned
        let others = store.others
        VStack(alignment: .leading, spacing: 0) {
            header
            if let b = model.banner {
                Divider()
                bannerView(b)
            }
            if !model.collapsed {
                if !pinned.isEmpty {
                    Divider()
                    VStack(spacing: 0) { ForEach(pinned) { row($0) } }
                        .padding(.vertical, 4)
                    if pinned.count > Store.pinnedSoftLimit {
                        Text("Pin 了 \(pinned.count) 件，有点多了，挑最要紧的留着。")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 12)
                            .padding(.bottom, 6)
                    }
                }
                Divider()
                foldToggle(othersCount: others.count)
                if model.expanded {
                    othersList(others)
                    addField
                    if store.doneTodayCount > 0 {
                        Divider()
                        Text("今天完成了 \(store.doneTodayCount) 件 ✓")
                            .font(.caption)
                            .foregroundStyle(.green)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                    }
                }
            }
        }
        .frame(width: Self.width)
        .fixedSize()
    }

    // MARK: Header (drag handle)

    private var header: some View {
        HStack(spacing: 6) {
            Button {
                model.collapsed.toggle()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .rotationEffect(.degrees(model.collapsed ? -90 : 0))
                    .frame(width: 12)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help(model.collapsed ? "展开" : "全部收起（包括 Pin 的）")
            Text("待办")
                .font(.system(size: 12, weight: .semibold))
            Text("\(store.openCount)")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            if model.collapsed, !store.pinned.isEmpty {
                Label("\(store.pinned.count)", systemImage: "pin.fill")
                    .labelStyle(.titleAndIcon)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .help("收起了 \(store.pinned.count) 件 Pin 的待办")
            }
            Spacer()
            Menu {
                Toggle("登录时自动启动", isOn: Binding(
                    get: { SMAppService.mainApp.status == .enabled },
                    set: { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            model.show("设置自启动失败", error.localizedDescription)
                        }
                    }
                ))
                Button("打开数据文件夹", action: actions.openDataFolder)
                Divider()
                Button("退出 Focustack", action: actions.quit)
            } label: {
                Image(systemName: "gearshape")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 3)
                .onChanged { _ in onDrag(false) }
                .onEnded { _ in onDrag(true) }
        )
        .help("拖动可移动位置")
    }

    // MARK: Fold toggle / others

    private func foldToggle(othersCount: Int) -> some View {
        Button {
            model.expanded.toggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .rotationEffect(.degrees(model.expanded ? 90 : 0))
                Text(othersCount > 0 ? "其余 \(othersCount) 件" : (model.expanded ? "收起" : "添加待办"))
                Spacer()
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func othersList(_ others: [TaskItem]) -> some View {
        let rows = VStack(spacing: 0) { ForEach(others) { row($0) } }
        if others.count > Self.scrollThreshold {
            ScrollView { rows }.frame(height: 360)
        } else {
            rows
        }
    }

    private var addField: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus")
                .foregroundStyle(.secondary)
            TextField("添加待办，回车确认", text: $newTitle)
                .textFieldStyle(.plain)
                .onSubmit {
                    store.add(newTitle)
                    newTitle = ""
                }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: Rows

    private func row(_ t: TaskItem) -> some View {
        TaskRow(
            task: t,
            fading: fading.contains(t.id),
            editing: editingID == t.id,
            onToggleDone: { toggleDone(t.id) },
            onTogglePin: { store.togglePin(t.id) },
            onStartEdit: { editingID = t.id },
            onRename: { title in
                store.rename(t.id, to: title)
                editingID = nil
            },
            onCancelEdit: { editingID = nil },
            onDelete: { store.delete(t.id) }
        )
    }

    /// Check it off with a short grace period (click again to undo).
    private func toggleDone(_ id: UUID) {
        if fading.contains(id) {
            fading.remove(id)
            return
        }
        fading.insert(id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard fading.contains(id) else { return }
            fading.remove(id)
            store.complete(id)
        }
    }

    private func bannerView(_ b: Banner) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(b.title).font(.headline)
            if let d = b.detail {
                Text(d)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { model.banner = nil }
    }
}

struct TaskRow: View {
    let task: TaskItem
    let fading: Bool
    let editing: Bool
    let onToggleDone: () -> Void
    let onTogglePin: () -> Void
    let onStartEdit: () -> Void
    let onRename: (String) -> Void
    let onCancelEdit: () -> Void
    let onDelete: () -> Void

    @State private var hovering = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button(action: onToggleDone) {
                Image(systemName: fading ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(fading ? Color.green : Color.secondary)
            }
            .buttonStyle(.borderless)
            .help(fading ? "撤销" : "完成")

            if editing {
                TextField("", text: $draft)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit { onRename(draft) }
                    .onExitCommand(perform: onCancelEdit)
                    .onAppear {
                        draft = task.title
                        DispatchQueue.main.async { focused = true }
                    }
            } else {
                Text(task.title)
                    .strikethrough(fading)
                    .foregroundStyle(fading ? .secondary : .primary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2, perform: onStartEdit)
            }

            Button(action: onTogglePin) {
                Image(systemName: task.pinned ? "pin.fill" : "pin")
                    .rotationEffect(.degrees(45))
                    .foregroundStyle(task.pinned ? Color.orange : Color.secondary)
            }
            .buttonStyle(.borderless)
            .opacity(task.pinned || hovering ? 1 : 0.25)
            .help(task.pinned ? "取消 Pin" : "Pin（始终显示）")
        }
        .font(.system(size: 13))
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(hovering ? Color.primary.opacity(0.06) : Color.clear)
        .onHover { hovering = $0 }
        .contextMenu {
            Button(task.pinned ? "取消 Pin" : "Pin", action: onTogglePin)
            Button("重命名", action: onStartEdit)
            Divider()
            Button("删除", action: onDelete)
        }
    }
}

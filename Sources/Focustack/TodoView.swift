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
    @State private var showOlderDone = false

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
                    doneSection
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
            if model.collapsed, store.doneTodayCount > 0 {
                Text("✓\(store.doneTodayCount)")
                    .font(.system(size: 11))
                    .foregroundStyle(.green)
                    .help("今天完成了 \(store.doneTodayCount) 件")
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

    // MARK: Done

    @ViewBuilder private var doneSection: some View {
        let done = store.done
        if !done.isEmpty {
            let cutoff = Store.recentCutoff()
            let recent = done.filter { $0.doneAt! >= cutoff }
            let older = done.filter { $0.doneAt! < cutoff }
            Divider()
            Button {
                model.doneExpanded.toggle()
                if !model.doneExpanded { showOlderDone = false }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(model.doneExpanded ? 90 : 0))
                    Text("✓ 已完成").foregroundStyle(.green)
                    Text("今天 \(store.doneTodayCount) · 本周 \(store.doneThisWeekCount())")
                    Spacer()
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if model.doneExpanded {
                let shown = showOlderDone ? done : recent
                let list = VStack(alignment: .leading, spacing: 0) {
                    ForEach(Self.groupByDay(shown), id: \.day) { group in
                        Text(Self.dayLabel(group.day))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 12)
                            .padding(.top, 6)
                            .padding(.bottom, 2)
                        ForEach(group.items) { t in
                            DoneRow(task: t,
                                    onRestore: { store.restore(t.id) },
                                    onDelete: { store.delete(t.id) })
                        }
                    }
                    if !older.isEmpty && !showOlderDone {
                        Button { showOlderDone = true } label: {
                            Text("更早 \(older.count) 件 ›")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.bottom, 4)
                if shown.count > Self.scrollThreshold {
                    ScrollView { list }.frame(height: 300)
                } else {
                    list
                }
            }
        }
    }

    private static func groupByDay(_ items: [TaskItem]) -> [(day: Date, items: [TaskItem])] {
        let cal = Calendar.current
        var groups: [(day: Date, items: [TaskItem])] = []
        for t in items {
            let day = cal.startOfDay(for: t.doneAt!)
            if groups.last?.day == day { groups[groups.count - 1].items.append(t) } else { groups.append((day, [t])) }
        }
        return groups
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEE"
        return f
    }()

    private static func dayLabel(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "今天" }
        if cal.isDateInYesterday(day) { return "昨天" }
        return dayFormatter.string(from: day)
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

struct DoneRow: View {
    let task: TaskItem
    let onRestore: () -> Void
    let onDelete: () -> Void

    @State private var hovering = false

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button(action: onRestore) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.green.opacity(0.8))
            }
            .buttonStyle(.borderless)
            .help("恢复为未完成")

            Text(task.title)
                .strikethrough()
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onRestore) {
                Image(systemName: "arrow.uturn.backward")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .opacity(hovering ? 1 : 0)
            .help("恢复为未完成")

            Text(task.doneAt.map { Self.timeFormatter.string(from: $0) } ?? "")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(hovering ? Color.primary.opacity(0.06) : Color.clear)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("恢复", action: onRestore)
            Divider()
            Button("删除", action: onDelete)
        }
    }
}

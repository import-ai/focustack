import Foundation
import Combine

struct TaskItem: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var title: String
    var pinned: Bool = false
    var createdAt: Date = Date()
    var doneAt: Date? = nil
    var deletedAt: Date? = nil

    var isOpen: Bool { doneAt == nil && deletedAt == nil }

    init(title: String, pinned: Bool = false) {
        self.title = title
        self.pinned = pinned
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, pinned, createdAt, doneAt, deletedAt
        case list // v1 only: inbox / today / later / done / dropped
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        doneAt = try c.decodeIfPresent(Date.self, forKey: .doneAt)
        deletedAt = try c.decodeIfPresent(Date.self, forKey: .deletedAt)
        // Migrate v1 lists: inbox/today/later become plain open todos.
        switch try c.decodeIfPresent(String.self, forKey: .list) {
        case "done": if doneAt == nil { doneAt = createdAt }
        case "dropped": if deletedAt == nil { deletedAt = Date() }
        default: break
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(pinned, forKey: .pinned)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(doneAt, forKey: .doneAt)
        try c.encodeIfPresent(deletedAt, forKey: .deletedAt)
    }
}

struct AppState: Codable {
    static let currentVersion = 2
    var version: Int = AppState.currentVersion
    /// Display order: newest first.
    var tasks: [TaskItem] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        tasks = try c.decodeIfPresent([TaskItem].self, forKey: .tasks) ?? []
    }
}

final class Store: ObservableObject {
    static let pinnedSoftLimit = 5

    @Published private(set) var state: AppState {
        didSet { save() }
    }

    let directory: URL
    private let url: URL

    init() {
        if let override = ProcessInfo.processInfo.environment["FOCUSTACK_DATA_DIR"] {
            directory = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            directory = support.appendingPathComponent("Focustack", isDirectory: true)
            Self.migrateLegacyDirectory(from: support.appendingPathComponent("FocusStack", isDirectory: true),
                                        to: directory)
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent("state.json")

        guard let data = try? Data(contentsOf: url) else {
            state = AppState()
            return
        }
        let stamp = Int(Date().timeIntervalSince1970)
        if var decoded = try? Self.decoder.decode(AppState.self, from: data) {
            if decoded.version < AppState.currentVersion {
                // Keep the pre-migration file around.
                let backup = directory.appendingPathComponent("state.v\(decoded.version)-backup-\(stamp).json")
                try? FileManager.default.copyItem(at: url, to: backup)
                decoded.version = AppState.currentVersion
                state = decoded
                save()
            } else {
                state = decoded
            }
        } else {
            // Keep the unreadable file instead of silently overwriting it.
            let backup = directory.appendingPathComponent("state.corrupt-\(stamp).json")
            try? FileManager.default.copyItem(at: url, to: backup)
            state = AppState()
        }
    }

    /// The app used to be called FocusStack. Copy (not move) its data on first launch,
    /// so an old build still finds its own file if someone goes back to it.
    static func migrateLegacyDirectory(from old: URL, to new: URL) {
        let fm = FileManager.default
        let newState = new.appendingPathComponent("state.json")
        let oldState = old.appendingPathComponent("state.json")
        guard !fm.fileExists(atPath: newState.path), fm.fileExists(atPath: oldState.path) else { return }
        try? fm.createDirectory(at: new, withIntermediateDirectories: true)
        try? fm.copyItem(at: oldState, to: newState)
    }

    // MARK: Persistence

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    private func save() {
        guard let data = try? Self.encoder.encode(state) else { return }
        try? data.write(to: url, options: .atomic)
    }

    // MARK: Queries

    var pinned: [TaskItem] { state.tasks.filter { $0.isOpen && $0.pinned } }
    var others: [TaskItem] { state.tasks.filter { $0.isOpen && !$0.pinned } }
    var openCount: Int { state.tasks.filter(\.isOpen).count }

    /// Completed and not deleted, most recently completed first.
    var done: [TaskItem] {
        state.tasks.filter { $0.doneAt != nil && $0.deletedAt == nil }
            .sorted { $0.doneAt! > $1.doneAt! }
    }

    var doneTodayCount: Int { doneCount(since: Calendar.current.startOfDay(for: Date())) }

    func doneThisWeekCount(now: Date = Date(), calendar: Calendar = .current) -> Int {
        doneCount(since: calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now)
    }

    /// Start of the day `days - 1` days ago: "the last 7 days" includes today.
    static func recentCutoff(days: Int = 7, now: Date = Date(), calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: now)) ?? now
    }

    private func doneCount(since start: Date) -> Int {
        state.tasks.filter { $0.deletedAt == nil && ($0.doneAt.map { $0 >= start } ?? false) }.count
    }

    // MARK: Mutations

    private func update(_ id: UUID, _ body: (inout TaskItem) -> Void) {
        guard let i = state.tasks.firstIndex(where: { $0.id == id }) else { return }
        var s = state
        body(&s.tasks[i])
        state = s
    }

    private static func clean(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    func add(_ title: String, pinned: Bool = false) {
        guard let t = Self.clean(title) else { return }
        var s = state
        s.tasks.insert(TaskItem(title: t, pinned: pinned), at: 0)
        state = s
    }

    func complete(_ id: UUID) { update(id) { $0.doneAt = Date() } }
    /// Back to open, in its original spot (completing never moves it), pin kept.
    func restore(_ id: UUID) { update(id) { $0.doneAt = nil } }
    func togglePin(_ id: UUID) { update(id) { $0.pinned.toggle() } }
    func delete(_ id: UUID) { update(id) { $0.deletedAt = Date() } }

    func rename(_ id: UUID, to title: String) {
        guard let t = Self.clean(title) else { return }
        update(id) { $0.title = t }
    }
}

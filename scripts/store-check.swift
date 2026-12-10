// Headless sanity check of the todo store. Run: scripts/check.sh
import Foundation

var failures = 0
func expect(_ cond: @autoclosure () -> Bool, _ msg: String, line: Int = #line) {
    if cond() { print("ok   \(msg)") } else { print("FAIL \(msg) (line \(line))"); failures += 1 }
}

let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FOCUSTACK_DATA_DIR"]!)
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let stateURL = dir.appendingPathComponent("state.json")

// --- Migration from v1 (inbox/today/later + interruption stack) ---
let v1 = """
{
  "idleSince": "2026-11-29T10:00:00Z",
  "stack": [{"taskID": "00000000-0000-0000-0000-000000000002", "since": "2026-11-29T10:00:00Z"}],
  "tasks": [
    {"id": "00000000-0000-0000-0000-000000000001", "title": "收件箱的事", "list": "inbox", "createdAt": "2026-11-29T09:00:00Z", "spent": 0},
    {"id": "00000000-0000-0000-0000-000000000002", "title": "今天的事", "list": "today", "createdAt": "2026-11-29T09:00:00Z", "spent": 120},
    {"id": "00000000-0000-0000-0000-000000000003", "title": "以后的事", "list": "later", "createdAt": "2026-11-29T09:00:00Z", "spent": 0},
    {"id": "00000000-0000-0000-0000-000000000004", "title": "做完的事", "list": "done", "createdAt": "2026-11-29T09:00:00Z", "doneAt": "2026-11-29T09:30:00Z", "spent": 0},
    {"id": "00000000-0000-0000-0000-000000000005", "title": "删掉的事", "list": "dropped", "createdAt": "2026-11-29T09:00:00Z", "spent": 0}
  ]
}
"""
try v1.data(using: .utf8)!.write(to: stateURL)

let m = Store()
expect(m.state.version == 2, "migrated to v2")
expect(m.others.map(\.title) == ["收件箱的事", "今天的事", "以后的事"], "inbox/today/later become open todos")
expect(m.pinned.isEmpty, "nothing pinned after migration")
expect(m.state.tasks.count == 5, "done/dropped kept in file")
let backups = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix("state.v1-backup") }
expect(backups.count == 1, "v1 file backed up")
let saved = try String(contentsOf: stateURL, encoding: .utf8)
expect(!saved.contains("\"list\"") && !saved.contains("\"stack\""), "legacy keys dropped on save")

// --- Fresh store behaviour ---
try FileManager.default.removeItem(at: stateURL)
let s = Store()
s.add("A")
s.add("   ")  // ignored
s.add("B")
expect(s.others.map(\.title) == ["B", "A"], "newest first, blank ignored")

s.add("P", pinned: true)
expect(s.pinned.map(\.title) == ["P"], "add pinned")
expect(s.others.map(\.title) == ["B", "A"], "pinned excluded from others")

let a = s.others.first { $0.title == "A" }!.id
s.togglePin(a)
expect(s.pinned.map(\.title) == ["P", "A"], "pin keeps relative order")
s.togglePin(a)
expect(s.others.map(\.title) == ["B", "A"], "unpin returns to others")

s.rename(a, to: "  A2 ")
s.rename(a, to: "   ")  // ignored
expect(s.others.last?.title == "A2", "rename trims, blank ignored")

s.complete(a)
expect(!s.others.contains { $0.id == a }, "completed hidden")
expect(s.doneTodayCount == 1, "done today counted")

let b = s.others.first!.id
s.delete(b)
expect(s.others.isEmpty && s.openCount == 1, "deleted hidden")

let reloaded = Store()
expect(reloaded.pinned.map(\.title) == ["P"] && reloaded.doneTodayCount == 1, "persisted and reloaded")

// --- Done list ---
try FileManager.default.removeItem(at: stateURL)
let d = Store()
d.add("X"); d.add("Y", pinned: true); d.add("Z")
let x = d.others.first { $0.title == "X" }!.id
let y = d.pinned.first!.id
let z = d.others.first { $0.title == "Z" }!.id
d.complete(x); Thread.sleep(forTimeInterval: 0.01)
d.complete(y); Thread.sleep(forTimeInterval: 0.01)
d.complete(z)
expect(d.done.map(\.title) == ["Z", "Y", "X"], "done: most recently completed first")
expect(d.doneTodayCount == 3 && d.doneThisWeekCount() == 3, "done counted today and this week")
d.delete(z)
expect(d.done.map(\.title) == ["Y", "X"] && d.doneTodayCount == 2, "deleted excluded from done")
d.restore(y)
expect(d.pinned.map(\.id) == [y], "restore keeps pin")
d.restore(x)
expect(d.others.map(\.title) == ["X"] && d.done.isEmpty, "restore returns to open")
d.add("W")
expect(d.others.map(\.title) == ["W", "X"], "restored item keeps original position")

var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
let noon = ISO8601DateFormatter().date(from: "2026-12-10T12:00:00Z")!
expect(Store.recentCutoff(days: 7, now: noon, calendar: utc) == ISO8601DateFormatter().date(from: "2026-12-04T00:00:00Z")!,
       "last 7 days = today + 6 previous days")

// --- Copy data from the pre-rename FocusStack folder ---
let legacyRoot = dir.appendingPathComponent("rename", isDirectory: true)
let oldDir = legacyRoot.appendingPathComponent("FocusStack", isDirectory: true)
let newDir = legacyRoot.appendingPathComponent("Focustack", isDirectory: true)
try FileManager.default.createDirectory(at: oldDir, withIntermediateDirectories: true)
try FileManager.default.copyItem(at: stateURL, to: oldDir.appendingPathComponent("state.json"))
Store.migrateLegacyDirectory(from: oldDir, to: newDir)
let copied = try Data(contentsOf: newDir.appendingPathComponent("state.json"))
let original = try Data(contentsOf: stateURL)
expect(copied == original, "old FocusStack data copied to Focustack")
expect(FileManager.default.fileExists(atPath: oldDir.appendingPathComponent("state.json").path), "old data left in place")
try "{}".data(using: .utf8)!.write(to: oldDir.appendingPathComponent("state.json"))
Store.migrateLegacyDirectory(from: oldDir, to: newDir)
let afterSecond = try Data(contentsOf: newDir.appendingPathComponent("state.json"))
expect(afterSecond == copied, "existing Focustack data never overwritten")

print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
exit(failures == 0 ? 0 : 1)

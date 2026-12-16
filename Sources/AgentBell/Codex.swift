import Foundation

// Track requests in the current rollout only. Never infer "done" from silence.
struct Requests {
    var calls = [String: String]()
    var waiting: Bool { !calls.isEmpty }
    mutating func accept(_ entry: Object) {
        guard let p = entry["payload"] as? Object else { return }
        let call = p.string("call_id")
        switch p.string("type") {
        case "function_call":
            let name = p.string("name")
            if ["request_user_input", "request_user_input_async", "request_permissions"].contains(name) {
                calls[call] = name
            }
        case "function_call_output":
            // The async call's immediate acknowledgment is not the user's answer.
            if calls[call] != "request_user_input_async" || !p.string("output").contains("\"accepted\":true") {
                calls.removeValue(forKey: call)
            }
        case "message" where p.string("role") == "user", "task_started", "turn_aborted", "task_complete":
            calls.removeAll()
        default: break
        }
    }
}

private struct Rollout {
    var turn: String
    var path: String
    var offset: UInt64
    var requests = Requests()
    mutating func update() {
        guard let file = FileHandle(forReadingAtPath: path) else { return }
        defer { try? file.close() }
        do {
            try file.seek(toOffset: offset)
            guard let data = try file.readToEnd() else { return }
            var start = data.startIndex
            for end in data.indices where data[end] == 10 {
                if let event = object(data.subdata(in: start..<end)) { requests.accept(event) }
                start = end + 1
            }
            offset += UInt64(start)
        } catch { return }
    }
}

final class CodexSource {
    private let root: URL
    private let cache = Snapshot()
    private var rollouts = [String: Rollout]()
    init(home: URL) { root = home.appendingPathComponent(".codex") }

    func load() throws -> [Chat] {
        let state = root.appendingPathComponent("state_5.sqlite")
        let history = root.appendingPathComponent("thread_history_1.sqlite")
        let locks = root.appendingPathComponent("thread-writer-locks")
        var base = try cache.load(files: [state, history, locks]) {
            let db = try Database(state)
            try db.attach(history, as: "history")
            var chats = [Chat]()
            var live = [String: Rollout]()
            // A read followed by Mark unread can happen between two scans.
            var revision = "NULL"
            try db.query("PRAGMA table_info(thread_read_receipts)") { row in
                if row.text(1) == "revision" { revision = "r.revision" }
            }
            // Ignore bookkeeping-only turns, such as a realtime session closing.
            try db.query("""
            SELECT a.id, coalesce(nullif(a.name,''),nullif(a.title,''),a.preview), a.cwd,
                   t.turn_id, t.status, coalesce(t.completed_at,t.started_at,a.updated_at),
                   CASE WHEN r.last_published_turn=t.turn_id THEN r.first_unread_turn IS NOT NULL END,
                   a.rollout_path, t.rollout_byte_offset, \(revision)
            FROM threads a LEFT JOIN thread_read_receipts r ON r.thread_id=a.id
            JOIN history.thread_turns t ON t.rowid=(
                SELECT rowid FROM history.thread_turns
                WHERE thread_id=a.id AND (first_user_item_id IS NOT NULL OR final_agent_item_id IS NOT NULL)
                ORDER BY rollout_ordinal DESC LIMIT 1
            )
            WHERE a.archived=0 AND a.attached_thread_parent_id IS NULL AND a.source IN
                ('cli','vscode','{"custom":"atlas"}','{"custom":"chatgpt"}')
            """) { row in
                let key = row.text(0), turn = row.text(3)
                var phase: Phase
                switch row.text(4) {
                case "inProgress":
                    let hasWriter = FileManager.default.fileExists(atPath: locks.appendingPathComponent(key + ".lock").path)
                    phase = hasWriter ? .working : .stopped
                    if hasWriter {
                        live[key] = self.rollouts[key].flatMap { $0.turn == turn && $0.path == row.text(7) ? $0 : nil }
                            ?? Rollout(turn: turn, path: row.text(7), offset: UInt64(max(0, row.int(8))))
                    }
                case "completed": phase = .ready
                default: phase = .stopped
                }
                chats.append(Chat(agent: .codex, key: key, title: row.text(1), project: folder(row.text(2)),
                                  phase: phase, date: Date(timeIntervalSince1970: Double(row.int(5))),
                                  turn: turn + "/" + row.text(4), nativeUnread: row.bool(6),
                                  receiptRevision: row.bool(6) == nil || row.text(9).isEmpty ? nil : row.text(9)))
            }
            self.rollouts = live
            return chats
        }
        // A tool request can reach the rollout before SQLite changes.
        for i in base.indices where base[i].phase == .working {
            let key = base[i].key
            rollouts[key]?.update()
            if rollouts[key]?.requests.waiting == true { base[i].phase = .waiting }
        }
        return base
    }
}

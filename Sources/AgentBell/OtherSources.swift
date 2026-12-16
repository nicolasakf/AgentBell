import Foundation

final class OtherSources {
    let home: URL
    private let cursorCache = Snapshot()
    private var cursorTurns = [String: String]()
    private var cursorLive = Set<String>()
    private let gravityCache = Snapshot()
    init(home: URL) { self.home = home }

    func cursor() throws -> [Chat] {
        let url = home.appendingPathComponent("Library/Application Support/Cursor/User/globalStorage/state.vscdb")
        return try cursorCache.load(files: [url]) {
            let db = try Database(url)
            var chats = [Chat]()
            try db.query("""
            SELECT composerId,json_extract(value,'$.name'),json_extract(value,'$.workspaceIdentifier.uri.path'),
                   recency,json_extract(value,'$.hasUnreadMessages'),json_extract(value,'$.hasBlockingPendingActions'),
                   coalesce(json_extract(value,'$.status'),json_extract(value,'$.isGenerating')),
                   coalesce(checkpointAt,lastUpdatedAt,recency,createdAt)
            FROM composerHeaders WHERE isArchived=0 AND isSubagent=0
            AND NOT coalesce(json_extract(value,'$.isDraft'),0)
            """) { row in
                var phase: Phase = .ready
                if row.bool(5) == true { phase = .waiting }
                else if ["1","generating","running","inProgress"].contains(row.text(6)) { phase = .working }
                else if ["error","failed","aborted"].contains(row.text(6)) { phase = .stopped }
                chats.append(Chat(agent: .cursor, key: row.text(0), title: row.text(1), project: folder(row.text(2)),
                                  phase: phase, date: .milliseconds(row.int(3)), turn: row.text(7),
                                  nativeUnread: row.bool(4)))
            }
            // Some builds keep live status only in composerData. Check changed
            // and running composers by ID without scanning that multi-GB table.
            var live = Set<String>()
            if !cursorTurns.isEmpty {
                for i in chats.indices {
                    let item = chats[i]
                    guard item.phase != .waiting,
                          cursorTurns[item.key] != item.turn || cursorLive.contains(item.key) else { continue }
                    try db.query("SELECT json_extract(value,'$.status') FROM cursorDiskKV WHERE key=?",
                                 ["composerData:" + item.key]) { row in
                        switch row.text(0).lowercased() {
                        case "generating", "running", "inprogress", "loading", "streaming":
                            chats[i].phase = .working
                            live.insert(item.key)
                        case "failed", "error", "aborted": chats[i].phase = .stopped
                        default: break
                        }
                    }
                }
            }
            cursorTurns = Dictionary(uniqueKeysWithValues: chats.map { ($0.key, $0.turn) })
            cursorLive = live
            return chats
        }
    }

    func gravity() throws -> [Chat] {
        let url = home.appendingPathComponent(".gemini/antigravity/conversation_summaries.db")
        return try gravityCache.load(files: [url]) {
            let standalone = !FileManager.default.fileExists(atPath: url.path + "-wal")
            let db = try Database(url, standalone: standalone)
            var chats = [Chat]()
            try db.query("""
            SELECT conversation_id,title,status,not_fully_idle,killed,
                   cast(unixepoch(last_modified_time,'subsec') * 1000 as integer),
                   last_user_input_time,step_count,workspace_uris
            FROM conversation_summaries WHERE coalesce(nesting_depth,0)=0
            AND coalesce(parent_conversation_id,'')='' AND (step_count>0 OR not_fully_idle=1)
            """) { row in
                let state = row.text(2)
                let phase: Phase
                if row.bool(4) == true || state.contains("ERROR") { phase = .stopped }
                else if state.contains("WAITING_FOR_USER") || state.contains("APPROVAL") { phase = .waiting }
                else if row.bool(3) == true || state.contains("RUNNING") { phase = .working }
                else { phase = .ready }
                let paths = try? JSONDecoder().decode([String].self, from: Data(row.text(8).utf8))
                chats.append(Chat(agent: .gravity, key: row.text(0), title: row.text(1),
                                  project: folder(paths?.first ?? ""), phase: phase,
                                  date: .milliseconds(row.int(5)), turn: row.text(6) + "/" + row.text(7)))
            }
            return chats
        }
    }
}

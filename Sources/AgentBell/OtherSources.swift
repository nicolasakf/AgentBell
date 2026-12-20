import Foundation

final class OtherSources {
    let home: URL
    private let cursorCache = Snapshot()
    private var cursorMetadata = [URL]()
    private var cursorTurns = [String: String]()
    private var cursorLive = Set<String>()
    private let gravityCache = Snapshot()
    private struct Annotation {
        let stamp: Stamp
        let focus: Int64?
        let markedUnread: Bool?
    }
    private var gravityViews = [String: Annotation]()
    init(home: URL) { self.home = home }

    func cursor() throws -> [Chat] {
        let root = home.appendingPathComponent("Library/Application Support/Cursor")
        let legacy = root.appendingPathComponent("User/globalStorage/state.vscdb")
        let molten = root.appendingPathComponent("molten")
        let index = molten.appendingPathComponent("molten-search-index.sqlite")
        let sidebar = molten.appendingPathComponent("sidebar-state.json")
        let reads = molten.appendingPathComponent("read-cursors.json")
        let files = [legacy, index, sidebar, reads] + cursorMetadata
        return try cursorCache.load(files: files) {
            let hasIndex = Stamp(index) != nil
            var excluded = Set<String>()
            var chats = [Chat]()
            if Stamp(legacy) != nil || !hasIndex {
                chats = try cursorComposers(legacy, excluded: &excluded)
            }
            guard hasIndex else { cursorMetadata = []; return chats }

            // The search index also contains imported history, including archived composers.
            let state = (try? Data(contentsOf: sidebar)).flatMap(object)
            let focus = (try? Data(contentsOf: reads)).flatMap(object)
            excluded.formUnion(state?["archived"] as? [String] ?? [])
            let unread = (state?["unread"] as? [String]).map { Set($0) }
            var byID = Dictionary(uniqueKeysWithValues: chats.map { ($0.key, $0) })
            for key in excluded { byID.removeValue(forKey: key) }

            let db = try Database(index)
            var metadata = [URL]()
            try db.query("""
                SELECT session_id,title,workspace,updated_at,
                       (SELECT max(turn) FROM turns WHERE session=s.id)
                FROM sessions s WHERE host='local' AND side_chat=0 AND project=0
                """) { row in
                let key = row.text(0)
                guard !excluded.contains(key) else { return }
                let old = byID[key]
                let date = Date.milliseconds(row.int(3))
                let title = row.text(1)
                // Keep the original review key and live status on imports and renames.
                if let old, old.date >= date {
                    if !title.isEmpty && (old.title.isEmpty || old.date == date) { byID[key]?.title = title }
                    return
                }
                let turn = row.text(4)
                guard !turn.isEmpty || !title.isEmpty else { return }

                // The local host stores read and archive marks outside the search index.
                // Only follow UUIDs that Cursor itself indexed as local sessions.
                var marked: Bool?
                if UUID(uuidString: key) != nil {
                    let file = home.appendingPathComponent(".grok/agent-host-daemon/sessions/\(key)/meta.json")
                    metadata.append(file)
                    if let data = try? Data(contentsOf: file), let meta = object(data), meta.string("sessionId") == key {
                        if meta.flag("isArchived") { byID.removeValue(forKey: key); return }
                        marked = meta.flag("isUnread")
                    }
                }
                let workspace = row.text(2)
                byID[key] = Chat(agent: .cursor, key: key, title: title.isEmpty ? old?.title ?? "" : title,
                                 project: workspace.isEmpty ? old?.project ?? "" : folder(workspace),
                                 phase: old?.phase ?? .ready, date: date, turn: "molten/" + turn,
                                 nativeUnread: marked)
            }
            cursorMetadata = metadata
            return byID.values.map { item in
                var chat = item
                chat.markedUnread = unread?.contains(chat.key)
                chat.focus = (focus?[chat.key] as? NSNumber)?.int64Value
                return chat
            }
        }
    }

    private func cursorComposers(_ url: URL, excluded: inout Set<String>) throws -> [Chat] {
        let db = try Database(url)
        var chats = [Chat]()
        try db.query("""
        SELECT composerId,json_extract(value,'$.name'),json_extract(value,'$.workspaceIdentifier.uri.path'),
               recency,json_extract(value,'$.hasUnreadMessages'),json_extract(value,'$.hasBlockingPendingActions'),
               coalesce(json_extract(value,'$.status'),json_extract(value,'$.isGenerating')),
               coalesce(checkpointAt,lastUpdatedAt,recency,createdAt),
               isArchived OR isSubagent OR coalesce(json_extract(value,'$.isDraft'),0),
               CASE WHEN coalesce(json_extract(value,'$.name'),'')<>'' THEN 1 ELSE EXISTS(
                   SELECT 1 FROM cursorDiskKV WHERE key>='bubbleId:'||composerId||':'
                       AND key<'bubbleId:'||composerId||';') END
        FROM composerHeaders
        """) { row in
            let key = row.text(0)
            if row.bool(8) == true { excluded.insert(key); return }
            var phase: Phase = .ready
            if row.bool(5) == true { phase = .waiting }
            else if ["1","generating","running","inProgress"].contains(row.text(6)) { phase = .working }
            else if ["error","failed","aborted"].contains(row.text(6)) { phase = .stopped }
            // An unused editor header says nothing about the separate session index.
            if row.bool(9) == false && phase == .ready && row.bool(4) != true { return }
            chats.append(Chat(agent: .cursor, key: key, title: row.text(1), project: folder(row.text(2)),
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

    func gravity() throws -> [Chat] {
        let root = home.appendingPathComponent(".gemini/antigravity")
        let url = root.appendingPathComponent("conversation_summaries.db")
        var chats = try gravityCache.load(files: [url]) {
            let db = try Database(url)
            var chats = [Chat]()
            // Older databases don't distinguish terminal conversations.
            var source = "NULL"
            try db.query("SELECT 1 FROM pragma_table_info('conversation_summaries') WHERE name='source'") { _ in
                source = "source"
            }
            try db.query("""
            SELECT conversation_id,title,status,not_fully_idle,killed,
                   cast(unixepoch(last_modified_time,'subsec') * 1000 as integer),
                   last_user_input_time,step_count,workspace_uris,\(source)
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
                                  date: .milliseconds(row.int(5)), turn: row.text(6) + "/" + row.text(7),
                                  detail: row.text(9) == "CORTEX_TRAJECTORY_SOURCE_CLI" ? "Terminal" : ""))
            }
            return chats
        }

        // Viewing a conversation updates its annotation independently of the database.
        let annotations = root.appendingPathComponent("annotations")
        var views = [String: Annotation]()
        for i in chats.indices {
            let key = chats[i].key
            guard !key.isEmpty, !key.contains("/") else { continue }
            let file = annotations.appendingPathComponent(key + ".pbtxt")
            guard let stamp = Stamp(file) else { continue }
            if let cached = gravityViews[key], cached.stamp == stamp {
                views[key] = cached
            } else if let text = try? String(contentsOf: file, encoding: .utf8) {
                // Quoted titles can look like protobuf fields.
                let fields = text.replacing(/"(?:[^"\\]|\\.)*"/, with: "")
                let focus = Self.gravityViewTime(fields)
                let mark = fields.firstMatch(of: /\bmarked_as_unread\s*:\s*(true|false)\b/)
                let unread = mark.map { $0.1 == "true" } ?? (focus == nil ? nil : false)
                views[key] = Annotation(stamp: stamp, focus: focus, markedUnread: unread)
            }
            chats[i].focus = views[key]?.focus
            chats[i].markedUnread = views[key]?.markedUnread
        }
        gravityViews = views
        return chats
    }

    private static func gravityViewTime(_ fields: String) -> Int64? {
        guard let match = fields.firstMatch(of: /\blast_user_view_time\s*:?\s*\{\s*seconds\s*:\s*(\d+)(?:\s+nanos\s*:\s*(\d+))?\s*\}/),
              let seconds = Int64(match.1), seconds <= Int64.max / 1000 - 1,
              let nanos = Int64(match.2 ?? "0"), nanos < 1_000_000_000 else { return nil }
        return seconds * 1000 + nanos / 1_000_000
    }
}

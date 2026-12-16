import Testing
import Foundation
import SQLite3
@testable import AgentBell

private let time = Date(timeIntervalSince1970: 1000)
private func sample(_ phase: Phase = .ready, turn: String = "one") -> Chat {
    Chat(agent: .codex, key: "abc", title: "Fix a bug", project: "Example", phase: phase, date: time, turn: turn)
}

@Test func bootstrapAndPersistence() throws {
    var ledger = Ledger(since: time.addingTimeInterval(1))
    var chat = sample()
    ledger.observe(chat)
    #expect(!ledger.unread(chat))
    chat.nativeUnread = true
    ledger.observe(chat)
    #expect(ledger.unread(chat))
    ledger.set(chat, unread: false)
    let data = try JSONEncoder().encode(ledger)
    #expect(!String(decoding: data, as: UTF8.self).contains(chat.title))
    ledger = try JSONDecoder().decode(Ledger.self, from: data)
    ledger.observe(chat)
    #expect(!ledger.unread(chat))
    chat.turn = "two"
    ledger.observe(chat)
    #expect(ledger.unread(chat))
}

@Test func automaticReadAndManualUnread() {
    var ledger = Ledger(since: time)
    var chat = sample()
    chat.nativeUnread = true
    ledger.observe(chat)
    chat.nativeUnread = false
    ledger.observe(chat)
    #expect(!ledger.unread(chat))
    ledger.set(chat, unread: true)
    ledger.observe(chat)
    #expect(ledger.unread(chat))
    ledger.set(chat, unread: false)
    #expect(!ledger.unread(chat))
}

@Test func focusMustPostdateReply() {
    var ledger = Ledger(since: time)
    var chat = sample()
    chat.focus = 800000
    ledger.observe(chat)
    chat.focus = 999999
    ledger.observe(chat)
    #expect(ledger.unread(chat))
    chat.focus = 1000001
    ledger.observe(chat)
    #expect(!ledger.unread(chat))
    ledger.set(chat, unread: true)
    ledger.observe(chat)
    #expect(ledger.unread(chat))
    chat.focus = 1000002
    ledger.observe(chat)
    #expect(!ledger.unread(chat))
}

@Test func openedQuestionIsStillWaitingAndANewTurnIsSeparate() {
    var ledger = Ledger(since: time)
    var chat = sample(.waiting)
    ledger.observe(chat)
    ledger.set(chat, unread: false)
    #expect(ledger.count([chat]) == 1)
    #expect(!ledger.unread(chat))
    chat.phase = .working
    ledger.observe(chat)
    #expect(ledger.count([chat]) == 0)
    chat.phase = .ready
    ledger.observe(chat)
    #expect(ledger.count([chat]) == 1)
    let earlier = chat
    chat.turn = "new"
    ledger.observe(chat)
    ledger.set(earlier, unread: false)
    #expect(ledger.unread(chat))
}

@Test func asyncAcknowledgmentIsNotAnAnswer() {
    var r = Requests()
    r.accept(["payload":["type":"function_call","name":"request_user_input_async","call_id":"one"]])
    r.accept(["payload":["type":"function_call_output","call_id":"one","output":"{\"accepted\":true}"]])
    #expect(r.waiting)
    r.accept(["payload":["type":"message","role":"user"]])
    #expect(!r.waiting)
    r.accept(["payload":["type":"function_call","name":"request_permissions","call_id":"two"]])
    #expect(r.waiting)
    r.accept(["payload":["type":"function_call_output","call_id":"two"]])
    #expect(!r.waiting)
}

@Test func claudeMarkersAndArchive() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let root = home.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions/a/b")
    let input = root.appendingPathComponent("waiting-input")
    try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
    let file = root.appendingPathComponent("local_abc.json")
    let marker = input.appendingPathComponent("local_abc.json")
    try Data(#"{"sessionId":"local_abc","lastTurnEdgeAt":20000,"lastAssistantUuid":"x"}"#.utf8).write(to: file)
    let reader = ClaudeSource(home: home)
    let chat = try #require(reader.load().first)
    #expect(chat.phase == .ready)
    #expect(chat.link?.absoluteString == "claude://code/continue?session=local_abc")
    try Data("{}".utf8).write(to: marker)
    #expect(try reader.load().first?.phase == .waiting)
    try FileManager.default.removeItem(at: marker)
    #expect(try reader.load().first?.phase == .ready)
    try Data(#"{"sessionId":"local_abc","isArchived":true}"#.utf8).write(to: file)
    #expect(try reader.load().isEmpty)
}

func sql(_ url: URL, _ command: String) throws {
    var db: OpaquePointer?
    defer { sqlite3_close(db) }
    guard sqlite3_open(url.path, &db) == SQLITE_OK,
          sqlite3_exec(db, command, nil, nil, nil) == SQLITE_OK else {
        throw SourceError(String(cString: sqlite3_errmsg(db)))
    }
}

@Test func codexLifecycleWithRealSQLite() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let root = home.appendingPathComponent(".codex")
    let locks = root.appendingPathComponent("thread-writer-locks")
    try FileManager.default.createDirectory(at: locks, withIntermediateDirectories: true)
    let state = root.appendingPathComponent("state_5.sqlite")
    let history = root.appendingPathComponent("thread_history_1.sqlite")
    let path = root.appendingPathComponent("rollout.jsonl")
    try Data().write(to: locks.appendingPathComponent("abc.lock"))
    try Data(("{\"payload\":{\"type\":\"function_call\",\"call_id\":\"x\",\"name\":\"request_user_input\"}}\n").utf8).write(to: path)
    try sql(state, """
        CREATE TABLE threads(id,name,title,preview,cwd,updated_at,rollout_path,archived,attached_thread_parent_id,source);
        INSERT INTO threads VALUES ('abc','Name','Title','','/Example',20,'\(path.path)',0,NULL,'vscode');
        CREATE TABLE thread_read_receipts(thread_id,last_published_turn,first_unread_turn,revision);
        """)
    try sql(history, """
        CREATE TABLE thread_turns(thread_id,turn_id,rollout_ordinal,status,started_at,completed_at,first_user_item_id,final_agent_item_id,rollout_byte_offset);
        INSERT INTO thread_turns VALUES ('abc','one',1,'inProgress',10,NULL,'u',NULL,0);
        """)
    let reader = CodexSource(home: home)
    #expect(try reader.load().first?.phase == .waiting)
    let handle = try FileHandle(forWritingTo: path)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data(#"{"payload":{"type":"function_call_output","call_id":"x"}}"#.utf8))
    #expect(try reader.load().first?.phase == .waiting)
    try handle.write(contentsOf: Data([10]))
    try handle.close()
    #expect(try reader.load().first?.phase == .working)
    try sql(history, """
        UPDATE thread_turns SET status='completed',completed_at=20,final_agent_item_id='m';
        INSERT INTO thread_turns VALUES ('abc','metadata',2,'completed',30,30,NULL,NULL,1);
        """)
    try sql(state, "INSERT INTO thread_read_receipts VALUES ('abc','one','one','r1')")
    let chat = try #require(reader.load().first)
    #expect(chat.nativeUnread == true)
    #expect(chat.phase == .ready)
    #expect(chat.link?.absoluteString == "codex://threads/abc")
    var ledger = Ledger()
    ledger.observe(chat)
    ledger.set(chat, unread: false)
    ledger.observe(try #require(reader.load().first))
    #expect(!ledger.unread(chat))
    try sql(state, "UPDATE thread_read_receipts SET revision='r2'")
    ledger.observe(try #require(reader.load().first))
    #expect(ledger.unread(chat))
    try sql(state, "UPDATE thread_read_receipts SET first_unread_turn=NULL")
    ledger.observe(try #require(reader.load().first))
    #expect(!ledger.unread(chat))
    ledger.set(chat, unread: false)
    try sql(state, "UPDATE thread_read_receipts SET first_unread_turn='one'")
    ledger.observe(try #require(reader.load().first))
    #expect(ledger.unread(chat))
}

@Test func codexStateAndHistoryReopenIndependentlyAfterIdle() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let root = home.appendingPathComponent(".codex")
    try FileManager.default.createDirectory(at: root.appendingPathComponent("thread-writer-locks"), withIntermediateDirectories: true)
    let state = root.appendingPathComponent("state_5.sqlite")
    let history = root.appendingPathComponent("thread_history_1.sqlite")
    try sql(state, """
        PRAGMA journal_mode=WAL;
        CREATE TABLE threads(id,name,title,preview,cwd,updated_at,rollout_path,archived,attached_thread_parent_id,source);
        INSERT INTO threads VALUES ('abc','Name','Title','','/Example',20,'',0,NULL,'cli');
        CREATE TABLE thread_read_receipts(thread_id,last_published_turn,first_unread_turn);
        """)
    try sql(history, """
        PRAGMA journal_mode=WAL;
        CREATE TABLE thread_turns(thread_id,turn_id,rollout_ordinal,status,started_at,completed_at,first_user_item_id,final_agent_item_id,rollout_byte_offset);
        INSERT INTO thread_turns VALUES ('abc','one',1,'completed',10,20,'u','m',0);
        """)
    let reader = CodexSource(home: home)
    // macOS SQLite can keep sidecars after close. Simulate Codex closing cleanly.
    func makeIdle(_ url: URL) throws {
        try sql(url, "PRAGMA wal_checkpoint(TRUNCATE)")
        for suffix in ["-wal", "-shm"] where FileManager.default.fileExists(atPath: url.path + suffix) {
            try FileManager.default.removeItem(atPath: url.path + suffix)
        }
    }
    func checkIdle(_ url: URL) {
        for suffix in ["-wal", "-shm"] {
            #expect(!FileManager.default.fileExists(atPath: url.path + suffix))
        }
    }
    // Keep the writer open so the latest commit is only in the WAL.
    func withWriter(_ url: URL, _ update: String, read: () throws -> Void) throws {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        try #require(sqlite3_open(url.path, &db) == SQLITE_OK)
        try #require(sqlite3_exec(db, update, nil, nil, nil) == SQLITE_OK)
        try #require(FileManager.default.fileExists(atPath: url.path + "-wal"))
        try read()
    }

    try makeIdle(state)
    try makeIdle(history)
    #expect(try reader.load().first?.phase == .ready)
    checkIdle(state)
    checkIdle(history)
    try withWriter(history, "UPDATE thread_turns SET status='interrupted'") {
        #expect(try reader.load().first?.phase == .stopped)
        checkIdle(state)
        try withWriter(state, "UPDATE threads SET name='Updated'") {
            let chat = try #require(reader.load().first)
            #expect(chat.title == "Updated")
            #expect(chat.phase == .stopped)
        }
    }
    try makeIdle(history)
    try withWriter(state, "UPDATE threads SET name='Renamed'") {
        let chat = try #require(reader.load().first)
        #expect(chat.title == "Renamed")
        checkIdle(history)
    }
    try makeIdle(state)
    #expect(try reader.load().first?.title == "Renamed")
    checkIdle(state)
    checkIdle(history)
}

@Test func focusBeforeFirstPollCountsAsSeen() {
    var ledger = Ledger(since: time)
    var chat = sample()
    chat.focus = 1000010
    ledger.observe(chat)
    #expect(!ledger.unread(chat))
    chat.date = time.addingTimeInterval(10)
    chat.turn = "another"
    ledger.observe(chat)
    #expect(ledger.unread(chat))
}

@Test func secondaryProviders() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let gravity = home.appendingPathComponent(".gemini/antigravity/conversation_summaries.db")
    let cursor = home.appendingPathComponent("Library/Application Support/Cursor/User/globalStorage/state.vscdb")
    for url in [gravity, cursor] {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }
    try sql(gravity, """
        CREATE TABLE conversation_summaries(conversation_id,title,status,not_fully_idle,killed,last_modified_time,
        last_user_input_time,step_count,workspace_uris,nesting_depth,parent_conversation_id);
        INSERT INTO conversation_summaries VALUES ('a','Parent','CASCADE_RUN_STATUS_RUNNING',1,0,
        '2026-11-11 04:05:06+00:00','abc',2,'',0,'');
        INSERT INTO conversation_summaries VALUES ('b','Child','CASCADE_RUN_STATUS_IDLE',0,0,
        '2026-11-11 04:05:06+00:00','abc',4,'',1,'a');
        """)
    try sql(cursor, """
        CREATE TABLE composerHeaders(composerId,value,recency,checkpointAt,lastUpdatedAt,createdAt,isArchived,isSubagent);
        INSERT INTO composerHeaders VALUES ('id','{"hasUnreadMessages":true}',100,NULL,100,100,0,0);
        CREATE TABLE cursorDiskKV(key,value);
        INSERT INTO cursorDiskKV VALUES ('composerData:id','{"status":"generating"}');
        INSERT INTO cursorDiskKV VALUES ('bubbleId:id:message','{}');
        INSERT INTO composerHeaders VALUES ('blank','{}',200,NULL,NULL,200,0,0);
        """)
    let source = OtherSources(home: home)
    #expect(try source.gravity().map(\.phase) == [.working])
    #expect(try source.cursor().map(\.key) == ["id"])
    #expect(try source.cursor().first?.nativeUnread == true)
    try sql(cursor, "UPDATE composerHeaders SET lastUpdatedAt=120")
    #expect(try source.cursor().first?.phase == .working)
    try sql(cursor, "UPDATE composerHeaders SET value='{\"hasBlockingPendingActions\":true}'")
    #expect(try source.cursor().first?.phase == .waiting)
    try sql(gravity, "UPDATE conversation_summaries SET status='CASCADE_RUN_STATUS_IDLE',not_fully_idle=0")
    #expect(try source.gravity().map(\.phase) == [.ready])
}

@Test func bellSeparatesReadStateFromActivity() {
    var ledger = Ledger(since: time)
    let chats: [Chat] = [Phase.waiting, .stopped, .working, .ready].map {
        Chat(agent: .codex, key: $0.rawValue, title: "Demo", project: "Demo", phase: $0, date: time, turn: "turn")
    }
    for chat in chats { ledger.observe(chat) }
    let initial = BellStatus(chats: chats, ledger: ledger)
    #expect(initial.activity == .waiting)
    #expect(initial.unread == 3)
    ledger.set(chats[0], unread: false)
    let opened = BellStatus(chats: chats, ledger: ledger)
    #expect(opened.activity == .waiting)
    #expect(opened.unread == 2)
    #expect(BellStatus(chats: [chats[0]], ledger: ledger).unread == 0)
    let remaining = Array(chats.dropFirst())
    #expect(BellStatus(chats: remaining, ledger: ledger).activity == .interrupted)
    ledger.set(chats[1], unread: false)
    let running = BellStatus(chats: remaining, ledger: ledger)
    #expect(running.activity == .working)
    #expect(running.unread == 1)
    #expect(BellStatus(chats: [chats[3]], ledger: ledger).activity == .idle)
    #expect(BellStatus(chats: [], ledger: ledger).activity == .idle)
}

@Test func savedChatsStayQuiet() throws {
    var ledger = Ledger(since: time)
    var chat = sample(.waiting)
    ledger.observe(chat)
    ledger.setSaved(chat, true)
    #expect(ledger.count([chat]) == 0)
    // Neither a new question nor a new reply brings it back.
    chat.turn = "two"
    ledger.observe(chat)
    for phase in Phase.allCases {
        chat.phase = phase
        let status = BellStatus(chats: [chat], ledger: ledger)
        #expect(status.activity == .idle)
        #expect(status.unread == 0 && status.saved == 1)
        #expect(!ledger.needsAttention(chat))
    }
    ledger = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
    #expect(ledger.isSaved(chat))
    ledger.setSaved(chat, false)
    #expect(!ledger.isSaved(chat))
    #expect(ledger.unread(chat))
}

@Test func savingMarksTheCurrentReplyRead() {
    var ledger = Ledger(since: time)
    let chat = sample()
    ledger.observe(chat)
    #expect(ledger.unread(chat))
    ledger.setSaved(chat, true)
    ledger.setSaved(chat, false)
    #expect(!ledger.unread(chat))
}

@Test func historyWrittenBeforeSavedStillLoads() throws {
    let old = try JSONDecoder().decode(Ledger.self, from: Data(#"{"since":0,"entries":{}}"#.utf8))
    #expect(!old.isSaved(sample()))
}

@Test @MainActor func bellTurnsGrayWhenOnlySavedChatsRemain() throws {
    var ledger = Ledger(since: time)
    let chat = sample()
    ledger.observe(chat)
    #expect(try #require(BellStatus(chats: [], ledger: ledger).image()).isTemplate)
    ledger.setSaved(chat, true)
    #expect(try #require(BellStatus(chats: [chat], ledger: ledger).image()).isTemplate == false)
}

@Test @MainActor func bellColorsUseNonTemplateSymbols() throws {
    for phase in Phase.allCases {
        var ledger = Ledger(since: time)
        let chat = sample(phase)
        ledger.observe(chat)
        let image = try #require(BellStatus(chats: [chat], ledger: ledger).image())
        #expect(image.isTemplate == (phase == .ready))
    }
}

@Test func missingAgentsAreHiddenWithoutIssues() async throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)

    let empty = await Monitor(home: home).scan()
    #expect(empty.installed.isEmpty)
    #expect(empty.issues.isEmpty)

    try FileManager.default.createDirectory(at: home.appendingPathComponent(".codex"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: home.appendingPathComponent(".claude/sessions"), withIntermediateDirectories: true)
    let partial = await Monitor(home: home).scan()
    #expect(partial.installed == [.codex, .claude])
    // Codex is present but has no database yet, which is a real issue worth showing.
    #expect(partial.issues[.codex] != nil)
    #expect(partial.issues[.cursor] == nil && partial.issues[.gravity] == nil)
}

import Foundation
import Testing
@testable import AgentBell

private struct CursorFixture {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var root: URL { home.appendingPathComponent("Library/Application Support/Cursor") }
    var legacy: URL { root.appendingPathComponent("User/globalStorage/state.vscdb") }
    var molten: URL { root.appendingPathComponent("molten") }
    var index: URL { molten.appendingPathComponent("molten-search-index.sqlite") }

    init() throws {
        try FileManager.default.createDirectory(at: molten, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: legacy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try sql(index, """
            PRAGMA journal_mode=WAL;
            CREATE TABLE sessions(id INTEGER PRIMARY KEY, session_id TEXT UNIQUE, host, title, workspace, updated_at, side_chat, project);
            CREATE TABLE turns(session, turn, PRIMARY KEY(session,turn));
            """)
    }
}

@Test func cursorMergesImportedAndNewSessions() throws {
    let f = try CursorFixture()
    defer { try? FileManager.default.removeItem(at: f.home) }
    try sql(f.legacy, """
        CREATE TABLE composerHeaders(composerId,value,recency,checkpointAt,lastUpdatedAt,createdAt,isArchived,isSubagent);
        CREATE TABLE cursorDiskKV(key PRIMARY KEY,value);
        INSERT INTO composerHeaders VALUES
            ('editor','{}',900,NULL,NULL,900,0,0),
            ('same','{"name":"Before","hasUnreadMessages":true}',100,99,100,10,0,0),
            ('old','{"name":"Editor only"}',200,NULL,200,10,0,0),
            ('resumed','{"name":"Old title"}',300,NULL,300,10,0,0),
            ('archived','{"name":"Archived"}',100,NULL,100,10,1,0),
            ('child','{"name":"Child"}',100,NULL,100,10,0,1),
            ('draft','{"isDraft":true}',100,NULL,100,10,0,0);
        """)
    try sql(f.index, """
        INSERT INTO sessions VALUES
            (1,'new','local','New session','/work/Example',700,0,0),
            (2,'same','local','Renamed','',100,0,0),
            (3,'resumed','local','Continued','',600,0,0),
            (4,'archived','local','Archived','',500,0,0),
            (5,'child','local','Child','',500,0,0),
            (6,'draft','local','Draft','',500,0,0),
            (7,'editor','local','Recovered','',400,0,0);
        INSERT INTO turns VALUES (1,0),(2,0),(3,1),(4,0),(5,0),(6,0),(7,0);
        """)
    let list = try OtherSources(home: f.home).cursor()
    #expect(list.map(\.key).sorted() == ["editor", "new", "old", "resumed", "same"])
    let newest = try #require(list.max { $0.date < $1.date })
    #expect(newest.title == "New session" && newest.project == "Example")
    let imported = try #require(list.first { $0.key == "same" })
    #expect(imported.title == "Renamed" && imported.turn == "99" && imported.nativeUnread == true)
    #expect(list.first { $0.key == "resumed" }?.title == "Continued")
    #expect(list.first { $0.key == "editor" }?.title == "Recovered")
    let sidebar = f.molten.appendingPathComponent("sidebar-state.json")
    var ledger = Ledger()
    ledger.observe(imported)
    ledger.set(imported, unread: false)
    let source = OtherSources(home: f.home)
    try Data(#"{"unread":["same"]}"#.utf8).write(to: sidebar)
    let marked = try #require(source.cursor().first { $0.key == "same" })
    ledger.observe(marked)
    #expect(ledger.unread(marked))
    try Data(#"{"unread":[]}"#.utf8).write(to: sidebar, options: .atomic)
    ledger.observe(try #require(source.cursor().first { $0.key == "same" }))
    #expect(!ledger.unread(marked))
}

@Test func cursorIndexRefreshesWithoutLegacyDatabase() throws {
    let f = try CursorFixture()
    defer { try? FileManager.default.removeItem(at: f.home) }
    try sql(f.index, """
        INSERT INTO sessions VALUES
            (1,'local','local','Initial','',100,0,0),
            (2,'side','local','Side chat','',100,1,0),
            (3,'project','local','Project','',100,0,1),
            (4,'empty','local','','',100,0,0);
        INSERT INTO turns VALUES (1,0),(2,0),(3,0);
        """)
    let source = OtherSources(home: f.home)
    let initial = try source.cursor()
    #expect(initial.map(\.key) == ["local"])
    let first = try #require(initial.first)
    try sql(f.index, "UPDATE sessions SET title='New title',updated_at=200 WHERE id=1")
    let renamed = try #require(try source.cursor().first)
    #expect(renamed.title == "New title" && renamed.turn == first.turn)
    try sql(f.index, "INSERT INTO turns VALUES (1,1)")
    #expect(try source.cursor().first?.turn != first.turn)
    try Data(#"{"local":300}"#.utf8).write(to: f.molten.appendingPathComponent("read-cursors.json"))
    #expect(try source.cursor().first?.focus == 300)
    try Data(#"{"archived":["local"]}"#.utf8).write(to: f.molten.appendingPathComponent("sidebar-state.json"))
    #expect(try source.cursor().isEmpty)
}

@Test func cursorHostMarksRefreshIndependentlyOfTitles() throws {
    let f = try CursorFixture()
    defer { try? FileManager.default.removeItem(at: f.home) }
    let key = UUID().uuidString.lowercased()
    let directory = f.home.appendingPathComponent(".grok/agent-host-daemon/sessions/\(key)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let meta = directory.appendingPathComponent("meta.json")
    try sql(f.index, """
        INSERT INTO sessions VALUES (1,'\(key)','local','Already reviewed','',100,0,0);
        INSERT INTO turns VALUES (1,0);
        """)
    try Data(#"{"sessionId":"\#(key)","isArchived":false}"#.utf8).write(to: meta)
    let source = OtherSources(home: f.home)
    var ledger = Ledger(since: .milliseconds(0))
    let chat = try #require(try source.cursor().first)
    ledger.observe(chat)
    #expect(!ledger.unread(chat))
    ledger.set(chat, unread: false)
    try Data(#"{"sessionId":"\#(key)","isUnread":true}"#.utf8).write(to: meta, options: .atomic)
    ledger.observe(try #require(try source.cursor().first))
    #expect(ledger.unread(chat))
    try Data(#"{"sessionId":"\#(key)","isArchived":true}"#.utf8).write(to: meta, options: .atomic)
    #expect(try source.cursor().isEmpty)
}

@Test func cursorOpensTheSelectedAgentAndWaitsForItsReadReceipt() {
    func chat(_ id: String) -> Chat {
        Chat(agent: .cursor, key: id, title: "Same title", project: "Example", phase: .ready,
             date: Date(), turn: "molten/1", nativeUnread: true)
    }
    let id = UUID().uuidString.lowercased()
    let selected = chat(id)
    #expect(selected.link?.absoluteString == "cursor://anysphere.cursor-deeplink/agent?id=\(id)")
    #expect(selected.link != chat(UUID().uuidString).link)
    #expect(!selected.marksReadOnOpen)
    #expect(chat("").link == nil)
    #expect(chat(id + "&id=other").link == nil)
}

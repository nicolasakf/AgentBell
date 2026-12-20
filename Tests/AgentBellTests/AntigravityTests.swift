import Foundation
import Testing
@testable import AgentBell

@Test func antigravityViewClearsOnlyTheViewedReply() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let root = home.appendingPathComponent(".gemini/antigravity")
    let annotations = root.appendingPathComponent("annotations")
    try FileManager.default.createDirectory(at: annotations, withIntermediateDirectories: true)
    let db = root.appendingPathComponent("conversation_summaries.db")
    try sql(db, """
        CREATE TABLE conversation_summaries(conversation_id,title,status,not_fully_idle,killed,last_modified_time,
        last_user_input_time,step_count,workspace_uris,nesting_depth,parent_conversation_id);
        INSERT INTO conversation_summaries VALUES
        ('a','First','IDLE',0,0,'2026-01-01 00:00:00.500','abc',2,'',0,''),
        ('b','Second','IDLE',0,0,'2026-01-01 00:00:00.500','abc',2,'',0,'');
        """)
    let source = OtherSources(home: home)
    var ledger = Ledger(since: .distantPast)
    let file = annotations.appendingPathComponent("a.pbtxt")
    func observe(_ text: String) throws -> Chat {
        try text.write(to: file, atomically: true, encoding: .utf8)
        let chats = try source.gravity()
        for chat in chats { ledger.observe(chat) }
        let other = try #require(chats.first { $0.key == "b" })
        #expect(ledger.unread(other))
        return try #require(chats.first { $0.key == "a" })
    }

    let stale = try observe(#"title:"last_user_view_time:{seconds:1900000000}"  last_user_view_time:{seconds:1767225600  nanos:499000000}"#)
    #expect(stale.focus == 1767225600499)
    #expect(ledger.unread(stale))
    let malformed = try observe("last_user_view_time:{seconds:9223372036854775807}")
    #expect(malformed.focus == nil)
    #expect(ledger.unread(malformed))

    // Only the annotation changes when a user opens the chat in Antigravity.
    let text = "last_user_view_time:{seconds:1767225600 nanos:501000000}"
    let seen = try observe(text)
    #expect(!ledger.unread(seen))
    #expect(ledger.count(try source.gravity()) == 1)
    ledger.set(seen, unread: true)
    _ = try observe("last_user_view_time:{")
    let unchanged = try observe(text)
    #expect(ledger.unread(unchanged))
    let reopened = try observe("last_user_view_time {\n  seconds: 1767225601\n}")
    #expect(!ledger.unread(reopened))
    ledger.set(reopened, unread: false)
    let mark = "last_user_view_time:{seconds:1767225601} marked_as_unread: true"
    let marked = try observe(mark)
    #expect(ledger.unread(marked))
    ledger.set(marked, unread: false)
    _ = try observe(mark)
    #expect(!ledger.unread(marked))
    _ = try observe(#"title:"marked_as_unread:true" last_user_view_time:{seconds:1767225601}"#)
    _ = try observe(mark)
    #expect(ledger.unread(marked))
    _ = try observe("marked_as_unread:false last_user_view_time:{seconds:1767225601}")
    #expect(!ledger.unread(marked))

    try sql(db, "UPDATE conversation_summaries SET step_count=3,last_modified_time='2026-01-01 00:00:02' WHERE conversation_id='a'")
    let next = try #require(source.gravity().first { $0.key == "a" })
    ledger.observe(next)
    #expect(ledger.unread(next))
}

@Test func readPolicyForSuccessfulOpens() {
    func chat(_ agent: Agent) -> Chat {
        Chat(agent: agent, key: "local_abc", title: "", project: "", phase: .ready, date: Date(), turn: "1")
    }
    #expect(chat(.gravity).marksReadOnOpen)
    #expect(chat(.codex).marksReadOnOpen)
    #expect(chat(.claude).marksReadOnOpen)
    #expect(!chat(.cursor).marksReadOnOpen)
}

@Test func antigravityRequiresTheExactConversation() throws {
    let id = UUID().uuidString.lowercased()
    let other = UUID().uuidString.lowercased()
    let hub = "http://127.0.0.1:42123"
    func matches(_ address: String) throws -> Bool {
        AntigravityNavigation.matches(try #require(URL(string: address)), id: id)
    }
    #expect(try matches("\(hub)/c/\(id)?tab=changes"))
    #expect(try !matches("\(hub)/c/\(other)?focused=\(id)"))
    #expect(try !matches("\(hub)/c/\(id)-other"))
    #expect(try !matches("\(hub)/"))
    #expect(try !matches("https://example.com/c/\(id)"))
    #expect(!AntigravityNavigation.matchesResult(["Same title", other], id: id))
    #expect(!AntigravityNavigation.matchesResult(["Same title", id + "-other"], id: id))
    #expect(AntigravityNavigation.matchesResult(["Same title", id, "5d"], id: id))
}

@Test func antigravityTerminalChatsHaveTheirOwnResumeCommand() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let root = home.appendingPathComponent(".gemini/antigravity")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let id = UUID().uuidString.lowercased()
    try sql(root.appendingPathComponent("conversation_summaries.db"), """
        CREATE TABLE conversation_summaries(conversation_id,title,status,not_fully_idle,killed,last_modified_time,
        last_user_input_time,step_count,workspace_uris,nesting_depth,parent_conversation_id,source);
        INSERT INTO conversation_summaries VALUES
        ('\(id)','CLI','IDLE',0,0,'2026-01-01','a',2,'',0,'','CORTEX_TRAJECTORY_SOURCE_CLI'),
        ('invalid id','Invalid','IDLE',0,0,'2026-01-01','b',2,'',0,'','CORTEX_TRAJECTORY_SOURCE_CLI'),
        ('desktop','Desktop','IDLE',0,0,'2026-01-01','c',2,'',0,'',NULL);
        """)
    let chats = try OtherSources(home: home).gravity()
    let cli = try #require(chats.first { $0.key == id })
    #expect(cli.resumeCommand == "agy --conversation \(id)")
    #expect(!cli.marksReadOnOpen)
    #expect(chats.first { $0.key == "invalid id" }?.resumeCommand == nil)
    #expect(chats.first { $0.key == "desktop" }?.marksReadOnOpen == true)
}

import Foundation
import Testing
@testable import AgentBell

private let key = Array("_https://claude.ai\0\u{1}epitaxy-unread-v1".utf8)

private func number(_ n: Int, bytes: Int) -> [UInt8] {
    (0..<bytes).map { UInt8(truncatingIfNeeded: n >> ($0 * 8)) }
}

private func value(_ marked: Bool) -> [UInt8] {
    let ids = marked ? #""local_abc""# : ""
    return [1] + Array(#"{"state":{"explicitUnreadIds":[\#(ids)]}}"#.utf8)
}

private func batch(_ sequence: Int, marked: Bool) -> [UInt8] {
    let data = value(marked)
    let header = number(sequence, bytes: 8) + number(1, bytes: 4)
    let name = [UInt8(1), UInt8(key.count)] + key
    return header + name + [UInt8(data.count)] + data
}

private func fragment(_ bytes: [UInt8], kind: UInt8 = 1) -> [UInt8] {
    [0, 0, 0, 0] + number(bytes.count, bytes: 2) + [kind] + bytes
}

@Test func claudeDesktopManualUnreadWithoutChangingSession() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let root = home.appendingPathComponent("Library/Application Support/Claude")
    let workspace = root.appendingPathComponent("claude-code-sessions/a/b")
    let directory = root.appendingPathComponent("Local Storage/leveldb")
    for folder in [workspace, directory] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    let session = workspace.appendingPathComponent("local_abc.json")
    try Data(#"{"sessionId":"local_abc","lastTurnEdgeAt":20000,"lastFocusedAt":30000}"#.utf8).write(to: session)
    let log = directory.appendingPathComponent("000010.log")
    let source = ClaudeSource(home: home)
    var ledger = Ledger(since: .distantPast)
    func scan() throws -> Chat {
        let chat = try #require(source.load().first)
        ledger.observe(chat)
        return chat
    }
    let chat = try scan()
    ledger.set(chat, unread: false)
    let update = fragment(batch(10, marked: true))
    try Data(update).write(to: log)
    #expect(try scan().markedUnread == true)
    #expect(ledger.unread(chat))
    ledger.set(chat, unread: false)
    _ = try scan()
    #expect(!ledger.unread(chat))
    let read = update + fragment(batch(11, marked: false))
    try Data(read).write(to: log, options: .atomic)
    #expect(try scan().markedUnread == false)
    try Data(read + fragment(batch(12, marked: true))).write(to: log, options: .atomic)
    _ = try scan()
    #expect(ledger.unread(chat))
    try Data(fragment(batch(13, marked: false))).write(to: log, options: .atomic)
    _ = try scan()
    #expect(!ledger.unread(chat))
}

@Test func claudeCompactedTableAndNewerLog() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let reader = ClaudeUnread()
    let internalKey = key + [1] + number(20, bytes: 7)
    func block(_ data: [UInt8]) -> [UInt8] {
        let header = [UInt8(0), UInt8(internalKey.count), UInt8(data.count)]
        return header + internalKey + data + [0,0,0,0,1,0,0,0]
    }
    // One Snappy literal followed by a plain index block.
    let plain = block(value(true))
    let compressed = [UInt8(plain.count), 240, UInt8(plain.count - 1)] + plain
    let table = compressed + [1,0,0,0,0]
    let index = block([0, UInt8(compressed.count)])
    let footer = [UInt8(0), 0, UInt8(table.count), UInt8(index.count)] + Array(repeating: UInt8(0), count: 36)
    let magic: [UInt8] = [0x57,0xfb,0x80,0x8b,0x24,0x75,0x47,0xdb]
    try Data(table + index + [0,0,0,0,0] + footer + magic).write(to: root.appendingPathComponent("000021.ldb"))
    let log = root.appendingPathComponent("000022.log")
    try Data(fragment(batch(19, marked: false))).write(to: log)
    #expect(reader.load(root) == ["local_abc"])
    try Data(fragment(batch(21, marked: false)).dropLast()).write(to: log, options: .atomic)
    #expect(reader.load(root) == ["local_abc"])
    try Data(fragment(batch(21, marked: false))).write(to: log, options: .atomic)
    #expect(reader.load(root) == [])
}

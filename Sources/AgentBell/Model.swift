import Foundation

enum Agent: String, CaseIterable, Codable, Sendable {
    case codex = "Codex", claude = "Claude Code", cursor = "Cursor", gravity = "Antigravity"
    var bundle: String {
        switch self {
        case .codex: "com.openai.codex"
        case .claude: "com.anthropic.claudefordesktop"
        case .cursor: "com.todesktop.230313mzl4w4u92"
        case .gravity: "com.google.antigravity"
        }
    }
    // An agent counts as installed when any of these folders exists. Chats are read from inside them.
    func roots(home: URL) -> [URL] {
        switch self {
        case .codex: [home.appendingPathComponent(".codex")]
        case .claude: [home.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions"),
                       home.appendingPathComponent(".claude/sessions")]
        case .cursor: [home.appendingPathComponent("Library/Application Support/Cursor")]
        case .gravity: [home.appendingPathComponent(".gemini/antigravity")]
        }
    }
}

enum Phase: String, Sendable, CaseIterable {
    case waiting = "Needs you", stopped = "Interrupted", ready = "Ready for review", working = "Working"
    var active: Bool { self == .working || self == .waiting }
}

struct Chat: Identifiable, Equatable, Sendable {
    let agent: Agent
    let key: String
    var title: String
    var project: String
    var phase: Phase
    var date: Date
    // Identifies a particular response, independently of renames, focus and sorting.
    var turn: String
    var nativeUnread: Bool? = nil
    // Explicit marks are separate from automatic receipts. An empty list of
    // marks says nothing about whether a newly arrived reply has been seen.
    var markedUnread: Bool? = nil
    var receiptRevision: String? = nil
    var focus: Int64? = nil
    var detail: String = ""
    var id: String { agent.rawValue + "/" + key }
    // Cursor reports reads separately. Antigravity must confirm the selected conversation.
    var marksReadOnOpen: Bool {
        switch agent {
        case .gravity: detail != "Terminal"
        case .cursor: false
        case .codex, .claude: link != nil
        }
    }

    var resumeCommand: String? {
        guard detail == "Terminal", UUID(uuidString: key) != nil else { return nil }
        switch agent {
        case .claude: return "claude --resume \(key)"
        case .gravity: return "agy --conversation \(key)"
        default: return nil
        }
    }

    var link: URL? {
        guard !key.isEmpty, key.allSatisfy({ $0.isHexDigit || $0 == "-" || $0 == "_" || $0.isLetter }) else { return nil }
        switch agent {
        case .codex: return URL(string: "codex://threads/\(key)")
        case .claude where key.hasPrefix("local_"): return URL(string: "claude://code/continue?session=\(key)")
        case .cursor: return URL(string: "cursor://anysphere.cursor-deeplink/agent?id=\(key)")
        default: return nil
        }
    }
}

struct Receipt: Codable, Equatable, Sendable {
    var turn: String
    var unread: Bool
    var native: Bool?
    var focus: Int64?
    var pending: Bool
    var manual: Bool = false
    var markedUnread: Bool?
    var receiptRevision: String?
}

struct Ledger: Codable, Equatable, Sendable {
    var since = Date()
    var entries: [String: Receipt] = [:]
    // Chats set aside to look up later. They stay out of the inbox, the badge and the bell color.
    // Optional so review history written before this existed still loads.
    private(set) var saved: Set<String>?

    mutating func observe(_ chat: Chat) {
        let old = entries[chat.id]
        let pending = chat.phase == .working
        let changed = old?.turn != chat.turn || old?.pending != pending
        var next = Receipt(turn: chat.turn, unread: false, native: chat.nativeUnread,
                           focus: chat.focus, pending: pending, markedUnread: chat.markedUnread,
                           receiptRevision: chat.receiptRevision)
        if pending {
            // A new prompt supersedes the old delivery.
        } else if changed {
            let arrived = old != nil || chat.date >= since
            let alreadyViewed = (chat.focus.map { Double($0) / 1000 >= chat.date.timeIntervalSince1970 } ?? false)
                && chat.phase == .ready
            next.unread = chat.nativeUnread ?? (arrived && !alreadyViewed)
            if chat.phase == .waiting || chat.markedUnread == true { next.unread = true }
        } else if let old {
            next.unread = old.unread
            next.manual = old.manual
            // Missing data on one scan must not turn a retry into a new event.
            if next.focus == nil { next.focus = old.focus }
            if next.native == nil { next.native = old.native }
            if next.markedUnread == nil { next.markedUnread = old.markedUnread }
            if next.receiptRevision == nil { next.receiptRevision = old.receiptRevision }

            // A new source action supersedes a local choice. A still-set flag does not.
            let revised = old.receiptRevision != nil && next.receiptRevision != old.receiptRevision
            if (next.markedUnread == true && old.markedUnread != true) ||
                (next.native == true && (old.native != true || revised)) {
                next.unread = true
                next.manual = false
            } else if let focus = chat.focus, focus > (old.focus ?? 0),
                      Double(focus) / 1000 >= chat.date.timeIntervalSince1970 {
                next.unread = false
                next.manual = false
            } else if (old.markedUnread == true && next.markedUnread == false) ||
                       (next.native == false && old.native != false && (old.native == true || !old.manual)) {
                next.unread = false
                next.manual = false
            }
        }
        entries[chat.id] = next
    }

    mutating func set(_ chat: Chat, unread: Bool) {
        guard entries[chat.id]?.turn == chat.turn, chat.phase != .working else { return }
        entries[chat.id]?.unread = unread
        entries[chat.id]?.manual = true
    }

    mutating func setSaved(_ chat: Chat, _ value: Bool) {
        if value {
            saved = (saved ?? []).union([chat.id])
            // Leaving it unread would bring an old reply back if it's later removed from Saved.
            set(chat, unread: false)
        } else {
            saved?.remove(chat.id)
        }
    }

    func isSaved(_ chat: Chat) -> Bool { saved?.contains(chat.id) == true }
    func unread(_ chat: Chat) -> Bool { !isSaved(chat) && entries[chat.id]?.unread == true }
    func needsAttention(_ chat: Chat) -> Bool { !isSaved(chat) && (chat.phase == .waiting || unread(chat)) }
    func count(_ chats: [Chat]) -> Int { chats.filter(needsAttention).count }
}

extension Date {
    static func milliseconds(_ value: Int64) -> Date {
        Date(timeIntervalSince1970: Double(value) / 1000)
    }
}

typealias Object = [String: Any]
extension Dictionary where Key == String, Value == Any {
    func string(_ key: String) -> String { self[key] as? String ?? "" }
    func number(_ key: String) -> Int64 { (self[key] as? NSNumber)?.int64Value ?? 0 }
    func flag(_ key: String) -> Bool { self[key] as? Bool == true }
}

func folder(_ path: String) -> String {
    guard !path.isEmpty else { return "" }
    return (path as NSString).lastPathComponent.removingPercentEncoding ?? path
}

func object(_ data: Data) -> Object? { try? JSONSerialization.jsonObject(with: data) as? Object }

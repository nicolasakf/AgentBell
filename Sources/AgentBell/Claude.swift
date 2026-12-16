import Foundation
import Darwin

final class ClaudeSource {
    private let desktop: URL
    private let sessions: URL
    private let unread = ClaudeUnread()
    private var cached = [URL: (Stamp, Chat?)]()
    private var listing = [URL: (Stamp, [URL])]()
    private var terminal = [String: Chat]()

    init(home: URL) {
        desktop = home.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")
        sessions = home.appendingPathComponent(".claude/sessions")
    }

    private func children(_ dir: URL) throws -> [URL] {
        guard let stamp = Stamp(dir) else { return [] }
        if let old = listing[dir], old.0 == stamp { return old.1 }
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [],
                                                                options: .skipsHiddenFiles)
        listing[dir] = (stamp, files)
        return files
    }

    private func directories(_ dir: URL) throws -> [URL] {
        try children(dir).filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
    }

    static func desktopChat(_ d: Object) -> Chat? {
        let key = d.string("sessionId")
        guard key.hasPrefix("local_"), !d.flag("isArchived") else { return nil }
        let open = d.number("turnOpenAt"), last = d.number("lastTurnEdgeAt")
        let uuid = d.string("lastAssistantUuid")
        guard open > 0 || last > 0 || !uuid.isEmpty || d.number("completedTurns") > 0 else { return nil }
        let phase: Phase = open > 0 ? .working : (d.flag("interruptedAwaitingPerson") ? .stopped : .ready)
        let time = open > 0 ? open : (last > 0 ? last : d.number("lastActivityAt"))
        let version = open > 0 ? "open-\(open)" : "\(uuid)/\(last)/\(d.number("completedTurns"))"
        return Chat(agent: .claude, key: key, title: d.string("title"), project: folder(d.string("cwd")),
                    phase: phase, date: .milliseconds(time), turn: version, focus: d.number("lastFocusedAt"))
    }

    static func phase(for status: String) -> Phase? {
        switch status.lowercased() {
        case "busy", "running", "working": .working
        case "waiting", "needs_input", "needs-input", "waiting_for_input", "permission", "blocked": .waiting
        case "idle": .ready
        case "error", "interrupted": .stopped
        default: nil
        }
    }

    func load() throws -> [Chat] {
        var live = [String: Object]()
        if FileManager.default.fileExists(atPath: sessions.path) {
            for url in try children(sessions) where url.pathExtension == "json" {
                guard let data = try? Data(contentsOf: url), let d = object(data),
                      let pid = d["pid"] as? Int32, pid > 0, kill(pid, 0) == 0,
                      d.string("kind") == "interactive" else { continue }
                let host = d.string("hostSessionId")
                if host.hasPrefix("local_") { live[host] = d }
                else if d.string("entrypoint") != "claude-desktop" {
                    let key = d.string("sessionId")
                    guard !key.isEmpty, let phase = Self.phase(for: d.string("status")) else { continue }
                    let at = d.number("statusUpdatedAt")
                    terminal[key] = Chat(agent: .claude, key: key, title: d.string("name"), project: folder(d.string("cwd")),
                                         phase: phase, date: .milliseconds(at), turn: "\(at)", detail: "Terminal")
                    live[key] = d
                }
            }
        }
        for (key, chat) in terminal where chat.phase.active && live[key] == nil {
            terminal[key]?.phase = .stopped
            terminal[key]?.turn += "/exit"
        }
        var result = Array(terminal.values)
        guard FileManager.default.fileExists(atPath: desktop.path) else {
            if !FileManager.default.fileExists(atPath: sessions.path) { throw SourceError("No Claude Code sessions found") }
            return result
        }
        var seen = Set<URL>()
        let marks = unread.load(desktop.deletingLastPathComponent().appendingPathComponent("Local Storage/leveldb"))
        for account in try directories(desktop) {
            for workspace in try directories(account) {
                let input = workspace.appendingPathComponent("waiting-input")
                let markers = Set(((try? children(input)) ?? []).map { $0.deletingPathExtension().lastPathComponent })
                for url in try children(workspace) where url.lastPathComponent.hasPrefix("local_") && url.pathExtension == "json" {
                    seen.insert(url)
                    guard let stamp = Stamp(url) else { continue }
                    if cached[url]?.0 != stamp, let data = try? Data(contentsOf: url), let json = object(data) {
                        cached[url] = (stamp, Self.desktopChat(json))
                    }
                    guard var chat = cached[url]?.1 else { continue }
                    chat.markedUnread = marks?.contains(chat.key)
                    if markers.contains(chat.key) || live[chat.key].flatMap({ Self.phase(for: $0.string("status")) }) == .waiting {
                        chat.phase = .waiting
                        chat.turn += "/question"
                    } else if let process = live[chat.key], Self.phase(for: process.string("status")) == .working {
                        chat.phase = .working
                    } else if chat.phase == .working && live[chat.key] == nil {
                        chat.phase = .stopped
                    }
                    result.append(chat)
                }
            }
        }
        cached = cached.filter { seen.contains($0.key) }
        return result
    }
}

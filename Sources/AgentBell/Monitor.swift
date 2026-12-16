import Foundation

struct Reading: Sendable {
    var chats: [Chat]
    var issues: [Agent: String]
    var installed: [Agent]
}

actor Monitor {
    let codex: CodexSource
    let claude: ClaudeSource
    let others: OtherSources
    private let home: URL
    private var last = [Agent: [Chat]]()

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home
        codex = CodexSource(home: home)
        claude = ClaudeSource(home: home)
        others = OtherSources(home: home)
    }

    func scan() -> Reading {
        var issues = [Agent: String]()
        var installed = [Agent]()
        for source in Agent.allCases {
            // An agent with no data folder isn't installed: skip it silently, with no error.
            guard source.roots(home: home).contains(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
                last[source] = nil
                continue
            }
            installed.append(source)
            let start = Date()
            defer {
                if CommandLine.arguments.contains("--profile") {
                    print(source.rawValue, Int(Date().timeIntervalSince(start)*1000), "ms")
                }
            }
            do {
                let list: [Chat]
                switch source {
                case .codex: list = try codex.load()
                case .claude: list = try claude.load()
                case .cursor: list = try others.cursor()
                case .gravity: list = try others.gravity()
                }
                last[source] = list
            } catch { issues[source] = error.localizedDescription }
        }
        var unique = [String: Chat]()
        for item in last.values.joined() {
            if let existing = unique[item.id], existing.date > item.date { continue }
            unique[item.id] = item
        }
        return Reading(chats: unique.values.sorted {
            $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date
        }, issues: issues, installed: installed)
    }
}

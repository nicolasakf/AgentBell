import AppKit

@main
struct AgentBell {
    @MainActor static func main() async {
        if CommandLine.arguments.contains("--diagnose") {
            let monitor = Monitor()
            let reading = await monitor.scan()
            if CommandLine.arguments.contains("--profile") {
                for _ in 0..<3 { _ = await monitor.scan() }
            }
            var ledger = Ledger()
            for chat in reading.chats { ledger.observe(chat) }
            for agent in Agent.allCases {
                guard reading.installed.contains(agent) else { print(agent.rawValue, "not installed"); continue }
                let list = reading.chats.filter { $0.agent == agent }
                print(agent.rawValue, "total", list.count, "attention", ledger.count(list),
                      "working", list.filter { $0.phase == .working }.count,
                      "waiting", list.filter { $0.phase == .waiting }.count,
                      "unknown date", list.filter { $0.date.timeIntervalSince1970 <= 0 }.count,
                      reading.issues[agent] ?? "OK")
            }
            return
        } else {
            Application.run()
        }
    }
}

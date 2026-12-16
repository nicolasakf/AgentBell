import AppKit

/// Activity and read state are independent. Reading a question doesn't unblock the agent.
struct BellStatus {
    enum Activity { case waiting, interrupted, working, idle }

    var unread = 0
    var waiting = 0
    var interrupted = 0
    var working = 0
    var saved = 0

    init(chats: [Chat], ledger: Ledger) {
        for chat in chats {
            // Saved chats are only counted, so they never raise the badge or color the bell.
            if ledger.isSaved(chat) { saved += 1; continue }
            let fresh = ledger.unread(chat)
            if fresh { unread += 1 }
            switch chat.phase {
            case .waiting: waiting += 1
            case .stopped where fresh: interrupted += 1
            case .working: working += 1
            default: break
            }
        }
    }

    var activity: Activity {
        if waiting > 0 { return .waiting }
        if interrupted > 0 { return .interrupted }
        if working > 0 { return .working }
        return .idle
    }

    var summary: String {
        "AgentBell · \(unread) unread · \(waiting) need input · \(interrupted) interrupted · \(working) working" + (saved > 0 ? " · \(saved) saved" : "")
    }

    @MainActor func image() -> NSImage? {
        let color: NSColor?
        let symbol: String
        switch activity {
        case .waiting: symbol = "bell.badge.fill"; color = .systemOrange
        case .interrupted: symbol = "bell.badge.fill"; color = .systemRed
        case .working: symbol = "bell.fill"; color = .systemGreen
        case .idle: symbol = unread > 0 ? "bell.fill" : "bell"; color = unread == 0 && saved > 0 ? .systemGray : nil
        }
        guard let base = NSImage(systemSymbolName: symbol, accessibilityDescription: summary) else { return nil }
        guard let color else { base.isTemplate = true; return base }
        let tinted = base.withSymbolConfiguration(.init(paletteColors: [color, color])) ?? base
        tinted.isTemplate = false
        return tinted
    }
}

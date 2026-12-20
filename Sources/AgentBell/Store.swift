import AppKit
import SwiftUI

@MainActor
final class Store: ObservableObject {
    @Published private(set) var chats = [Chat]()
    @Published private(set) var ledger = Ledger()
    @Published private(set) var issues = [Agent: String]()
    @Published private(set) var installed = [Agent]()
    @Published var alert: String?
    @Published private(set) var loaded = false
    @Published private(set) var undoItems = [Chat]()
    var onChange: (() -> Void)?
    var onOpen: (() -> Void)?
    private let monitor = Monitor()
    private let url: URL
    private var task: Task<Void, Never>?
    private var opening: Task<Void, Never>?
    private var dirty = false
    private var canSave = true

    init() {
        let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/AgentBell")
        url = directory.appendingPathComponent("reviews.json")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            if FileManager.default.fileExists(atPath: url.path) {
                ledger = try JSONDecoder().decode(Ledger.self, from: Data(contentsOf: url))
            } else { dirty = true }
        } catch {
            canSave = false
            alert = "Couldn’t load review history. Your file has been preserved. " + error.localizedDescription
        }
    }

    func start() {
        task = Task { [weak self, monitor] in
            while !Task.isCancelled {
                let reading = await monitor.scan()
                guard self != nil else { return }
                self?.apply(reading)
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func apply(_ reading: Reading) {
        if chats != reading.chats {
            var next = ledger
            for chat in reading.chats { next.observe(chat) }
            if next != ledger { ledger = next; dirty = true }
            chats = reading.chats
            onChange?()
        }
        if !loaded { loaded = true }
        if issues != reading.issues { issues = reading.issues }
        if installed != reading.installed { installed = reading.installed }
        save()
    }

    private func save() {
        guard dirty, canSave else { return }
        do {
            try JSONEncoder().encode(ledger).write(to: url, options: .atomic)
            dirty = false
        } catch { alert = "Couldn’t save review history. " + error.localizedDescription }
    }

    func mark(_ chat: Chat, unread: Bool) {
        ledger.set(chat, unread: unread)
        undoItems = []
        dirty = true
        save()
        onChange?()
    }

    func setSaved(_ chat: Chat, _ value: Bool) {
        ledger.setSaved(chat, value)
        undoItems = []
        dirty = true
        save()
        onChange?()
    }

    func markAll() {
        let changed = chats.filter { ledger.unread($0) }
        var next = ledger
        for chat in changed { next.set(chat, unread: false) }
        ledger = next
        undoItems = changed
        dirty = true
        save()
        onChange?()
    }

    func undo() {
        var next = ledger
        for chat in undoItems { next.set(chat, unread: true) }
        ledger = next
        undoItems = []
        dirty = true
        save()
        onChange?()
    }

    func open(_ chat: Chat) {
        opening?.cancel()
        if chat.detail == "Terminal" {
            alert = chat.resumeCommand == nil ? "This terminal session has no valid resume ID." :
                "This session runs in Terminal. Right-click the chat and choose Copy resume command."
            return
        }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: chat.agent.bundle)
        else { alert = "Couldn’t locate " + chat.agent.rawValue; return }
        if chat.agent == .gravity && !AXIsProcessTrusted() {
            let dialog = NSAlert()
            dialog.messageText = "Open the selected Antigravity conversation?"
            dialog.informativeText = "AgentBell needs Accessibility access to select the conversation in Antigravity. Enable AgentBell in System Settings, then click the chat again. You can also copy the ID and paste it into Antigravity’s ⌘K search."
            dialog.addButton(withTitle: "Set Up Accessibility")
            dialog.addButton(withTitle: "Copy ID and Open App")
            dialog.addButton(withTitle: "Cancel")
            switch dialog.runModal() {
            case .alertFirstButtonReturn:
                _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            case .alertSecondButtonReturn:
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(chat.key, forType: .string)
                NSWorkspace.shared.open(app)
                onOpen?()
            default: break
            }
            return
        }
        opening = Task {
            do {
                let config = NSWorkspace.OpenConfiguration()
                if let link = chat.link {
                    try await NSWorkspace.shared.open([link], withApplicationAt: app, configuration: config)
                } else if chat.agent == .gravity {
                    let running = try await NSWorkspace.shared.openApplication(at: app, configuration: config)
                    try await AntigravityNavigation.select(chat.key, pid: running.processIdentifier)
                } else {
                    alert = "Couldn’t open this conversation. Check its chat ID."
                    return
                }
                try Task.checkCancellation()
                if chat.marksReadOnOpen { mark(chat, unread: false) }
                onOpen?()
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                if chat.agent == .gravity {
                    NSApp.activate(ignoringOtherApps: true)
                    NSAlert(error: error).runModal()
                } else { alert = error.localizedDescription }
            }
        }
    }
}

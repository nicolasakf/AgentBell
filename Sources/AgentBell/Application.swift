import AppKit
import SwiftUI

@MainActor
final class Application: NSObject, NSApplicationDelegate {
    private var item: NSStatusItem!
    private let panel = NSPopover()
    private let store = Store()
    private var fallback: NSPanel?

    static func run() {
        let app = NSApplication.shared
        let delegate = Application()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "AgentBell"
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        panel.contentViewController = NSHostingController(rootView: Panel(store: store))
        panel.behavior = .transient
        panel.animates = false
        store.onChange = { [weak self] in self?.updateButton() }
        store.onOpen = { [weak self] in
            self?.panel.performClose(nil)
            self?.fallback?.orderOut(nil)
        }
        updateButton()
        store.start()
        if CommandLine.arguments.contains("--show") || iconHidden { reveal() }
    }

    private var iconHidden: Bool {
        guard let frame = item.button?.window?.frame else { return true }
        return !NSScreen.screens.contains { $0.frame.intersects(frame) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        reveal()
        return false
    }

    // Menu organizers can position the item far outside any physical display.
    private func reveal() {
        if !iconHidden {
            if !panel.isShown { toggle() }
            return
        }
        if fallback == nil {
            let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 396, height: 548),
                                 styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            window.title = "AgentBell"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.hidesOnDeactivate = true
            window.contentViewController = NSHostingController(rootView: Panel(store: store))
            window.center()
            fallback = window
        }
        NSApp.activate(ignoringOtherApps: true)
        fallback?.makeKeyAndOrderFront(nil)
    }

    private func updateButton() {
        let count = store.ledger.count(store.chats)
        let running = store.chats.filter { $0.phase == .working }.count
        let symbol = store.chats.contains { $0.phase == .waiting } ? "bell.badge.fill" : count > 0 ? "bell.fill" : "bell"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "AgentBell")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.title = count == 0 ? "" : " \(count)"
        item.button?.toolTip = "AgentBell · \(count) need attention · \(running) working"
    }

    @objc private func toggle() {
        guard let button = item.button else { return }
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: "Quit AgentBell", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            item.menu = menu
            button.performClick(nil)
            item.menu = nil
        } else if panel.isShown {
            panel.performClose(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            fallback?.orderOut(nil)
            panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            panel.contentViewController?.view.window?.makeKey()
        }
    }
}

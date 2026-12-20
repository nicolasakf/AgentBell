import AppKit

// Antigravity Desktop's URL scheme opens the composer. Its conversation picker
// can search by ID, and the local window exposes the current route via AXURL.
enum AntigravityNavigation {
    static func matches(_ url: URL, id: String) -> Bool {
        !id.isEmpty && isHub(url) && url.path == "/c/\(id)"
    }

    static func matchesResult(_ labels: [String], id: String) -> Bool {
        !id.isEmpty && labels.contains(id)
    }

    private static func isHub(_ url: URL) -> Bool {
        url.scheme == "http" && url.host == "127.0.0.1" && url.port != nil
    }

    // Keep synchronous cross-process Accessibility calls off the main actor.
    static func select(_ id: String, pid: pid_t) async throws {
        guard UUID(uuidString: id) != nil else { throw SourceError("Invalid Antigravity conversation ID.") }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        let deadline = ContinuousClock.now + .seconds(10)
        enum Step { case find, search, result, verify }
        var step = Step.find
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if let window = app.focusedWindow, let hub = window.first(where: {
                $0.role == "AXWebArea" && $0.url.map(isHub) == true
            }) {
                guard app.attribute(kAXFrontmostAttribute) as? Bool == true else {
                    if step != .find { throw CancellationError() }
                    try await Task.sleep(for: .milliseconds(100))
                    continue
                }
                if let url = hub.url, matches(url, id: id) { return }
                switch step {
                case .find:
                    // Check the toolbar and sidebar before descending into the transcript.
                    var link: AXUIElement?
                    let control = hub.first { item in
                        switch item.role {
                        case kAXGroupRole where item.hasLabel("Sidebar"):
                            link = item.first {
                                $0.role == "AXLink" && $0.url.map { matches($0, id: id) } == true
                            }
                            return link != nil
                        case kAXButtonRole: return item.hasLabel("Search Conversations")
                        default: return item.isSearchField
                        }
                    }
                    if let link, link.press() {
                        step = .verify
                    } else if let control, link == nil, control.isSearchField || control.press() {
                        step = .search
                    }
                case .search:
                    if let field = hub.first(where: { $0.isSearchField }),
                       AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, id as CFString) == .success {
                        step = .result
                    }
                case .result:
                    // The previous selection can still be displayed while filtering.
                    // Press only a result containing the full ID, never a generic Return.
                    if let result = hub.first(where: { item in
                        item.attribute(kAXSelectedAttribute) as? Bool == true &&
                            matchesResult(item.children.flatMap(\.labels), id: id)
                    }), result.press() {
                        step = .verify
                    }
                case .verify: break
                }
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw SourceError("Couldn’t confirm the conversation in Antigravity. Use Copy chat ID and search for it with ⌘K.")
    }
}

private extension AXUIElement {
    func attribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(self, name as CFString, &value)
        return value
    }

    var focusedWindow: AXUIElement? {
        guard let value = attribute(kAXFocusedWindowAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    var role: String? { attribute(kAXRoleAttribute) as? String }
    var children: [AXUIElement] { attribute(kAXChildrenAttribute) as? [AXUIElement] ?? [] }
    var url: URL? {
        let raw = attribute(kAXURLAttribute)
        if let value = raw as? URL { return value }
        if let text = raw as? String { return URL(string: text) }
        return (attribute(kAXDocumentAttribute) as? String).flatMap(URL.init(string:))
    }

    func press() -> Bool {
        !Task.isCancelled && AXUIElementPerformAction(self, kAXPressAction as CFString) == .success
    }

    var labels: [String] {
        [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].compactMap { attribute($0) as? String }
    }

    func hasLabel(_ text: String) -> Bool { labels.contains(text) }

    var isSearchField: Bool {
        role == kAXComboBoxRole &&
            (attribute(kAXPlaceholderValueAttribute) as? String)?.hasPrefix("Search for conversations") == true
    }

    func first(where predicate: (AXUIElement) -> Bool) -> AXUIElement? {
        var level = children
        while !Task.isCancelled && !level.isEmpty {
            if let found = level.first(where: predicate) { return found }
            level = level.filter { $0.role != "AXWebArea" }.flatMap(\.children)
        }
        return nil
    }
}

import SwiftUI

extension Phase {
    var color: Color {
        switch self {
        case .waiting: .orange
        case .working: .green
        case .ready: .blue
        case .stopped: .red
        }
    }
    var symbol: String {
        switch self {
        case .waiting: "person.crop.circle.badge.questionmark"
        case .working: "waveform"
        case .ready: "tray.full"
        case .stopped: "exclamationmark.circle"
        }
    }
}

private enum Page: String, CaseIterable { case attention = "Inbox", running = "Working", all = "All chats", saved = "Saved" }

struct Panel: View {
    @ObservedObject var store: Store
    @State private var page = Page.attention
    @State private var agent: Agent?
    @State private var search = ""
    @State private var searching = false
    @FocusState private var focus: Bool
    private var scoped: [Chat] {
        store.chats.filter {
            (agent == nil || agent == $0.agent) && (search.isEmpty ||
                [$0.agent.rawValue, $0.title, $0.project, $0.key].contains { $0.localizedCaseInsensitiveContains(search) })
        }
    }

    var body: some View {
        let list = scoped
        let inbox = list.filter { store.ledger.needsAttention($0) }
        let working = list.filter { $0.phase == .working && !store.ledger.isSaved($0) }
        let saved = list.filter { store.ledger.isSaved($0) }
        let rows = switch page {
        case .attention: inbox
        case .running: working
        case .all: list
        case .saved: saved
        }
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "bell.badge.fill").symbolRenderingMode(.palette)
                    .foregroundStyle(.orange, .primary).font(.system(size: 17))
                Text("AgentBell").font(.system(size: 16, weight: .semibold))
                Spacer()
                Button {
                    searching.toggle()
                    if searching { focus = true } else { search = "" }
                } label: { Image(systemName: searching ? "xmark.circle.fill" : "magnifyingglass") }
                    .help("Search chats").keyboardShortcut("f")
                Menu {
                    Button("All agents") { agent = nil }
                    Divider()
                    ForEach(store.installed, id: \.self) { item in
                        Button(item.rawValue) { agent = item }
                    }
                } label: { Image(systemName: agent == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Filter by agent")
            }
            .buttonStyle(.plain).font(.system(size: 15)).padding(.horizontal, 16).padding(.top, 15)
            if searching {
                TextField("Search chats, projects or agents", text: $search)
                    .textFieldStyle(.roundedBorder).focused($focus).padding(.horizontal, 14).padding(.top, 10)
            }
            if let agent {
                HStack {
                    Button { self.agent = nil } label: { Label(agent.rawValue, systemImage: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                    Spacer()
                }.padding(.horizontal, 16).padding(.top, 10)
            }
            Picker("Show", selection: $page) {
                Text("Inbox  \(inbox.count)").tag(Page.attention)
                Text("Working  \(working.count)").tag(Page.running)
                Text("All chats").tag(Page.all)
                Text("Saved  \(saved.count)").tag(Page.saved)
            }.pickerStyle(.segmented).labelsHidden().padding(12)
            Divider()
            if let alert = store.alert {
                HStack {
                    Text(alert).foregroundStyle(.red)
                    Spacer()
                    Button("Close") { store.alert = nil }
                }.padding(10)
            }
            if rows.isEmpty {
                Spacer()
                if !store.loaded { ProgressView().controlSize(.small) }
                else {
                    let filtered = agent != nil || !search.isEmpty
                    VStack(spacing: 9) {
                        Image(systemName: filtered ? "magnifyingglass" : page == .attention ? "checkmark.circle" :
                                page == .saved ? "bookmark" : "tray")
                            .font(.system(size: 31, weight: .light)).foregroundStyle(.secondary)
                        Text(filtered ? "No matching chats" : page == .attention ? "You’re caught up" :
                                page == .running ? "No agents working" :
                                page == .saved ? "Nothing saved" : "No chats yet").font(.headline)
                        if page == .attention && !filtered {
                            Text("New replies and requests will appear here.").foregroundStyle(.secondary)
                        }
                        if page == .saved && !filtered {
                            Text("Bookmark a chat to keep it here, out of your inbox.").foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                        if page == .attention {
                            ForEach([Phase.waiting, .stopped, .ready], id: \.self) { phase in
                                let items = rows.filter { $0.phase == phase }
                                if !items.isEmpty {
                                    Section {
                                        chatRows(items)
                                    } header: {
                                        HStack(spacing: 7) {
                                            Image(systemName: phase.symbol).foregroundStyle(phase.color)
                                            Text(phase.rawValue).fontWeight(.semibold)
                                            Text("\(items.count)").foregroundStyle(.secondary)
                                            Spacer()
                                        }.font(.system(size: 12)).padding(.horizontal, 16)
                                            .padding(.vertical, 8).background(.regularMaterial)
                                    }
                                }
                            }
                        } else { chatRows(rows) }
                    }.padding(.bottom, 5)
                }.id("\(page.rawValue)\(agent?.rawValue ?? "")\(search)")
            }
            Divider()
            HStack(spacing: 12) {
                if !store.undoItems.isEmpty {
                    Button("Undo mark all read") { store.undo() }
                } else {
                    Button("Mark all read") { store.markAll() }
                        .disabled(!store.chats.contains(where: { store.ledger.unread($0) }) || agent != nil || !search.isEmpty || page == .running || page == .saved)
                        .help("Mark all replies read. Requests for input stay in the inbox.")
                }
                Spacer()
                Menu {
                    ForEach(store.installed, id: \.self) { item in
                        Text(item.rawValue + " · " + (store.issues[item] ?? "Connected"))
                    }
                    if store.loaded && store.installed.isEmpty { Text("No supported agents found") }
                    Divider()
                    Button("Quit AgentBell") { NSApp.terminate(nil) }.keyboardShortcut("q")
                } label: {
                    Label(store.issues.isEmpty ? "Agent status" : "Source issue",
                          systemImage: store.issues.isEmpty ? "ellipsis.circle" : "exclamationmark.triangle.fill")
                        .labelStyle(.titleAndIcon)
                }.menuStyle(.borderlessButton).fixedSize()
            }.controlSize(.small).padding(.horizontal, 14).padding(.vertical, 10)
        }.frame(width: 396, height: 548)
        .onChange(of: store.installed) { _, installed in
            if let current = agent, !installed.contains(current) { agent = nil }
        }
    }

    @ViewBuilder private func chatRows(_ items: [Chat]) -> some View {
        ForEach(items) { chat in
            ChatRow(chat: chat, unread: store.ledger.unread(chat), saved: store.ledger.isSaved(chat),
                    showPhase: page == .all || page == .saved,
                    open: { store.open(chat) }, toggle: { store.mark(chat, unread: !store.ledger.unread(chat)) },
                    toggleSaved: { store.setSaved(chat, !store.ledger.isSaved(chat)) })
        }
    }
}

private struct ChatRow: View {
    let chat: Chat
    let unread: Bool
    let saved: Bool
    let showPhase: Bool
    let open: () -> Void
    let toggle: () -> Void
    let toggleSaved: () -> Void
    @State private var hovered = false

    private static let icons: [Agent: NSImage] = Dictionary(uniqueKeysWithValues: Agent.allCases.compactMap { agent in
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: agent.bundle) else { return nil }
        return (agent, NSWorkspace.shared.icon(forFile: url.path))
    })

    var body: some View {
        let mark = unread ? "Mark read" : "Mark unread"
        let keep = saved ? "Remove from Saved" : "Move to Saved"
        let target = chat.detail == "Terminal" ? "Show resume instructions" :
            chat.link == nil ? "Open \(chat.agent.rawValue) app" : "Open conversation"
        HStack(spacing: 4) {
            Button(action: open) {
                HStack(alignment: .center, spacing: 10) {
                    if let icon = Self.icons[chat.agent] {
                        Image(nsImage: icon).resizable().frame(width: 29, height: 29)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(chat.agent.rawValue).fontWeight(.medium)
                            if !chat.detail.isEmpty { Text(chat.detail).foregroundStyle(.secondary) }
                            if !chat.project.isEmpty { Text("·").foregroundStyle(.tertiary); Text(chat.project).foregroundStyle(.secondary) }
                            Spacer(minLength: 1)
                            if chat.date.timeIntervalSince1970 > 0 {
                                Text(chat.date, format: .relative(presentation: .numeric, unitsStyle: .abbreviated))
                                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize()
                            }
                        }.font(.system(size: 11.5))
                        Text(chat.title.isEmpty ? "Untitled chat" : chat.title)
                            .font(.system(size: 13, weight: unread ? .semibold : .regular))
                            .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                        if showPhase && chat.phase != .ready {
                            Label(chat.phase.rawValue, systemImage: chat.phase.symbol).font(.caption).foregroundStyle(chat.phase.color)
                        }
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(target)
            // Always laid out, so titles don't reflow on hover.
            Button(action: toggleSaved) {
                Image(systemName: saved ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .frame(width: 22, height: 32).contentShape(Rectangle())
            }.buttonStyle(.plain).help(keep).accessibilityLabel(keep).opacity(saved || hovered ? 1 : 0)
            if chat.phase != .working && !saved {
                Button(action: toggle) {
                    Image(systemName: hovered ? (unread ? "envelope.open" : "envelope.badge") : (unread ? "circle.fill" : "circle"))
                        .font(.system(size: hovered ? 13 : 8)).foregroundStyle(unread ? Color.accentColor : .secondary)
                        .frame(width: 24, height: 32).contentShape(Rectangle())
                }.buttonStyle(.plain).help(mark).accessibilityLabel(mark)
            }
        }.padding(.leading, 9).padding(.trailing, 5).padding(.vertical, 9)
            .background(hovered ? Color.primary.opacity(0.065) : .clear, in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 6).onHover { hovered = $0 }
            .contextMenu {
                Button(target, action: open)
                Button(keep, action: toggleSaved)
                if chat.phase != .working && !saved { Button(mark, action: toggle) }
                if chat.detail == "Terminal", UUID(uuidString: chat.key) != nil {
                    Button("Copy resume command") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("claude --resume " + chat.key, forType: .string)
                    }
                }
                Button("Copy chat ID") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(chat.key, forType: .string)
                }
            }
    }
}

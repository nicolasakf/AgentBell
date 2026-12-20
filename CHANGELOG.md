# Changelog

Notable changes to AgentBell. Versions follow [Semantic Versioning](https://semver.org).

## [0.4.0] - 2026-12-19

### Added

- Cursor rows now open the selected agent by session ID.
- Antigravity rows use macOS Accessibility to select the conversation and check its ID before marking it read. A manual option lets you copy the ID and open the app.
- Antigravity CLI chats are labeled **Terminal** and offer a resume command in the context menu.

## [0.3.0] - 2026-12-16

### Added

- Bookmark chats in **Saved** to keep them out of Inbox, Working, and the unread count.
- AgentBell now picks up manual unread marks in Codex, Claude Desktop Code sessions, Cursor, and Antigravity.
- Viewing a chat in Antigravity or opening it from AgentBell clears its unread dot.

## [0.2.4] - 2026-12-16

### Fixed

- AgentBell keeps showing Codex chats when Codex closes its state database and reads new activity when it reopens.

## [0.2.3] - 2026-12-16

### Fixed

- Recent Cursor chats and titles are restored from Cursor's local session index.

## [0.2.2] - 2026-12-16

### Fixed

- Codex history loads when its WAL-mode database has no sidecar files.

## [0.2.1] - 2026-12-15

First tagged version.

- Menu bar inbox for Codex, Claude Code, Cursor and Antigravity.
- Unread count and a bell colored by activity.
- Agents that aren't installed are hidden from the menus.

[0.4.0]: https://github.com/nicolasakf/AgentBell/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/nicolasakf/AgentBell/compare/v0.2.4...v0.3.0
[0.2.4]: https://github.com/nicolasakf/AgentBell/compare/v0.2.3...v0.2.4
[0.2.3]: https://github.com/nicolasakf/AgentBell/compare/v0.2.2...v0.2.3
[0.2.2]: https://github.com/nicolasakf/AgentBell/compare/v0.2.1...v0.2.2
[0.2.1]: https://github.com/nicolasakf/AgentBell/releases/tag/v0.2.1

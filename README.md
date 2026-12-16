# AgentBell

A native macOS menu bar inbox for coding agents. Built with SwiftUI, AppKit and the system SQLite library. Designed for macOS 15 or later with Swift 6.

## Use

Open AgentBell and click the bell in the menu bar. If Ice or another menu organizer hides it, open AgentBell again from Spotlight or Finder to show the panel. The badge counts conversations that need attention. Each conversation counts once.

- **Inbox** groups explicit input requests, interrupted work and unread replies. Reading a question removes the dot while leaving the request visible until the agent moves on.
- **Working** shows active sessions. The timestamp indicates when the source registered activity for that turn.
- **All chats** shows available conversation history in order of activity. Click the dot or ring on a row to mark it read or unread. Right-click for the same actions and the chat ID.
- Use the magnifier or ⌘F to search titles, projects, agents and IDs. The filter menu selects an agent.
- **Mark all read** clears unread flags in the unfiltered view. **Undo** restores those flags for matching turns until the next review action or quit.
- Choose **Agent status** for source availability or to quit. Right-click the menu bar bell to quit directly.

On first run, AgentBell imports existing native unread flags. It treats older chats with no read signal as reviewed. Each new turn can reappear in the inbox. Local overrides are saved separately from the source apps.

## Coverage

| Source | What AgentBell reads | Opening a row |
|---|---|---|
| Codex | Local interactive thread and turn databases, read receipts, writer locks and explicit requests in active rollouts | Opens the conversation in the app registered for Codex. |
| Claude Code in Claude Desktop | Local session records, focus timestamps, live processes and pending input markers | Opens the local Code session in Claude. |
| Claude Code in a terminal | Interactive session records observed while AgentBell runs | Right-click to copy a resume command for a session with a UUID. Closed terminal sessions may disappear after restart. |
| Cursor | Local composer headers, pending actions, unread flags and status changes for updated composers | Opens Cursor. Native read flags or a manual review clear the dot. |
| Antigravity Desktop | Top-level conversation summaries and run status | Opens Antigravity. Mark reviewed manually. |

The core integrations are Codex and Claude Desktop. These local formats can change when the apps update. A successful handoff of a conversation URL to macOS marks that turn read. The destination app may still fail to navigate. A generic app launch leaves the dot alone. In Codex and Cursor, a native unread-to-read transition can clear a dot. In Claude Desktop, refocusing a chat after the reply can clear it. Where an app supplies no fresh signal, use the dot manually.

**Needs you** relies on observable request events. A question written as ordinary text can land under **Ready for review**. A permission prompt that the source keeps in memory can look like running work. The app makes no language model calls. Cursor activity detection is best effort, especially for work in progress before startup. Antigravity CLI and Orion Lab are outside this version.

## Local data

AgentBell checks for changes two seconds after each scan. SQLite reads wait up to 250 milliseconds for a lock. A failed source keeps its last successful snapshot in memory and is retried on the next scan. The Agent status menu reports errors. No history count or age cutoff is applied.

The app reads local files and opens agent databases read-only. It installs no hooks and sends no chat data over the network. It stores review state, identifiers and timestamps in `~/Library/Application Support/AgentBell/reviews.json`. It does not copy conversation text into that file. Quit before removing the file to reset the local inbox.

## Development and installation

Run these commands in the repository root.

```sh
swift test
swift run AgentBell --diagnose
Scripts/install.sh
open ~/Applications/AgentBell.app
```

Diagnostics print aggregate counts from a fresh scan without changing review history. Add `--profile` to time the initial scan and three cached scans. The installer builds a standalone release bundle and signs it ad hoc for local use. Quit any installed copy before updating. The installer keeps the previous bundle under `.build/backup.*/`. Rebuild and reinstall after code changes. Login items are unchanged.

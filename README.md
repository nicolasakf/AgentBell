<p align="center">
  <img src="docs/images/agentbell.png" width="96" alt="">
</p>
<h1 align="center">AgentBell</h1>
<p align="center"><strong>A macOS menu bar inbox for your coding agents.</strong><br>
See who needs an answer, what’s still running, and which replies you haven’t reviewed.</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#supported-agents">Supported agents</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="CONTRIBUTING.md">Contributing</a>
</p>

<p align="center">
  <img src="docs/images/menu-bar.png" width="100%" alt="AgentBell opens from the bell in the macOS menu bar. The orange bell shows five unread chats. A sixth chat still needs an answer even though it has been read.">
</p>
<p align="center"><sub>Click the bell to see which chats need your attention. This preview uses a staged desktop and fictional chats.</sub></p>

You ask Codex to review a billing change and switch to Claude Code to debug a crash. By the time you come back, the notification is gone. AgentBell keeps the reply in your menu bar until you review it, even across restarts.

## Install

You’ll need **macOS 15 or later** and **Swift 6** from Xcode or the Xcode Command Line Tools. Build the app locally with these commands.

```sh
git clone https://github.com/nicolasakf/AgentBell.git
cd AgentBell
./Scripts/install.sh
open ~/Applications/AgentBell.app
```

Click the bell in the menu bar. If a menu bar organizer hides it, open AgentBell again from Spotlight or Finder. On first launch, AgentBell imports any unread flags it can find. Older chats without a read signal appear in **All chats**.

The installer builds and signs a standalone app for local use. It leaves login items unchanged. To update, quit AgentBell from **Agent status**, pull the latest changes, and rerun the last two commands.

## How it works

The **number** beside the bell counts unread chats. The **color** tells you what’s happening, even when the number disappears. Hover over the bell for a breakdown.

| Bell | Meaning |
| --- | --- |
| 🟠 Orange | An agent needs your input. Reading the request keeps the bell orange. |
| 🔴 Red | A session was interrupted and you haven’t reviewed it yet. |
| 🟢 Green | At least one agent is working. |
| ⚪ Neutral | No active work or pending requests. There may still be replies to read. |
| Gray outline | Nothing active or unread, and you have chats in **Saved**. |

The first matching color wins. AgentBell relies on reported activity, so a long pause alone won’t trigger a warning.

| View | What you’ll find |
| --- | --- |
| **Inbox** | Requests for input come first, followed by interrupted sessions and replies ready for review. |
| **[Working](docs/images/working.png)** | Active sessions across projects. Check progress without switching between apps. |
| **All chats** | Available conversations in order of activity. Press **⌘F** to search by title, project, agent, or chat ID. Use the filter to narrow the list to one agent. |
| **Saved** | Chats you set aside to look up later. They stay out of the inbox, the count and the bell color. |

<p align="center">
  <img src="docs/images/inbox.png" width="48%" alt="Dark mode inbox with two requests for input, one interrupted session, and three replies ready for review">
  <img src="docs/images/search.png" width="48%" alt="Light mode All chats view filtered to atlas, showing matching Codex, Claude Code, and Cursor sessions">
</p>

**Reading a question keeps it in the inbox.** In the dark screenshot, the hollow circle beside *Migrate the staging database* means you’ve seen it. Claude Code still needs an answer, so the chat stays under **Needs you** until the agent moves on.

- **Review a reply.** Click the row to open the conversation. For Codex and Claude Desktop, AgentBell marks the reply read when macOS accepts the link. For Cursor and Antigravity, it waits for a read signal or confirmation that the selected chat is open.
- **Save it for later.** Hover over a chat and click the bookmark, or right-click and choose **Move to Saved**. A saved chat leaves **Inbox** and **Working** and stays quiet, even if it asks for input, until you remove it. It’s still listed in **All chats**.
- **Change its read state.** In **All chats**, click the hollow circle to mark a reply unread again. You can also right-click any completed chat to change its read state or copy its ID.
- **Mark unread in the source app.** AgentBell brings the chat back to **Inbox** when it detects a new unread mark in Codex, Claude Desktop (Code sessions), Cursor, or Antigravity. Saved chats stay in **Saved**. Changes you make in AgentBell stay local to AgentBell.
- **Clear a backlog.** Choose **Mark all read** in the unfiltered inbox. **Undo mark all read** restores those flags until your next review action or quit. Pending requests stay visible.

## Supported agents

| Agent | What AgentBell tracks | How to return |
| --- | --- | --- |
| **Codex** | Local turns, read receipts, and explicit input requests | Click to open the thread in the Codex app. |
| **Claude Code in Claude Desktop** | Session activity, pending input, and when you focus a chat | Click to open the Code session in Claude. |
| **Claude Code in a terminal** | Interactive sessions observed while AgentBell runs | Right-click to copy a resume command for sessions with a UUID. |
| **Cursor** | Unread flags, pending actions, and activity changes | Click to open the agent by session ID. A native read signal or a manual review clears the dot. |
| **Antigravity Desktop** | Top-level conversations, run status, and when you view a chat | Click to select the conversation by ID. AgentBell checks the active conversation before clearing the dot. |
| **Antigravity CLI** | Terminal conversations identified in the local session database | Right-click **Terminal** rows and choose **Copy resume command**. Run the copied `agy --conversation` command in your terminal. |

AgentBell uses signals the apps save locally. If a chat is read and marked unread again between scans, some apps leave no record of the change. A question written as ordinary text can appear under **Ready for review**. A permission prompt held only in memory can look like ongoing work. Cursor can miss sessions already running at launch, and closed terminal sessions may disappear after a restart.

AgentBell combines Cursor’s editor history with its newer local search index. A chat stored only in the index appears once Cursor indexes it. The index supplies titles and activity dates but doesn’t report live run status. AgentBell checks the matching local session metadata for read and archive flags.

For one-click navigation in **Antigravity**, choose **Set Up Accessibility** on the first click, enable AgentBell in **System Settings → Privacy & Security → Accessibility**, then click the chat again. AgentBell uses Antigravity’s sidebar or its **Search Conversations** picker. This integration uses the English control names. If you prefer to leave Accessibility off, choose **Copy ID and Open App**, press **⌘K** in Antigravity, and paste the ID.

macOS may ask again after a local rebuild because the app’s signature changes. If the old Accessibility entry still appears enabled, remove it and add the updated `~/Applications/AgentBell.app`.

AgentBell checks Antigravity’s active conversation every 100 ms for up to 10 seconds. If it can’t confirm the requested ID, it shows an error and leaves the reply’s read status unchanged. Switching away during selection cancels the attempt.

## Privacy

AgentBell runs on your Mac. It reads local files and opens agent databases in read-only mode. It installs no hooks, calls no AI models, and sends no chat data over the network.

AgentBell saves identifiers, timestamps, review flags, and which chats are saved in `~/Library/Application Support/AgentBell/reviews.json`. The file contains no conversation text. Marking a chat read in AgentBell leaves the original transcript untouched.

## Companion skills

Two local agent skills in [nicolasakf-skills](https://github.com/nicolasakf/nicolasakf-skills) pair well with AgentBell when you work across multiple coding agents:

| Skill | How it helps |
| --- | --- |
| [`agent-handoff`](https://github.com/nicolasakf/nicolasakf-skills/blob/main/skills/agent-handoff/SKILL.md) | Copy a chat ID or title from AgentBell and pass it to another agent to read the local transcript and continue the work there. |
| [`agent-chat-search`](https://github.com/nicolasakf/nicolasakf-skills/blob/main/skills/agent-chat-search/SKILL.md) | Search full local transcripts across agents by topic, error message, or remembered phrase when you don’t remember the title or which agent you used. |

Both run locally on macOS with Python’s standard library and read history from Codex, Claude Code, Cursor, Antigravity CLI, and Prime Env Harness.

## Troubleshooting and development

Open **Agent status** to check each integration. Agents that aren't installed (no data folder on this Mac) are hidden from this menu and from the agent filter. A failed scan keeps the previous results visible. The app checks again two seconds after each scan and waits up to 250 ms for a SQLite lock. Agent updates can change the underlying file formats.

```sh
swift test
swift run AgentBell --diagnose
```

Diagnostics print aggregate counts from a fresh scan without changing your review history. Add `--profile` to time the first scan and three cached scans. Counts can differ from your inbox because diagnostics ignore manual overrides.

Built with SwiftUI, AppKit, and the system SQLite library.

## Contributing

Bug reports and pull requests are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md), and report security problems as described in [SECURITY.md](SECURITY.md). Release notes are in the [changelog](CHANGELOG.md).

## License

[MIT](LICENSE) © 2026 Nicolas Fonteyne

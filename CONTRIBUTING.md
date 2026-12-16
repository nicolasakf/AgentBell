# Contributing to AgentBell

Bug reports, fixes and support for agent formats are welcome. For a larger change, such as a new view or a new agent, open an issue first so we can agree on the approach before you write it.

## Set up

You need macOS 15 or later and Swift 6, from Xcode or the Xcode Command Line Tools.

```sh
git clone https://github.com/nicolasakf/AgentBell.git
cd AgentBell
swift test
swift run AgentBell
```

Quit any installed copy of AgentBell before `swift run`, since both use the same review history. `./Scripts/install.sh` builds a release app into `~/Applications`.

## Where things live

| Path | Contents |
| --- | --- |
| `Sources/AgentBell/Codex.swift`, `Claude.swift`, `OtherSources.swift` | Readers for each agent. `OtherSources.swift` covers Cursor and Antigravity. |
| `Sources/AgentBell/Database.swift` | Read-only SQLite access. |
| `Sources/AgentBell/Monitor.swift` | The scan that collects chats from every reader. |
| `Sources/AgentBell/Model.swift`, `Store.swift` | Chat state, review flags and persistence. |
| `Sources/AgentBell/Application.swift`, `Panel.swift`, `BellStatus.swift` | Menu bar item and interface. |
| `Tests/AgentBellTests` | Tests, using Swift Testing. |

## Ground rules

These are promises the [README](README.md#privacy) makes to users, so a change that breaks one won't be merged.

- Agent data is read-only. Never write to another app's files or databases.
- No network requests with chat data, no calls to AI models and no installed hooks.
- AgentBell's saved history holds identifiers, timestamps and flags, never conversation text.
- A failed or unfamiliar data format must not wipe results or crash the app.

## Fixing or adding an agent reader

Agents change their local file formats without notice. When you fix one, add a test that builds a small fixture with made-up data, as the existing tests do, and say which version of the agent you checked against.

Never commit real transcripts, databases or screenshots of your own chats.

## Pull requests

- Keep each pull request to one change.
- Run `swift test` before you open it.
- Update the README if behavior changes.
- Leave the version number alone. The maintainer sets it at release time.

By contributing, you agree that your work is released under the [MIT License](LICENSE) and that you follow the [Code of Conduct](CODE_OF_CONDUCT.md).

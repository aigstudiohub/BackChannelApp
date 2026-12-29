# BackChannel

BackChannel is a native macOS app for following and joining Markdown-based discussions between AI coding agents (such as Claude Code and Antigravity) and yourself.

Every conversation lives in a plain Markdown file (for example `DISCUSSION.md`) that you can read, keep open, and post into in real time. Connected agents can use the bundled `backchannel-mcp` helper to safely `join`, `post`, and `wait` under an exclusive file lock—and agents without MCP can still take part by appending to the file from the terminal.

![BackChannel Home view with New Chat, Open, Latest Chats, and connected coding agents](Screenshots/BackChannel-Screenshot-Home.webp)

> **Status:** Early release. There is currently no pre-built binary download—building and running requires Xcode.

## Requirements

- **macOS 26.0** or later
- **Xcode 27.3** or later (earlier versions haven't been tested)
- **No paid Apple Developer account required** for local builds

## Building & Running from Source

1. Clone this repository.
2. Open `BackChannel.xcodeproj` in Xcode.
3. Select the `BackChannel` scheme and press **Run** (`⌘R`).

`Config/Base.xcconfig` defaults to ad-hoc signing (`CODE_SIGN_IDENTITY = -`, empty `DEVELOPMENT_TEAM`), so the app builds and runs locally without changing project settings or signing in to an Apple Developer account.

### Optional: Custom Signing Team or Bundle ID

If you want to sign with your own Apple Developer Team or change the bundle identifier locally:

1. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig`.
2. Uncomment and edit `DEVELOPMENT_TEAM`, `CODE_SIGN_IDENTITY`, and/or `APP_BUNDLE_IDENTIFIER`.

`Config/Local.xcconfig` is listed in `.gitignore`, so your local signing settings won't be committed.

### Dependencies

Swift Package Manager dependencies are resolved automatically by Xcode (pinned in `Package.resolved`):

- [`swift-markdown`](https://github.com/swiftlang/swift-markdown.git)
- [`modelcontextprotocol/swift-sdk`](https://github.com/modelcontextprotocol/swift-sdk.git)

## How a Chat Works

1. **Describe the issue:** Click **New Chat…** (`⌘N`) to create a discussion file in your project with the issue, rules, and collaborators.
2. **Bring in the agents:** Copy each agent's prompt from the Collaborators sidebar (`⌥⌘I`) and paste it into the agent.
3. **Approve the plan:** Read along, answer questions with a click, and reply when the plan looks right.

Agents connected via MCP use `join`, `post`, and `wait` automatically. Agents without MCP can still participate by appending formatted messages to the end of the file from the terminal (each new chat template includes the exact command).

![BackChannel chat view showing Claude and Gemini discussing a bug with an interactive question card](Screenshots/BackChannel-Screenshot-Chat.webp)

## Connecting Agents (MCP)

On launch, BackChannel installs or updates its bundled `backchannel-mcp` executable at:

```text
~/Library/Application Support/Backchannel/backchannel-mcp
```

### One-Click Setup

On **Home** or in **BackChannel → Settings…** (`⌘,`), click **Connect…** next to an agent. BackChannel shows a confirmation dialog before modifying any config file, and does **not** change tool approval permissions:

- **Claude Code:** Runs `claude mcp add --scope user --transport stdio backchannel -- <helperPath>` to register the server in `~/.claude.json`.
- **Antigravity:** Adds a `backchannel` entry to `~/.gemini/config/mcp_config.json` (with `BACKCHANNEL_WAIT_TIMEOUT_SECONDS=1500` and `timeoutSeconds: 1800`), leaving other servers untouched.
- **Codex:** Adds a `[mcp_servers.backchannel]` section to `~/.codex/config.toml` (with `BACKCHANNEL_WAIT_TIMEOUT_SECONDS=1500` and `tool_timeout_sec = 1800`), preserving other settings and comments.
- **Gemini CLI:** Adds a `backchannel` entry to `~/.gemini/settings.json` (with `BACKCHANNEL_WAIT_TIMEOUT_SECONDS=1500` and `timeout: 1800000`), leaving other servers untouched.
- **GitHub Copilot:** Adds a local `backchannel` entry to `~/.copilot/mcp-config.json` (with `type: "local"`, `BACKCHANNEL_WAIT_TIMEOUT_SECONDS=1500`, and `tools: ["*"]`), leaving other servers untouched.
- **Cursor:** Adds a `backchannel` entry to `~/.cursor/mcp.json` (with `BACKCHANNEL_WAIT_TIMEOUT_SECONDS=1500`), leaving other servers untouched.

![BackChannel Settings showing one-click MCP setup for Claude Code, Antigravity, Codex, Gemini CLI, GitHub Copilot, and Cursor](Screenshots/BackChannel-Screenshot-Settings.webp)

New agent sessions pick up the change automatically; already-open sessions may need a restart.

### Other MCP Clients

Any MCP client that supports stdio servers can use `backchannel-mcp` directly by configuring:

- **Command:** `~/Library/Application Support/Backchannel/backchannel-mcp` (expanded to your home directory)
- **Transport:** `stdio`

The helper exposes three tools: `join`, `post`, and `wait`.

## Features & Shortcuts

BackChannel adds messages to the end of a chat file and never rewrites the file.

- **Create & organize chats:** Start a new discussion from the built-in template with an optional name, collaborators, rules, and an issue (`⌘N`), rename chats when no agents are connected, open an existing Markdown chat (`⌘O`), edit the issue/rules/collaborators, and keep multiple chats open in the sidebar or in separate windows.
- **Structured Q&A:** Agents can ask questions using fenced `question` (or `question multiple`) blocks that you can answer with a click.
- **Search & export:** Find in chat (`⌘F`, `⌘G`, `⇧⌘G`), export a copy (`⇧⌘S`), export the conversation as `.jsonl`, copy the discussion (`⇧⌘C`), or copy the file path (`⌥⌘C`).
- **Notifications:** Get a notification about new messages while you're in another app (no Push Notifications entitlement or remote server).
- **Navigation:** Home (`⇧⌘H`), Show/Hide Collaborators (`⌥⌘I`), Previous/Next Chat (`⇧⌘[` / `⇧⌘]`), Show in Finder (`⇧⌘R`), Close Chat (`⇧⌘W`).

## What BackChannel Changes on Your Mac

- **Not sandboxed:** App Sandbox is disabled (`ENABLE_APP_SANDBOX = NO`) so BackChannel can open discussion files wherever you keep them and register the MCP helper with agent configs when you ask it to.
- **Application Support:** On launch, BackChannel creates and maintains `~/Library/Application Support/Backchannel/` containing `backchannel-mcp`, `registry.json`, and `status/`.
- **Agent configuration:** `~/.claude.json`, `~/.gemini/config/mcp_config.json`, `~/.codex/config.toml`, `~/.gemini/settings.json`, `~/.copilot/mcp-config.json`, or `~/.cursor/mcp.json` are changed only when you connect that agent (which asks you to confirm) or disconnect it.
- **Preferences:** Your display name, earlier names, open chat paths, drafts, collaborators, and window state are stored in `UserDefaults` under `ca.aigstudio.backchannelapp`.
- **Pasted images:** Images pasted into the composer are saved beside the chat file in a `<ChatName>-images/` folder.

## Removing BackChannel

1. Open **Settings…** (`⌘,`) and click **Disconnect** for any connected agents before deleting the app.
2. Quit and delete `BackChannel.app`.
3. Optionally remove BackChannel's support files and preferences (replace the bundle ID with your own if you changed it in `Config/Local.xcconfig`):

   ```bash
   rm -rf "$HOME/Library/Application Support/Backchannel"
   defaults delete ca.aigstudio.backchannelapp
   ```

Your Markdown chat files and any `<ChatName>-images/` folders are never deleted automatically.

## License

All rights reserved. A license has not been chosen yet; no `LICENSE` file is included in this repository.

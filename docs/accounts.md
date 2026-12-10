# Accounts

holt drives **your own** subscriptions through each vendor's **official CLI**: `claude`, `codex` and
`agy`. Each account is signed in once, on one machine. holt never sees or copies a password or
token; it just runs the CLI with the right profile folder.

## The registry

`~/.config/holt/accounts`, one account per line:

```text
# vendor:name   machine   [ENV=VALUE ...]
claude:main     local
claude:b        local
claude:c        air
codex:main      local
agy:main        air
```

Manage it with `holt account add|login|rm`, or edit it by hand.

## Roles: lead or worker

Every account has a role (`holt account set ACCOUNT role ...`, or HoltBar → Accounts):

| Role | Means |
|---|---|
| `both` *(default)* | can run the lead session and take worker tasks |
| `lead` | the orchestrator's own account. `holt spawn` won't give it worker tasks, so its quota stays for planning and review |
| `worker` | takes worker tasks only |
| `off` | no new work (it stays registered) |

The lead itself can be any agent: Claude Code, Codex, T3 Code, or you at a terminal. holt only
needs to know which account it runs on so it keeps worker tasks off it. `holt account default` picks
the account `holt spawn` uses when none is named.

## Claude

| Account | Profile folder | How holt runs it |
|---|---|---|
| `claude:main` | `~/.claude` | `CLAUDE_CONFIG_DIR` **unset**. Setting it to `~/.claude` would make Claude read a different settings file and lose your MCP servers and trust settings. |
| `claude:x` | `~/.claude-x` | `CLAUDE_CONFIG_DIR=~/.claude-x` |

`holt account add claude:x` creates the profile:

- **Shared** with `~/.claude` (links): `settings.json`, `CLAUDE.md`, `skills/`, `agents/`,
  `commands/`, `output-styles/`, `themes/`, `hooks/`, `plugins/`. Install a plugin once and every
  account has it.
- **Shared** `sessions/`, so `/peers` in any session lists the sessions of every account.
- **Separate**: the login. On macOS it's a Keychain item per profile folder
  (`Claude Code-credentials-<hash>`); on Linux, `~/.claude-x/.credentials.json`.

The interactive alias still works for opening a session by hand: `CLAUDE_CONFIG_DIR=~/.claude-b claude`.

**Sign-in lifetime.** A Claude sign-in lasts about a year. `holt accounts` shows when each ends, and
`holt doctor` warns near the end. For a machine with no browser, `claude setup-token` (run on that
machine) gives a one-year token. Keep it in that machine's environment, never in git.

**Plans and limits.** Pro, Max 5x and Max 20x have different 5-hour and weekly limits, per
account. `holt usage` shows what each one has left.

## Codex (ChatGPT)

| Account | Folder | Env |
|---|---|---|
| `codex:main` | `~/.codex` | `CODEX_HOME` unset |
| `codex:x` | `~/.codex-x` | `CODEX_HOME=~/.codex-x` |

Sign in with `holt account login codex:x` (it runs `codex login`). Codex is the default for
second-opinion reviews (`--kind adversarial`). With the codex plugin for Claude Code, the lead can
also run `/codex:review` itself.

## Antigravity (Google, Gemini)

`agy:main` is the one Google account signed in to Antigravity on a machine. To use several Google
AI Pro accounts, put **one per machine**, each signed in in that machine's own Antigravity:

```text
agy:main   air
agy:box    box
```

Running several Google accounts on one machine (switching logins, or proxies that pool them) is
the pattern behind publicly reported Antigravity account suspensions.
On macOS, Antigravity keeps its login in the Keychain, so workers on a remote Mac must start inside
that Mac's GUI-session tmux (`--tmux` on `holt machine add`); see [machines.md](machines.md).

## What holt will and won't do

| Does | Doesn't |
|---|---|
| Run the official CLI of each account, on the machine where it's signed in | Rotate one session across accounts, or switch accounts on its own when one is near a limit |
| Read usage from the files each CLI already keeps | Call vendor APIs with your tokens, or read credential files |
| Refuse or downgrade new work near a limit, and tell you | Copy a sign-in from one machine to another |
| Let you choose which account takes which task | Route Claude traffic through a proxy (CLIProxyAPI is parked: [cliproxyapi.md](cliproxyapi.md)) |

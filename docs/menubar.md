# HoltBar: holt in the menu bar

A small native macOS app (SwiftUI and Swift Charts, no dependencies, macOS 13 or later). It shows
what holt is doing, and you can run holt from it: add accounts and machines, give accounts roles
and limits, answer workers, merge, and see stats.

**Linux:** on Omarchy, the holt bar widget shows the same overview (see [linux.md](linux.md));
elsewhere, `holt dash` shows it in a terminal.

![HoltBar panel](images/holtbar.png)

## Install

```bash
~/holt/macos/HoltBar/build.sh --install
```

It compiles with the Swift compiler from Xcode or the Command Line Tools, puts `HoltBar.app` in
`~/Applications` and opens it. Run the same command after updating holt. To have it start with your
Mac: Settings tab → **Open at login**.

## The icon

| Shows | Means |
|---|---|
| ⬡ | nothing running, nothing waiting |
| ⚡︎ `▶2` | two workers running |
| ⓘ `!1` | one task needs you (finished, asked a question, failed, hit a limit) |
| ⚠︎ | an account is signed out or at its limit, or a machine is unreachable |
| `64%` | the 5-hour usage of your busiest Claude account |

## Now

![Now tab with actions](images/holtbar-now-actions.png)

**Needs you**: tasks waiting for you, from every repo you've spawned work from. **Click one** for
its actions:

| Status | You can |
|---|---|
| `REVIEW` (finished; the line shows its done-test) | **Merge** (runs the done-test, merges into your current branch, removes the worktree), read the **Result**, or type *ask for changes* and **Send** |
| `QUESTION` | type your answer and **Send**: the worker continues |
| `FAILED`, `LIMITED`, `LOST` | **Continue** (resumes the same conversation), **Start again on…** another account you pick, or read the **Log** |
| any | **Discard** (asks first): deletes its branch and worktree, marks it dropped |

**Running**: every worker on every machine, with account @ machine, model and effort, how long it
has run, commits and spend so far, and its **latest action** (for example
`Bash: npm test -- checkout`). "quiet 5m" in orange means it hasn't done anything for a while.
**Stop** (asks first) cancels it; its work so far stays on its branch.

**Queued**: tasks the lead has put on a board that no worker has started yet. The lead's own work
(anything it does itself instead of handing to a worker) isn't a holt job, so it isn't listed here.

**Claude sessions**: the Claude Code sessions you have open (terminal or desktop app) that are
working right now, such as your lead.

**Accounts** and **Machines**: the at-a-glance bars. The person icon next to an account shows the
email it's signed in with, and **Change…** signs it in with another one. Right-click an account or machine →
**Manage…** opens it in its own tab.

**Finished, not cleaned**: ended jobs that still have a worktree. **Clean** removes it, unless it
holds work that isn't merged.

## Accounts

![Accounts tab](images/holtbar-accounts.png)

**Add account**: vendor (Claude, Codex, Antigravity), name, the machine it lives on, and its role.
HoltBar registers it (for Claude on this Mac, it also makes `~/.claude-NAME`, sharing your settings,
skills and plugins). Then **Sign in** opens the vendor's browser login. That's the only step that
runs in Terminal, because the vendor's CLI asks for it there.

Each account's **⚙ button** opens:

- **Role**: *Lead + worker* (default), *Worker*, *Lead* (your orchestrator's own account: holt gives
  it no worker tasks), or *Off* (no new work). See [accounts.md](accounts.md#roles-lead-or-worker).
- **Default worker for new tasks**: the account `holt spawn` uses when none is named.
- **Limits for this account**: tick a limit to give this account its own value, untick to follow
  the global one: pause new work at a 5-hour or weekly usage, drop to Sonnet, no Fable, and how many
  workers it may run at once. **Save limits** applies them.
- **Refresh usage**, **Sign in again…**, **Remove** (asks first; the profile and sign-in stay).

## Machines

![Machines tab](images/holtbar-machines.png)

Each machine with its slots, load, power, and **RAM and disk** bars. **⚙** shows its OS, CPUs and
tool versions, lets you change **worker slots** and **roles**, and has **Install / Update holt
there**, **SSH…** and **Remove**.

**Add machine**: name, SSH host, slots, roles and an optional tmux session. HoltBar adds it and
copies holt there (`holt machine install`). This Mac must reach it over SSH without a password prompt.

## Stats

![Stats tab](images/holtbar-stats.png)

For the last 24 hours or 7 days:

- **Tiles**: running now, need you, merged, failed or dropped.
- **Worker spend**: Claude workers report dollars at API prices (your plan covers them), Codex
  reports tokens.
- **Usage over time**: each account's 5-hour (solid) and weekly (dashed) usage, with its pause line
  in red. HoltBar records a sample per account every 5 minutes as it refreshes, and keeps 8 days in
  `~/.local/state/holt/holtbar-usage.json`. The lines start filling in once HoltBar is running.
- **By account**: tasks, merged, running and spend.

## Settings

![Settings tab](images/holtbar-settings.png)

| Setting | Default | Writes |
|---|---|---|
| Default worker | none | `default_worker` |
| Claude worker permissions | auto | `claude_permission_mode` |
| Amber / red at | 50 % / 80 % | `warn_amber`, `warn_red` |
| Claude drops to Sonnet at 5h | 75 % | `downgrade_5h` |
| No Fable at 7d | 80 % | `no_fable_7d` |
| Pause new work at 5h / 7d | 90 % / 95 % | `pause_5h`, `pause_7d` |
| Workers at once per account | no cap | `max_workers` |
| Refresh every | 30 s | HoltBar only |
| Notify | on | HoltBar only |
| Open at login | off | HoltBar only |
| holt path | found automatically | HoltBar only |

The holt settings go to `~/.config/holt/config` through `holt config set`, so the CLI and HoltBar
always agree. **Open config file** opens it in your editor.

## Notifications

When a task newly needs you (finished, asked, failed, hit a limit, lost), HoltBar shows a macOS
notification. Turn it off in Settings.

## How it works

Every refresh runs `holt dash --json` (see [commands.md](commands.md#holt-dash---json)) and draws
the result. That's one SSH call per machine, made in parallel. Every button runs the matching holt
command (`holt merge t02 --clean`, `holt account set claude:b role worker`, ...) in the right repo.
Each result shows as a line at the bottom of the panel, and the panel refreshes. Buttons that throw
work away or remove something ask first, inside the panel.

To render the panel to an image (for docs, or to check a change):

```bash
macos/HoltBar/build/HoltBar.app/Contents/MacOS/HoltBar --snapshot panel.png --tab accounts --focus claude:b
```

`--tab` is `now`, `accounts`, `machines`, `stats` or `settings`; `--focus` opens one account's
editor (or `machine:NAME`); `--expand` opens every row. With a throwaway demo world instead of your
real accounts (it includes a week of made-up usage history):

```bash
eval "$(tests/demo /tmp/holt-demo)"
macos/HoltBar/build/HoltBar.app/Contents/MacOS/HoltBar --snapshot panel.png --tab stats
```

# HoltBar: holt in the menu bar

A small native macOS app (SwiftUI, no dependencies, macOS 13 or later) that shows what holt is
doing, without running commands.

![HoltBar panel](images/holtbar.png)

## Install

```bash
~/holt/macos/HoltBar/build.sh --install
```

It compiles with the Swift compiler from Xcode or the Command Line Tools, puts `HoltBar.app` in
`~/Applications` and opens it. Run the same command after updating holt. To have it start with your
Mac: gear icon → **Open at login**.

## The icon

| Shows | Means |
|---|---|
| ⬡ | nothing running, nothing waiting |
| ⚡︎ `▶2` | two workers running |
| ⓘ `!1` | one task needs you (finished, asked a question, failed, hit a limit) |
| ⚠︎ | an account is signed out or at its limit, or a machine is unreachable |
| `64%` | the 5-hour usage of your busiest Claude account |

## The panel

**Needs you**: tasks waiting for you, from every repo you've spawned work from.
- `REVIEW`: the worker finished; the line shows its done-test result.
- `QUESTION`: the worker asked something; the line shows the question.
- `FAILED`, `LIMITED`, `LOST`: see [troubleshooting.md](troubleshooting.md).
- **Click** opens `holt result <task>` in Terminal, in that repo. Right-click: the log, a copyable
  command, or the repo in Finder.

**Running**: every worker on every machine: task and title, repo, account @ machine, model and
effort, how long it has run, commits so far, and its **latest action** (the last tool call or
message, for example `Bash: npm test -- checkout` or `Edit: src/cart/total.ts`). "quiet 5m" in
orange means it hasn't done anything for a while. Right-click: follow its log in Terminal, or copy
`holt cancel`.

**Accounts**: each account, where it lives, its plan, and two bars for the 5-hour and weekly
windows with time until reset. The dot is green below 50 %, orange at 50 %, red at 80 %, at the
limit, or signed out. `▶ 1` shows how many workers it runs now. Hover for the email and how old the
numbers are. Right-click: sign in again, or refresh usage.

**Machines**: reachable or not, slots in use, free RAM, load, and power (orange when on battery).
Hover for its SSH host and roles. Right-click: SSH in Terminal.

**Finished, not cleaned**: worker jobs that ended and still have a worktree (`holt clean` removes them).

**Footer**: last update, **Dashboard** (opens `holt dash` in Terminal), settings, quit.

## Notifications

When a task newly needs you (finished, asked, failed, hit a limit, lost), HoltBar shows a macOS
notification. Turn it off in settings.

## Settings (gear icon)

| Setting | Default |
|---|---|
| Refresh every | 30 s (15 s, 30 s, 1 min, 5 min) |
| Notify | on |
| Open at login | off |
| holt path | found automatically: `~/.local/bin/holt`, then the repo it was built from |

## How it works

Every refresh runs `holt dash --json` (see [commands.md](commands.md#holt-dash---json)) and draws
the result. That's one SSH call per machine, made in parallel. HoltBar only reads: every action
opens a Terminal with the holt command, so you see what runs.

To render the panel to an image (for docs, or to check a change):

```bash
macos/HoltBar/build/HoltBar.app/Contents/MacOS/HoltBar --snapshot panel.png
```

With a throwaway demo world instead of your real accounts:

```bash
eval "$(tests/demo /tmp/holt-demo)"
macos/HoltBar/build/HoltBar.app/Contents/MacOS/HoltBar --snapshot panel.png
```

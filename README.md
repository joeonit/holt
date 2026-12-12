# holt

[![test](https://github.com/joeonit/holt/actions/workflows/test.yml/badge.svg)](https://github.com/joeonit/holt/actions/workflows/test.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**One lead agent. All your subscriptions. Every machine you own.**

holt lets one agent session (the *lead*, or orchestrator) hand parts of a coding task to
*workers*. The lead can be Claude Code, Codex, T3 Code or any agent that runs shell commands. Each
worker is a headless session on one of **your own** accounts (Claude, Codex or Antigravity), in its
own git worktree and branch, on the machine where that account is signed in: this Mac, the
MacBook Air on your desk, or a server far away. The lead waits, reviews, and merges.

```
                         ┌───────────────── you ─────────────────┐
                         │  the lead: Claude Code, Codex, ...    │   HoltBar (menu bar)
                         │  + holt:orchestrate skill             │   ▶2 !1 64%
                         └──────────────┬────────────────────────┘
                     holt task / spawn / wait / merge
         ┌──────────────────────────────┼───────────────────────────────┐
   this Mac (local)               MacBook Air (ssh)               server (ssh)
   claude:main  claude:b          claude:c   agy:main             claude:d   codex:main
   worktree + branch per task     worktree + branch per task      worktree + branch per task
         └──────────── results come back as git branches ───────────────┘
```

## What you get

- **A task board per repo.** Each task has a brief, the files it owns, a done-test and an account.
- **Workers on any account, on any machine.** `holt spawn t01 --as claude:b` starts the worker on
  the machine where `claude:b` is signed in. Code goes there over git; results come back as a branch.
- **Limit awareness.** Before starting work, holt reads each account's 5-hour and weekly usage.
  Near a limit it switches new Claude workers to a cheaper model, then refuses new work. **It never
  moves work to another account on its own: you choose.**
- **The right model per job.** Routing by kind of work: Opus to plan and review, Sonnet to
  implement, Haiku to search, Codex for a second opinion, Antigravity (Gemini) for bulk work.
- **Verified merges.** `holt merge` re-runs the task's done-test, refuses uncommitted work and
  undoes a conflicting merge.
- **A Claude Code plugin.** The `orchestrate` skill teaches the lead how to plan, brief, wait,
  verify and merge. It also adds `/holt:lead`, `/holt:status` and `/holt:review`, plus a reviewer
  subagent and a start-up hook that lists open tasks.
- **HoltBar**, a native menu-bar app. It shows your accounts with their limits, every machine, what
  each worker is doing right now (including over SSH), and what needs you, and notifies you. You can
  also run holt from it: add accounts and machines, give each account a role (lead or worker),
  set limits, answer a worker's question, merge, stop or discard work, and see stats over time.

## Pick your orchestrator

holt doesn't decide who the lead is. It's a plain CLI on top of git and SSH, and it's open source,
so the orchestrator is whatever you like:

- **Claude Code** (CLI or Desktop): `holt install` adds a plugin with the `orchestrate` skill and
  `/holt:lead`, so it knows the workflow from the start.
- **Codex, T3 Code, or any other agent** that can run shell commands: point it at
  [plugin/skills/orchestrate/SKILL.md](plugin/skills/orchestrate/SKILL.md) (for example from your
  `AGENTS.md`) and [docs/commands.md](docs/commands.md). They're plain Markdown, and the agent uses
  the same `holt` commands.
- **You**, by hand: every step is a `holt` command, and HoltBar has buttons for most of them.

Set the lead's own account to the **Lead** role (HoltBar → Accounts, or
`holt account set claude:main role lead`) so holt keeps worker tasks off it and leaves its quota
for planning and review. Mark the others **Worker**, or leave them as both.

## HoltBar

<table>
<tr>
<td><img src="docs/images/holtbar-now-actions.png" width="270" alt="Now: what needs you, with reply, merge and discard"></td>
<td><img src="docs/images/holtbar-accounts.png" width="270" alt="Accounts: role, default worker, per-account limits"></td>
<td><img src="docs/images/holtbar-stats.png" width="270" alt="Stats: usage over time, tasks and spend per account"></td>
</tr>
<tr>
<td align="center"><b>Now</b>: answer, merge, stop, discard</td>
<td align="center"><b>Accounts</b>: add, roles, limits</td>
<td align="center"><b>Stats</b>: usage over time, spend</td>
</tr>
<tr>
<td><img src="docs/images/holtbar-machines.png" width="270" alt="Machines: slots, roles, RAM and disk, install holt"></td>
<td><img src="docs/images/holtbar-settings.png" width="270" alt="Settings: default worker, global limits"></td>
<td></td>
</tr>
<tr>
<td align="center"><b>Machines</b>: add, slots, RAM and disk</td>
<td align="center"><b>Settings</b>: default worker, limits</td>
<td></td>
</tr>
</table>

Each button runs the matching `holt` command. The only step that needs a terminal is signing an
account in, because that's the vendor's own browser login. A few optional shortcuts (SSH, following
a live log) also open one. macOS 13 or later. See [docs/menubar.md](docs/menubar.md).

**On Linux with Omarchy**, `holt install` puts a holt widget on the bar: running workers, tasks
that need you, and every account's limits, in your theme's colours, with notifications. Elsewhere on
Linux, `holt dash` gives the same overview in any terminal. See [docs/linux.md](docs/linux.md).

## Install (macOS or Linux)

Needs `git`, `jq` and `bash` (macOS's built-in bash 3.2 is fine), plus the CLIs you use: `claude`,
`codex`, `agy`.

```bash
git clone https://github.com/joeonit/holt ~/holt
```

```bash
~/holt/bin/holt install
```

`holt install` links `holt` and `holt-agent` into `~/.local/bin`, writes
`~/.config/holt/{accounts,machines,config}` (it finds the accounts already on this machine) and
installs the Claude Code plugin. Then:

```bash
holt doctor
```

For the menu-bar app:

```bash
~/holt/macos/HoltBar/build.sh --install
```

## Five-minute tour

```bash
holt account add claude:b                    # makes ~/.claude-b and signs it in (browser)
holt accounts                                # every account: where, signed in, 5h / 7d usage
cd ~/code/shop
holt task new "Validate the checkout form" --owns 'src/checkout/**' \
  --test 'npm test -- checkout' --brief-file - <<'EOF'
Objective: the checkout form rejects bad card numbers and empty addresses, with messages.
Decided already: use the existing zod schema in src/checkout/schema.ts.
Out of scope: styling.
EOF
holt spawn t01 --as claude:b                 # starts the worker (sonnet, medium effort)
holt wait                                    # returns when a worker finishes, asks or fails
holt result t01                              # its report, commits and diff stat
holt merge t01 --clean                       # done-test, merge, remove the worktree
```

You normally don't type these. Your lead types them. In **Claude Code** with the plugin, say:

> /holt:lead add validation to the checkout form and fix the cart rounding bug

The lead reads the board, accounts and machines, proposes a plan table (task, files, done-test,
account and machine, model), waits for your "go", then runs it to merged. With another agent as
the lead, give it the same request along with the skill file (see *Pick your orchestrator*).

## Documentation

| | |
|---|---|
| [docs/quickstart.md](docs/quickstart.md) | Set up this Mac, add accounts, run your first fleet from Claude Code Desktop |
| [docs/commands.md](docs/commands.md) | **Every command and option, with examples** |
| [docs/accounts.md](docs/accounts.md) | Claude, Codex and Antigravity accounts: profiles, sign-in, what's allowed |
| [docs/machines.md](docs/machines.md) | Adding the Air, a Linux box or a cloud server; what runs where |
| [docs/limits-and-models.md](docs/limits-and-models.md) | Usage limits, the routing table, effort levels, config keys |
| [docs/menubar.md](docs/menubar.md) | HoltBar: each tab, what you can do from it, settings |
| [docs/linux.md](docs/linux.md) | Linux and Omarchy: the bar widget, account wrappers, usage, the tmux pill |
| [docs/architecture.md](docs/architecture.md) | How it works: board, jobs, drivers, git as the result bus, files on disk |
| [docs/troubleshooting.md](docs/troubleshooting.md) | When something goes wrong |
| [docs/cliproxyapi.md](docs/cliproxyapi.md) | API proxies such as CLIProxyAPI: why not (yet), and how one would plug in |

## Ground rules

- **Your accounts, your choice.** holt never picks a different account because one is near its
  limit, never rotates logins, and never copies a sign-in between machines. This keeps every
  account inside its vendor's terms.
- **Workers can't see your conversation.** Everything they need goes in the brief.
- **At most three writers at once** is the default. Readers and reviewers are cheap; parallel
  writers on the same files are the risk.
- **Results are git branches.** Nothing a worker does reaches your branch until `holt merge`.

## Tests

```bash
tests/test-holt          # 79 end-to-end checks with stub CLIs and a fake ssh: no quota used
tests/demo /tmp/holt-demo   # a throwaway holt world to try commands or HoltBar in
```

CI runs them on macOS (including bash 3.2) and Ubuntu.

## Contributing and license

See [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md). MIT licensed: [LICENSE](LICENSE).

holt is an independent project. It is not affiliated with Anthropic, OpenAI or Google; it drives
their official CLIs with your own accounts, under each vendor's terms.

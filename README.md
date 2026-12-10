# holt

[![test](https://github.com/joeonit/holt/actions/workflows/test.yml/badge.svg)](https://github.com/joeonit/holt/actions/workflows/test.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**One lead agent. All your subscriptions. Every machine you own.**

holt lets one Claude Code session (the *lead*) hand parts of a coding task to *workers*. Each
worker is a headless session on one of **your own** accounts (Claude, Codex or Antigravity), in its
own git worktree and branch, on the machine where that account is signed in: this Mac, the
MacBook Air on your desk, or a server far away. The lead waits, reviews, and merges.

```
                         ┌───────────────── you ─────────────────┐
                         │  Claude Code Desktop (the lead)       │   HoltBar (menu bar)
                         │  + holt:orchestrate skill             │   ▶2 !1 64%
                         └──────────────┬────────────────────────┘
                     holt task / spawn / wait / merge
         ┌──────────────────────────────┼───────────────────────────────┐
   this Mac (local)               MacBook Air (ssh)               server (ssh)
   claude:main  claude:b          claude:c   agy:main             claude:d   codex:main
   worktree + branch per task     worktree + branch per task      worktree + branch per task
         └──────────── results come back as git branches ───────────────┘
```

![HoltBar](docs/images/holtbar.png)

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
  each worker is doing right now (including over SSH), and what needs you, and notifies you.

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

You normally don't type these. Open the repo in **Claude Code Desktop** and say:

> /holt:lead add validation to the checkout form and fix the cart rounding bug

The lead reads the board, accounts and machines, proposes a plan table (task, files, done-test,
account and machine, model), waits for your "go", then runs it to merged.

## Documentation

| | |
|---|---|
| [docs/quickstart.md](docs/quickstart.md) | Set up this Mac, add accounts, run your first fleet from Claude Code Desktop |
| [docs/commands.md](docs/commands.md) | **Every command and option, with examples** |
| [docs/accounts.md](docs/accounts.md) | Claude, Codex and Antigravity accounts: profiles, sign-in, what's allowed |
| [docs/machines.md](docs/machines.md) | Adding the Air, a Linux box or a cloud server; what runs where |
| [docs/limits-and-models.md](docs/limits-and-models.md) | Usage limits, the routing table, effort levels, config keys |
| [docs/menubar.md](docs/menubar.md) | HoltBar: what each part shows, clicks, settings |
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
tests/test-holt          # 64 end-to-end checks with stub CLIs and a fake ssh: no quota used
tests/demo /tmp/holt-demo   # a throwaway holt world to try commands or HoltBar in
```

CI runs them on macOS (including bash 3.2) and Ubuntu.

## Contributing and license

See [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md). MIT licensed: [LICENSE](LICENSE).

holt is an independent project. It is not affiliated with Anthropic, OpenAI or Google; it drives
their official CLIs with your own accounts, under each vendor's terms.

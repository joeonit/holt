# How holt works

```
 lead side (your Mac)                              each machine (local or over ssh)
 ─────────────────────                             ──────────────────────────────────
 bin/holt                                          bin/holt-agent
   lib/holt/core.sh       config, registries        start / _run   worktree + CLI in background
   lib/holt/lead.sh       ssh, board, sync, usage   status / dash  JSON about jobs, machine, logins
   lib/holt/cmd_tasks.sh  task, spawn, wait, merge  prompt         resume a job's conversation
   lib/holt/cmd_admin.sh  init, accounts, machines  exec           run a command in a job's worktree
   lib/holt/cmd_dash.sh   dash                      cancel / stop  stop it, remove the worktree
   lib/holt/drivers.sh ◀── shared ──▶               usage, accounts, probe, ensure-repo
 plugin/   Claude Code plugin (skills, commands, agents, hook)
 macos/HoltBar   menu-bar app (reads holt dash --json)
```

**The lead side never runs a CLI itself.** Every job is started and watched through
`holt-agent`, called directly on this Mac or with `ssh <host> holt-agent ...` on others. A local
worker and a remote worker go through the same code path.

## The board

One Markdown file per task in `<repo>/.git/holt/tasks/tNN.md`. Being inside `.git`, it's private to
your clone, never committed, and shared by all worktrees.

```markdown
---
id: t01
title: Checkout form validation
status: working
kind: implement
account: claude:b
machine: local
model: sonnet
effort: medium
owns: src/checkout/**
test: npm test -- checkout
depends:
branch: holt/t01-checkout-form-validation
base: 3f2a9c1…
job: shop-1a2b-t01
result_head: 9e8d7c6
result_commits: 2
result_summary: DONE · Done-test: npm test -- checkout -> pass
...
---

## Brief
Objective: ...

## Log
- 2026-12-10T10:12:03Z lead: created
- 2026-12-10T10:12:09Z lead: spawned on claude:b @ local (sonnet/medium)
- 2026-12-10T10:31:44Z claude:b: review @ 9e8d7c6
```

The task statuses follow the A2A protocol's task states (`working`, `input-required`, ...), so a
future A2A or MCP front end maps onto them directly.

## Jobs

`holt spawn` turns a task into a **job** on a machine: `~/.local/state/holt/jobs/<repo>-<hash>-tNN/`.

| File | Contents |
|---|---|
| `prompt.md` | the worker rules ([lib/holt/prompts/worker.md](../lib/holt/prompts/worker.md)) plus the brief |
| `events.jsonl` | the CLI's stream-json events: every tool call and message |
| `report.md` | the worker's final message (its REPORT) |
| `session_id` | the CLI's conversation id, used by `holt send` to resume |
| `state`, `exit`, `pid` | `working` → `completed` / `input-required` / `limited` / `failed`; `lost` if the process vanished |
| `worktree`, `branch`, `base`, `account`, `model`, ... | what holt started |

`holt-agent _run` runs the CLI in the background (inside the machine's tmux session if configured,
else `nohup`), so a job survives the SSH connection closing and the lead's terminal closing.

## Drivers

One small adapter per vendor in `lib/holt/drivers.sh`:

| | Claude | Codex | Antigravity |
|---|---|---|---|
| first turn | `claude -p --output-format stream-json --permission-mode auto --model M --effort E` (prompt on stdin) | `codex exec --json -s workspace-write -c model_reasoning_effort=E -` | `agy -p PROMPT --output-format stream-json --mode auto` |
| next turn | `--resume SESSION` | `codex exec resume SESSION` | `--conversation ID` |
| profile | `CLAUDE_CONFIG_DIR` | `CODEX_HOME` | the machine's login |
| usage | `.claude.json` cache | session log `rate_limits` | `agy usage --json` |
| commits | the worker | **holt**, after each turn: Codex's sandbox keeps git metadata read-only, so its workers are told not to commit (`autocommit_vendors`) | the worker |

Adding a vendor means adding a case for each of these.

## Git as the result bus

- **Local worker**: `git worktree add ~/.worktrees/<repo>/tNN -b holt/tNN-slug <base>` from your repo.
- **Remote worker**: holt pushes your commit to `holt-base/tNN` in a bare mirror on that machine
  (`~/holt/repos/<repo>-<hash>.git`), adds the worktree from the mirror, and fetches the worker's
  branch back on every status check. `holt merge` then merges it like a local branch.
- Workers commit; they never push. Your branch changes only with `holt merge`.

## Hooks

A repo that needs more than a checkout per worker (a database, a `.env`, `npm install`, a free
port) gets hooks, executable files that holt runs in the new worktree:

| Where | When |
|---|---|
| `<repo>/.holt/hooks/setup`, `<repo>/.holt/hooks/cleanup` | committed with the repo, for everyone |
| `~/.config/holt/repos/<repo-name>/setup`, `.../cleanup` | yours only (secrets, local paths) |

They run inside the new worktree and get `HOLT_TASK`, `HOLT_ACCOUNT`, `HOLT_BRANCH`,
`HOLT_WORKTREE` and `HOLT_REPO` (the repo or mirror the worktree came from). Templates:
[examples/hooks/](../examples/hooks).

## The Claude Code plugin

| Part | What |
|---|---|
| `skills/orchestrate` | the lead's manual: when to split, the plan table, briefs, waiting in the background, verifying, merging, recovering |
| `skills/worker` | rules for interactive workers |
| `commands/lead.md`, `status.md`, `review.md` | `/holt:lead <task>`, `/holt:status`, `/holt:review t03` |
| `agents/holt-reviewer.md` | Opus, read-only: verdict MERGE or FIX with a numbered list |
| `agents/holt-scout.md` | Haiku: fast "where is X" search |
| `hooks/hooks.json` | SessionStart: lists open tasks for the lead |

## Files on disk

| Path | What |
|---|---|
| `~/.config/holt/accounts`, `machines`, `config` | your registries and settings |
| `~/.config/holt/repos/<name>/` | personal hooks per repo |
| `~/.local/state/holt/jobs/` | jobs on this machine |
| `~/.local/state/holt/usage/` | cached usage readings (5 min) |
| `~/.local/state/holt/repos` | repos you've spawned from (for `holt dash`) |
| `~/.worktrees/<repo>/tNN` | worktrees |
| `~/holt/repos/` | bare mirrors (worker machines) |
| `<repo>/.git/holt/tasks/` | the board |

All of it honours `XDG_CONFIG_HOME` / `XDG_STATE_HOME`, and `HOLT_CONFIG_DIR`, `HOLT_STATE_DIR`,
`HOLT_WORKTREE_ROOT` and `HOLT_MIRROR_ROOT` override each path.

## Tests

`tests/test-holt` runs the whole flow with stub `claude`, `codex`, `agy` and `ssh`
(`tests/stubs/`) in a throwaway `HOME`: tasks, spawn, wait, questions and resume, merge, clean,
limits, remote machines over the fake ssh, cancel, the dashboard, the hooks. It uses no quota, and
it runs under macOS's bash 3.2, which is what holt targets.

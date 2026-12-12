# holt command reference

Every command, every option, with an example. `holt help` prints the short version.

**Conventions**

- **Task ids** are `t01`, `t02`, ... per repo. `1` and `t1` are accepted.
- **Accounts** are `vendor:name`: `claude:main`, `claude:b`, `codex:main`, `agy:main`. A bare
  name means Claude: `b` = `claude:b`.
- **Machines** are names from `~/.config/holt/machines`. `local` is this machine.
- Task commands work on the repo you are in (any folder inside it, including a worktree).
- Colours turn off with `NO_COLOR=1`.

Contents: [Overview](#overview) · [Tasks](#tasks) · [Workers](#workers) · [Results and merging](#results-and-merging) ·
[Accounts](#accounts) · [Machines](#machines) · [Setup](#setup) · [Inside workers](#inside-workers) ·
[Exit codes](#exit-codes) · [Task statuses](#task-statuses)

---

## Overview

### `holt dash [--json]`

Everything at a glance, across every repo you have spawned work from: accounts with 5-hour and
weekly usage, machines (reachable, slots, free RAM, load, power), running workers with what each
is doing right now, and tasks that need you.

```text
$ holt dash
holt  6 accounts · 2/2 machines up · 2 running · 2 need you

Accounts
  claude:main    local    5h  64%  7d  41%
  claude:b       local    5h  22%  7d  18%    ▶ 1 running
  claude:c       local    5h  91%  7d  60%  AT LIMIT
  claude:d       air      5h   8%  7d  12%    ▶ 1 running
...
Running
  t01 Checkout form validation  shop · claude:b @ local · sonnet
      Edit: src/checkout/schema.ts
Needs you
  t03 INPUT-REQUIRED  Date picker  shop
      QUESTION · Question for the lead: use date-fns or dayjs? Proposed: date-fns
```

`--json` prints one JSON document (`accounts`, `machines`, `jobs`, `attention`, `summary`). The
HoltBar menu-bar app reads it, and anything else can too.

### `holt status [--all] [--json]`  (also `holt st`, `holt ls`, `holt task list`)

The board of the current repo: id, status, account @ machine, model, commits, title. It refreshes
the status of working tasks first. Merged and dropped tasks are hidden unless you pass `--all`.
`--json` prints one object per task.

---

## Tasks

### `holt task new "Title" [options]`  (also `holt new`)

Adds a task to the board and prints its id. It starts nothing.

| Option | Meaning |
|---|---|
| `--brief TEXT` | the brief, inline |
| `--brief-file FILE` | the brief from a file; `-` reads stdin (use a heredoc) |
| `--owns GLOBS` | comma-separated globs of the files this task may change (`'src/auth/**,tests/auth/**'`). The worker is told; `holt result` flags anything else it touched |
| `--test CMD` | the done-test: one shell command that exits 0 only when the task is right |
| `--kind KIND` | kind of work, which picks the default model and effort (see `holt route`). Default `implement` |
| `--depends tA,tB` | tasks that must be merged before this one can start |
| `--as ACCOUNT` | default account for `holt spawn` |
| `--model M`, `--effort E` | fix the model or effort for this task (`--effort low/medium/high/xhigh/max`) |
| `--id tNN` | choose the id yourself |

```bash
holt task new "Cart total rounds wrong" --kind debug --test 'npm test -- cart' --brief-file - <<'EOF'
Objective: the cart total matches the sum of line totals to the cent.
Reproduce: add 3 items at 0.10; the total shows 0.30000000000000004.
Start here: src/cart/total.ts
EOF
```

A good brief: objective, why, what's already decided, where to start, what's out of scope, and a
time budget. Template: [plugin/skills/orchestrate/references/brief-template.md](../plugin/skills/orchestrate/references/brief-template.md).

### `holt task show TASK`

Prints the task file: its fields, brief and log.

### `holt task brief TASK [--file FILE|-]`

Prints the brief, or replaces it with `--file`.

### `holt task set TASK KEY VALUE`

Changes one field, for example `holt task set t02 owns 'src/cart/**'` or
`holt task set t02 status merged` after merging by hand.

### `holt task drop TASK`

Marks the task dropped. It refuses while the task is working (`holt cancel` it first).

### `holt task path`

Prints where the board lives: `<repo>/.git/holt/tasks/`. The board is inside `.git`, so it is never
committed and all worktrees of the repo share it.

---

## Workers

### `holt spawn TASK [--as ACCOUNT] [--on MACHINE] [--model M] [--effort E] [--kind K] [--force] [--no-downgrade]`

Starts a worker for the task:

1. **Account**: `--as`, else the task's `--as`, else `default_worker` from the config.
2. **Machine**: `--on`, else the machine where the account is registered. The account must be
   signed in there.
3. **Model and effort**: the flags, else the task's, else the routing table for its kind.
4. **Limits**: reads the account's usage. At ≥ 90 % of the 5-hour window or ≥ 95 % of the week it
   refuses (`--force` overrides). At ≥ 75 % (5h), Claude workers drop from Opus or Fable to Sonnet
   and to medium effort (`--no-downgrade` keeps them). At ≥ 80 % weekly, no Fable.
   `--effort max` needs `--force`.
5. **Capacity**: refuses when the machine's slots are full (counting workers from every repo).
6. **Dependencies**: refuses until every `--depends` task is merged.
7. **Code**: the worker branches from your current commit (`holt/t01-<slug>`), in a worktree at
   `~/.worktrees/<repo>/t01` on that machine. On another machine, your commit is first pushed to a
   bare mirror there (`~/holt/repos/<repo>.git`). **Only committed work reaches the worker.**

```bash
holt spawn t01 --as b                        # claude:b, on its machine, model from the routing table
holt spawn t02 --as codex:main --effort high # Codex
holt spawn t03 --as claude:d --on air        # explicitly on the Air
holt spawn t04 --as agy:main --kind bulk     # Antigravity (Gemini)
```

Repo setup hooks run before the worker starts (database, `.env`, `npm install`): see
[architecture.md](architecture.md#hooks).

### `holt wait [TASK...] [--all] [--notify] [--timeout SECONDS] [--interval SECONDS]`

Blocks until a worker needs you: it finished (review), asked a question (input-required), failed,
was lost, or hit its account limit. With no task ids it waits for every working task in the repo.
Then it prints each one with the next command to run.

| Option | Meaning |
|---|---|
| `--all` | wait until all of them are done, not just the first |
| `--notify` | also show a macOS / desktop notification |
| `--timeout S` | give up after S seconds (exit code 2) |
| `--interval S` | seconds between checks (default 20, config `wait_interval`) |

**In Claude Code Desktop, the lead runs `holt wait --notify` as a background command.** The lead
is woken when it returns, so it never polls.

### `holt logs TASK [-f] [-n N] [--raw]`

What the worker did, step by step: tool calls, messages, its final report. `-f` follows live, `-n`
shows the last N events (default 60), `--raw` prints the CLI's JSON events.

### `holt send TASK "message"`

Continues the worker's conversation with your message: an answer, a decision, or a fix list. It
resumes the same session (Claude `--resume`, Codex `exec resume`, Antigravity `--conversation`), so
the worker keeps its context. Every send is a paid turn on that account, so batch what you say.

```bash
holt send t03 "Use date-fns. Keep the picker in src/ui/DatePicker.tsx."
holt send t01 "1. handle empty postcode  2. the test for amex is missing  3. commit everything"
```

### `holt cancel TASK`

Stops a running worker and everything it started (shell commands, test runners, MCP servers).
The worktree and branch stay; `holt send` can resume it, or `holt clean` removes it.

### `holt attach TASK`

Opens the worker's conversation **interactively** in your terminal, on its account and machine
(over `ssh -t` when remote). Use it to take over by hand. Only when the worker is idle.

---

## Results and merging

### `holt result TASK`  (also `holt show`)

The worker's report, its commits, a diff stat, and any files it touched outside `--owns`. It also
prints the `git diff` command to read the full change.

### `holt verify TASK`

Runs the done-test in the worker's worktree, on its machine, and records pass or fail.

### `holt merge TASK [--skip-test] [--clean] [--force]`

Merges the worker's branch into your current branch with `--no-ff`:

- refuses if the worker left uncommitted files, or if the task isn't in `review` (`--force`);
- runs the done-test first (`--skip-test` to skip it);
- on a conflict it runs `git merge --abort` and tells you, so your branch is never left half-merged;
- `--clean` removes the worktree and branch afterwards.

### `holt clean TASK... | --merged [--discard] [--yes]`

Removes the worktree, the branch and the job (and runs the repo's cleanup hook). It keeps anything
not merged (commits or uncommitted files) unless you pass `--discard`; `--yes` skips the question.
`--merged` cleans every merged task.

---

## Accounts

Registry: `~/.config/holt/accounts`, one line per account: `vendor:name  machine  [ENV=VALUE ...]`.
Details: [accounts.md](accounts.md).

### `holt accounts [--json]`

Every account: machine, signed in or not, plan, 5h and 7d usage, when its sign-in ends, and its email. It asks each
machine (one SSH call per machine).

### `holt account add ACCOUNT [--on MACHINE] [--env K=V] [--no-login]`

Registers an account, sets up its profile and signs it in.

- `claude:x` on this machine creates `~/.claude-x`. It shares `settings.json`, `CLAUDE.md`, skills,
  agents, commands, hooks and plugins with `~/.claude`, and links `sessions/` so `/peers` sees every
  account. The login stays separate.
- `codex:x` uses `CODEX_HOME=~/.codex-x`.
- `agy:main` is the one Google sign-in of that machine.
- `--on air` registers it on another machine. Sign it in there with `holt account login`.
- `--env` adds variables for unusual layouts, for example `--env CLAUDE_CONFIG_DIR=~/work-claude`.
- Running it again with a different `--on` moves the account.

### `holt account login ACCOUNT`

Signs the account in on its machine (`claude auth login`, `codex login`, `agy login`). For a remote
machine it opens an interactive SSH session for the browser step.

### `holt account set ACCOUNT KEY VALUE`

A role, or a limit that only this account has. Stored in `~/.config/holt/config` as
`KEY.ACCOUNT = VALUE` and wins over the global key.

| Key | Values | Meaning |
|---|---|---|
| `role` | `both` *(default)*, `lead`, `worker`, `off` | `lead`: the orchestrator's account; `holt spawn` refuses to give it worker tasks. `worker`: workers only. `off`: no new work. `--force` overrides |
| `pause_5h`, `pause_7d` | 0-100 | refuse new work at this 5-hour / weekly usage |
| `downgrade_5h` | 0-100 | new Claude workers drop to Sonnet at this 5-hour usage |
| `no_fable_7d` | 0-100 | no Fable above this weekly usage |
| `max_workers` | 1 or more | how many workers this account may run at once, across every repo holt knows |

```bash
holt account set claude:main role lead      # the lead's account plans and reviews only
holt account set claude:c pause_5h 70       # keep claude:c's last 30 % for yourself
holt account set claude:b max_workers 2
```

### `holt account unset ACCOUNT KEY`

Back to the global setting.

### `holt account default ACCOUNT`

Makes it the account `holt spawn` uses when neither `--as` nor the task names one
(`default_worker`).

### `holt account rm ACCOUNT`

Removes it from the registry, with its own settings. The profile folder and its login stay.

### `holt usage [ACCOUNT...] [--refresh] [--json]`

5-hour and weekly usage per account, when the 5-hour window resets (your local time), and how old
the numbers are. holt reads the files each CLI keeps itself (Claude's usage cache, Codex's session
logs, `agy usage`), so an account nobody used for hours shows older numbers. Readings are cached for
5 minutes; `--refresh` reads again. A window whose reset time has passed counts as 0 %.

---

## Machines

Registry: `~/.config/holt/machines`, one line per machine:
`name  ssh-host|-  slots  roles  [tmux-session]`. Details: [machines.md](machines.md).

### `holt machines`

Every machine: SSH host, slots, running workers, free RAM, load, power (it warns when on battery).

### `holt machine add NAME SSH_HOST [--slots N] [--roles a,b] [--tmux SESSION]`

```bash
holt machine add air my-air.local --slots 2 --roles browser,agy,heavy --tmux main
holt machine add box me@my-server --slots 4 --roles heavy,linux
```

`SSH_HOST` is anything `ssh` accepts (an alias from `~/.ssh/config`, `user@host`, a Tailscale name).
Roles are free-form labels the lead uses to choose (`browser`, `heavy`, `agy`, `linux`, `review`).
`--tmux` names a tmux session that runs in the machine's GUI login. On macOS, workers that need the
login Keychain (Antigravity) must start inside it.

### `holt machine install NAME`

Copies holt to the machine (`~/.local/share/holt`, linked into `~/.local/bin`) and checks that
`holt-agent` runs. Run it again after updating holt; `holt doctor` warns when versions differ.

### `holt machine set NAME slots|roles|tmux|host VALUE`

Changes one field of a machine: `holt machine set air slots 3`, `holt machine set air roles browser,heavy`.

### `holt machine rm NAME`

Removes it from the registry.

---

## Setup

### `holt install [--no-plugin] [--statusline] [--no-bar]`

Links `holt` and `holt-agent` into `~/.local/bin`, runs `holt init` if needed, and installs the
Claude Code plugin from this repo (`holt@holt`). `--no-plugin` skips the plugin. `--statusline`
sets Claude Code's status line to `holt statusline` (account and usage, every 30 s; a backup of
`settings.json` goes next to it). On Omarchy it also installs the `holt.bar` widget and puts it on
the bar; `--no-bar` installs it without changing the bar. See [linux.md](linux.md).

### `holt statusline`

Claude Code's status line (it pipes the session's JSON on stdin): the account and its 5-hour and
weekly usage, recorded as that account's live usage for `holt spawn` and `holt accounts`. In tmux it
sets pane options for the theme to draw instead.

### `holt init`

Writes `~/.config/holt/accounts`, `machines` and `config` if missing. It fills `accounts` from the
profiles it finds (`~/.claude`, `~/.claude-*`, `~/.codex*`, `agy`). It never overwrites.

### `holt doctor`

Checks tools, API keys that would override the profiles' logins, every machine (reachable,
version, battery), every account (signed in, the same login in two profiles), the plugin, and the
current repo's board (lost or failed jobs) and hooks. Exit code 0 means OK, 1 warnings, 2 broken.

### `holt config [--json] | get KEY | set KEY VALUE | unset KEY | path`

Reads and writes `~/.config/holt/config` (the keys are in
[limits-and-models.md](limits-and-models.md#config-keys)). With no argument, every key with its
value, marking defaults; `--json` gives them as one object. `set` checks the value (percentages
0-100, known roles and permission modes, registered accounts) and keeps the file's comments.

```bash
holt config set pause_5h 85
holt config unset pause_5h        # back to 90
```

### `holt route [KIND]`

The routing table: for each kind of work, the vendor, model, effort and why. With a kind, just that
line. The table is `lib/holt/routing.tsv`; see [limits-and-models.md](limits-and-models.md).

### `holt version`, `holt help`

---

## Inside workers

### `holt report done|blocked|question|partial "text"`

For a worker that runs interactively (`holt attach`, or a session you started yourself with
`HOLT_JOB_DIR` set): records its report so the lead's `holt wait` sees it. Headless workers don't
need it; their final message is the report.

### `holt hook session-start`

Used by the plugin's SessionStart hook: when a Claude Code session opens in a repo with open tasks,
it lists them for the lead. It prints nothing inside workers (`HOLT_ROLE=worker`).

---

## Exit codes

| Code | Meaning |
|---|---|
| 0 | done |
| 1 | error (the message says what to do) |
| 2 | `holt wait --timeout` ran out; `holt doctor` found a failure |

## Task statuses

| Status | Meaning | Next |
|---|---|---|
| `open` | on the board, not started | `holt spawn` |
| `working` | a worker is running | `holt wait`, `holt logs -f` |
| `review` | the worker finished and reported DONE | `holt result`, `holt verify`, `holt merge` |
| `input-required` | the worker asked a question or is blocked | `holt send` |
| `limited` | its account hit a usage limit | resume later with `holt send t0N continue`, or re-spawn on an account you choose |
| `failed` | the CLI exited with an error | `holt logs`, then `holt send` or re-spawn |
| `lost` | the worker's process vanished (reboot, sleep, kill) | `holt logs`, then `holt send t0N continue` |
| `canceled` | stopped with `holt cancel` | `holt send` or `holt clean` |
| `merged` | merged into the lead's branch | `holt clean` |
| `dropped` | abandoned | `holt clean` |

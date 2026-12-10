# Limits, models and effort

## Which model for which job

`holt spawn` picks the model and effort from the task's **kind** (`--kind` on `holt task new`),
unless you pass `--model` or `--effort`. `holt route` prints the table. It lives in
`lib/holt/routing.tsv` (tab-separated, edit it freely):

| Kind | Vendor | Model | Effort | Use for |
|---|---|---|---|---|
| plan / lead | claude | opus | high | planning, briefs, merging |
| architect | claude | claude-fable-5-2 | high | the hardest design calls; Fable has its own weekly limit |
| implement *(default)* | claude | sonnet | medium | a well-specified task with a done-test |
| test | claude | sonnet | medium | writing tests |
| refactor | claude | haiku | low | mechanical, repetitive edits |
| search | claude | haiku | low | finding code, reading widely |
| docs | claude | sonnet | low | documentation |
| commit | claude | haiku | low | commit messages, changelogs |
| review | claude | opus | high | correctness review of a diff |
| adversarial | codex | default | high | second-vendor review of risky changes |
| debug | claude | opus | high | hard bugs |
| ui | claude | sonnet | medium | UI work (or agy on Gemini Neon) |
| browser | claude | opus | medium | computer use and browser tasks |
| bulk | agy | default | medium | large mechanical jobs on Google quota |

The model only applies when the account's vendor matches the kind's vendor. `holt spawn t05 --as
codex:main` on an `implement` task uses Codex's default model at medium effort.

**Effort**: `low`, `medium`, `high`, `xhigh`, `max`. Higher effort thinks longer and costs more of
the account's limit. `max` costs about twice as much as `high` for a few points, so holt asks for
`--force`. For Codex, `max` becomes `xhigh`.

Why this split: in published multi-agent write-ups, a strong planner with cheaper, well-briefed
implementers beats one top model doing everything, both on cost and on wall-clock time. Review is
where the strongest model pays for itself.

## Limits

Each Claude account has a **5-hour window** and a **weekly** limit (plus a separate weekly Fable
limit). Codex has similar primary and secondary windows. holt reads them from files the CLIs keep:

| Vendor | Source |
|---|---|
| Claude | `cachedUsageUtilization` in the profile's `.claude.json`. When it's over 5 minutes old, holt runs Claude Code's own `/usage` (`claude -p /usage`: no model call, no quota), which saves new numbers there |
| Codex | `rate_limits` in the newest session log under `$CODEX_HOME/sessions` |
| Antigravity | `agy usage --json` (it reports what is left; with several model groups, holt uses the fullest) |

These numbers are as fresh as the account's last session. An account idle since this morning shows
this morning's numbers, and HoltBar shows how old they are. A window whose reset time has passed
counts as 0 %.

### What holt does as an account fills up

| When (configurable) | New work on that account |
|---|---|
| 5h ≥ 50 % | amber in `holt accounts`, `holt dash` and HoltBar |
| 5h ≥ 75 % (`downgrade_5h`) | Claude workers drop from Opus or Fable to Sonnet, and effort to medium (`--no-downgrade` keeps them) |
| 7d ≥ 80 % (`no_fable_7d`) | no Fable; Opus instead |
| 5h ≥ 80 % (`warn_red`) | red |
| 5h ≥ 90 % (`pause_5h`) or 7d ≥ 95 % (`pause_7d`) | `holt spawn` refuses. `--force` overrides |
| the account hits its limit mid-task | the task becomes `limited`; you're told |

Every threshold can also be set for one account (`holt account set claude:c pause_5h 70`, or
HoltBar → Accounts); the account's own value wins. `max_workers` caps how many workers an account
runs at once (globally or per account; no cap by default). An account's **role** also counts:
`holt spawn` refuses accounts whose role is `lead` (the orchestrator's account) or `off`.

**holt never moves work to another account by itself.** Choosing accounts is yours (or the lead
proposes and you approve). Automatic account rotation is what gets accounts flagged, and it is
outside Anthropic's terms for consumer plans.

## Config keys

`~/.config/holt/config` (`key = value`, `#` comments). Edit it by hand, with `holt config set`, or
in HoltBar's Settings tab:

| Key | Default | Meaning |
|---|---|---|
| `default_worker` | — | account for `holt spawn` when none is given |
| `claude_permission_mode` | `auto` | permission mode for headless Claude workers: `auto`, `acceptEdits`, `dontAsk`, `bypassPermissions` |
| `claude_allowed_tools` | git add/commit/status/diff/log/show, holt report | `--allowedTools` for Claude workers: pre-approved without asking (comma-separated; replaces the default list, so keep the git ones) |
| `claude_disallowed_tools` | git push/switch/remote/worktree | `--disallowedTools` for Claude workers: never allowed, whatever the permission mode |
| `autocommit_vendors` | `codex` | vendors whose sandbox can't commit: their workers are told not to, and holt commits the worktree after each turn with the worker's report as the message |
| `agy_mode` | `auto` | Antigravity's mode: `auto` or `accept-edits` |
| `wait_interval` | `20` | seconds between checks in `holt wait` |
| `warn_amber`, `warn_red` | `50`, `80` | usage colours |
| `downgrade_5h` | `75` | see above |
| `no_fable_7d` | `80` | see above |
| `pause_5h`, `pause_7d` | `90`, `95` | see above |
| `max_workers` | — | workers one account may run at once |
| `KEY.ACCOUNT` | — | that account's own value of `role`, `pause_5h`, `pause_7d`, `downgrade_5h`, `no_fable_7d` or `max_workers` (`holt account set`) |
| `notify_cmd` | — | extra command run by `holt wait --notify`, with the message in `$HOLT_MESSAGE` (for example a Telegram or ntfy push) |

## Permissions for headless workers

Workers run unattended, so their permissions are decided up front. The default
(`claude_permission_mode = auto`) lets Claude Code's own classifier approve safe actions inside the
worktree, and holt pre-approves the git commands a worker needs. `git push`, `git switch`,
`git remote` and `git worktree` are blocked outright (`claude_disallowed_tools`), so a worker can't
publish anything or leave its branch. Codex workers run in Codex's `workspace-write` sandbox, which
has no network by default. For stricter repos use `acceptEdits` and add the exact test commands to
`claude_allowed_tools`, for example
`Bash(git add:*),Bash(git commit:*),Bash(git status:*),Bash(git diff:*),Bash(git log:*),Bash(npm test:*)`.

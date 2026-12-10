# Changelog

## Unreleased

- HoltBar does the work too, not just shows it. It has five tabs: **Now** (answer a worker's
  question, ask for changes, merge, stop, clean or discard, start a task again on another account),
  **Accounts** (add accounts, set roles, set the default worker and per-account limits, refresh
  usage, remove), **Machines** (add and install, set slots and roles, RAM and disk), **Stats**
  (usage over time per account, tasks and spend), and **Settings** (global limits, default
  worker, worker permissions). Only signing in still opens Terminal.
- Account roles: `lead` (the orchestrator's account: no worker tasks), `worker`, `both`, `off`.
  `holt account set|unset|default`.
- Per-account limits: `pause_5h`, `pause_7d`, `downgrade_5h`, `no_fable_7d`, and a new
  `max_workers` cap, globally or per account.
- `holt config` reads and writes the config file; `holt machine set` changes a machine's slots,
  roles, tmux session or host.
- `holt dash --json` adds `config`, every task (for stats), account roles and limits, and each
  machine's free disk space.
- HoltBar's Now tab and `holt dash` list **queued** tasks: on a board, not started yet.
- HoltBar's Now tab and `holt dash` list the Claude Code sessions you have open that are working.
- Claude usage is read even when every session runs in the desktop app, and numbers left over from
  another login are ignored.
- Each account's email: click the person icon in HoltBar, or see the new column in `holt accounts`.
- Fix: a signed-out account showed as `?` or "no session has run" instead of signed out.
- Fix: holt couldn't read Antigravity's event stream: a running worker showed "starting…", and its
  report, questions and token count were lost.
- Fix: Antigravity usage was always blank, so its accounts never paused at their limit. holt now
  reads the 5-hour and weekly windows `agy usage --json` reports.
- Fix: a worker's status check could take git's index lock while holt was committing a Codex
  worker's turn, which left the work uncommitted (`--no-optional-locks`).
- The README now says the lead can be any agent (Claude Code, Codex, T3 Code, ...). A Linux tray
  app is coming soon.

## 0.1.0

First public release.

- `holt`: task board per repo; spawn, wait, send, verify, merge and clean workers on Claude Code,
  Codex and Antigravity accounts.
- `holt-agent`: runs workers locally or on other machines over SSH; git mirrors carry code there
  and results back.
- Usage-limit awareness: reads each account's 5-hour and weekly usage; downgrades or refuses new
  work near a limit; never switches accounts on its own.
- Routing table: model and effort by kind of work.
- `holt dash`: everything at a glance, as text or JSON.
- Claude Code plugin: `orchestrate` and `worker` skills, `/holt:lead`, `/holt:status`,
  `/holt:review`, reviewer and scout agents, a SessionStart hook.
- HoltBar: a native macOS menu-bar app.
- macOS bash 3.2 and Linux; 64 end-to-end tests with stub CLIs.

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
- The README now says the lead can be any agent (Claude Code, Codex, T3 Code, ...).
- **Linux and Omarchy** ([docs/linux.md](docs/linux.md)):
  - A holt widget for the Omarchy bar (`linux/omarchy/holt.bar`): running workers, tasks that need
    you (click one to open its result), every account's 5-hour and weekly usage, machines, and a
    notification when a task newly needs you. Clicking it opens a panel built like Omarchy's Wi-Fi,
    Bluetooth and audio panels (same parts, keyboard, Tab between panels, theme, language and
    motion). `holt install` installs it and puts it on the bar (`--no-bar` leaves the bar alone);
    when it replaces a changed widget it restarts the Omarchy shell so the new code loads.
  - Omarchy's `claude` and `codex` wrappers can't move `claude:main` / `codex:main` workers onto the
    account the lead runs on: holt pins main explicitly.
  - `holt wait --notify` uses Omarchy's notifier and refreshes the bar widget.
  - `holt-agent probe` reports the battery on Linux laptops; install hints name pacman, apt or dnf.
- `holt statusline` (`holt install --statusline`): Claude Code's status line shows the account and
  its 5-hour and weekly usage, in tmux as pane options for a theme to draw. Every refresh records
  the account's live usage, so limits work without waiting for Claude's own cache.
- A worker turn's `rate_limit_event` updates the account's usage too.
- Fix: several sessions on one account made its usage bounce (an idle session kept reporting its
  older, lower numbers). Readings now merge per window: the highest within a window, a new window
  replaces the old one.
- Fix: a worker's QUESTION that mentions "rate limit" or "429" was taken for a limit hit.
- Fix: live usage written in the same second as the usage cache was missed under bash 3.2.
- Fix: several holt runs reading usage at once (the Omarchy bar starts one per monitor) shared one
  temp file, so some accounts came back "unreachable" with no usage. Each run now has its own, and
  a failed read falls back to the last cached reading.
- `tests/test-holt-bar`: the bar widget's strings, plain-text safety, and the checks on task ids and
  paths that reach the terminal.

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

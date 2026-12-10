# Changelog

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

# Security

holt runs coding agents with write access to worktrees on your machines. Things to know:

- **Credentials.** holt never reads, copies or transmits login tokens. Each CLI keeps its own login
  (the macOS Keychain, or its config folder). holt only sets `CLAUDE_CONFIG_DIR` / `CODEX_HOME` to
  choose a profile.
- **Workers are unattended.** Claude workers run with `--permission-mode auto` by default, with
  `git push`, `git switch`, `git remote` and `git worktree` blocked. Codex workers run in Codex's
  `workspace-write` sandbox. Tighten this with `claude_permission_mode = acceptEdits` and an explicit
  `claude_allowed_tools` for sensitive repos ([docs/limits-and-models.md](docs/limits-and-models.md)).
- **Nothing reaches your branch without `holt merge`.** Review the diff (`holt result`) first.
- **SSH.** Remote machines are reached with your own SSH config, in `BatchMode`, so holt never
  prompts for or stores passwords.

Report a vulnerability privately through GitHub's "Report a vulnerability" (Security tab) rather
than in a public issue.

# Machines: the Air, a Linux box, a server far away

Usage limits belong to **accounts**, not machines. Another machine gives you RAM, CPU, a second
browser and a place for accounts to live. It does not give you more quota. So:

- **Each account lives on one machine** and is signed in there once.
- **The lead stays on your main Mac** (Claude Code Desktop). It sends each task to the machine
  where the chosen account lives, over SSH.
- **Git carries the code**: your commit goes to a bare mirror on that machine, the worker works in
  a worktree there, and its branch comes back to you for `holt merge`.

```
this Mac (lead)                                   air (worker machine)
  repo/.git ── push holt-base/t04 ────────────▶   ~/holt/repos/shop.git (bare mirror)
                                                   ~/.worktrees/shop/t04  (branch holt/t04-…)
  holt wait ── ssh: holt-agent status ────────▶   claude (CLAUDE_CONFIG_DIR=~/.claude-d) -p …
  holt merge ◀── git fetch holt/t04-… ─────────
```

## Requirements on the worker machine

- SSH from the lead **without a password prompt** (keys; Tailscale works well across networks).
- `bash`, `git`, `jq`, and the CLIs of the accounts that live there.
- Enough disk for the worktrees, plus whatever the repo's setup hook installs.

## Add one

```bash
holt machine add air my-air.local --slots 2 --roles browser,agy,heavy --tmux main
holt machine install air
holt account add claude:c --on air
holt account login claude:c          # browser sign-in on the Air (interactive ssh)
holt machines
```

- **slots**: how many workers may run there at once. An 8 GB Mac: 2. A 16 GB box: 3–4. Each
  Claude worker uses about 0.5–1 GB, plus whatever the tests use.
- **roles**: free-form labels the lead uses to place work: `browser` (computer use, browser
  tests), `heavy` (big test suites, builds), `agy`, `linux`, `review`.
- **tmux**: on macOS, a tmux session that runs in the GUI login. Jobs started there can reach the
  login Keychain, which Antigravity needs. Jobs started from a plain SSH session can't. Without it,
  holt starts jobs with `nohup`, which is fine for Claude with a `setup-token` and for Codex.

### A second Mac

If the worker Mac should run Antigravity (or anything else that reads the login Keychain), start a
tmux session **from its GUI login** (Terminal.app, or a LaunchAgent at login) and register it with
`--tmux <session>`. A tmux server started from SSH has no Keychain access. Keep the machine on
power and stop it from sleeping (`sudo pmset -c sleep 0`): `holt machines` and HoltBar warn when
it's on battery.

### A Linux box or cloud server

Any small VPS works (4 vCPU and 8 GB is plenty for two or three workers). Install `git`, `jq` and
the CLIs. Sign in with `holt account login claude:x`: it runs the login over interactive SSH. If
the CLI's browser flow can't complete there, run `claude setup-token` on a machine with a browser
signed in to *that* account, and set the token as `CLAUDE_CODE_OAUTH_TOKEN` in the server account's
`~/.profile`, for that profile only. Don't run the same account's token on two machines at once.

## Which work goes where

| Work | Where |
|---|---|
| Planning, review, merging | the lead, on your main Mac |
| Normal implementation | wherever the chosen account lives |
| Big test suites, builds, Docker | a `heavy` machine (most free RAM) |
| Browser automation, computer use | a machine with the `browser` role |
| Antigravity (Gemini) bulk work | the machine where that Google account is signed in |
| Anything needing your files or secrets that aren't in git | this Mac (copy them in a setup hook otherwise) |

## When a machine goes away

Jobs keep running if a machine is only unreachable (Wi-Fi drop). `holt wait` picks up again when it
comes back. If the machine reboots, its jobs become `lost`: `holt logs t04`, then
`holt send t04 "continue"` (which resumes the conversation) or spawn it again.

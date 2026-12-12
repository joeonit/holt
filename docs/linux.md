# holt on Linux (and Omarchy)

holt itself is plain bash, git, jq and SSH, so the CLI, the lead's plugin and the workers run the
same on Linux as on macOS. This page covers what is different: no menu-bar app, but on
[Omarchy](https://omarchy.org) a bar widget, Omarchy's account wrappers, notifications, and the
account pill in tmux and Claude's status line, all in the current theme's colours.

## Install

```bash
sudo pacman -S --needed git jq tmux        # Arch / Omarchy; apt or dnf elsewhere
git clone https://github.com/joeonit/holt ~/holt
~/holt/bin/holt install --statusline
holt doctor
```

On Omarchy, `holt install` also copies the bar widget to `~/.config/omarchy/plugins/holt.bar` and
puts it on the right of the bar (`--no-bar` copies it but leaves your bar layout alone). Run
`holt install` again after `git pull`: it rewrites the widget only when it changed, and then
restarts the Omarchy shell (`omarchy-restart-shell`, about a second), because the shell's live
reload can keep running the old widget code.

## The bar widget (holt.bar): HoltBar for Linux

| The bar shows | Means |
|---|---|
| hexagon | holt is there, nothing running, nothing waiting |
| ▶ `2` | two workers running |
| ! `1`, in the urgent colour | one task needs you (finished, asked a question, failed, hit a limit) |
| dimmed | `holt` is not on this machine (`holt install`) |

- **Click**: holt's panel opens under the icon, built from the same parts as Omarchy's Wi-Fi,
  Bluetooth and audio panels, so it looks, opens and closes like them. It has a header (holt, how
  many accounts, running and waiting, the holt version) and these sections:
  - **Needs you**: click a task to open its result and board entry in Omarchy's floating terminal.
  - **Running**: holt's workers (tasks started with `holt spawn`): task, account @ machine, model,
    latest action.
  - **Sessions**: the agent sessions you run yourself (Claude Code today), working or idle, and in
    which folder. Antigravity and Codex sessions you open by hand are not tracked yet.
  - **Accounts**: role, default, email, and 5-hour and weekly meters (amber at `warn_amber`, red at
    `warn_red`).
  - **Machines**: shown when there is more than one, or one is unreachable.
  - **Dashboard** and **Refresh** buttons at the bottom.
- **Keyboard**, as in Omarchy's panels: ↑/↓ or j/k move, Enter opens, `r` refreshes, `d` opens the
  dashboard, Esc closes, Tab / Shift+Tab move to the next panel on the bar (and back).
- **Right-click**: refresh now. **Middle-click**: `holt dash` in the floating terminal.
- **A notification** when a task newly needs you; clicking it opens that task's result.
- **A hotkey** opens the panel on the focused monitor. In Omarchy 4 (Lua config), add to
  `~/.config/hypr/bindings.lua` (SUPER + ALT + H is free in Omarchy's defaults):

  ```lua
  o.bind("SUPER + ALT + H", "holt panel", { panel = "holt.bar" })
  ```

  Then check it with `hyprctl reload && hyprctl configerrors`. From a script or an older `.conf`
  setup, the command is `omarchy-shell shell toggle holt.bar ""`.

It reads `holt dash --json` every 60 seconds (every 20 while workers run; Omarchy's settings panel
changes the interval), and right after `holt wait --notify` reports something. The widget only
reads: every action opens holt in a terminal, where you see what runs. Colours, fonts, spacing and
motion come from Omarchy, so `omarchy theme set` restyles it, `omarchy toggle animations` stills it,
and right-to-left languages mirror it. Its strings follow Omarchy's language (English ships; add
`i18n/<code>.json` for more). Text from the board is shown as plain text.

HoltBar's management screens (add accounts, roles, limits, machines) have no widget yet: use
`holt account …`, `holt machine …` and `holt config …` (see [commands.md](commands.md)).

## Omarchy's account wrappers

Omarchy 4 puts wrappers in front of `claude` and `codex`
(`~/.local/state/omarchy/agent-accounts/bin`). When `CLAUDE_CONFIG_DIR` / `CODEX_HOME` is unset they
fill it with the account picked in Omarchy's Agents panel, or with the account of the session that
started them (`OMARCHY_AGENT_CLAUDE_HOME`, inherited by children). Without care, a lead running on
`claude:b` would start "main" workers on b.

holt handles this: `claude:main` and `codex:main` run with the config folder unset **and** an empty
`OMARCHY_AGENT_*_HOME`, which the wrappers read as "Main". Every other account gets its folder set
explicitly, which the wrappers leave alone. `holt doctor` shows the wrapper under **Omarchy**.

holt's profiles (`~/.claude-b`, `~/.claude-c`) are not in Omarchy's own registry
(`omarchy agent account list`), and they don't need to be. Omarchy's Agents panel keeps showing the
accounts it knows; holt's widget shows holt's.

## Usage numbers

Linux has no Keychain, so each account's login is `~/.claude-x/.credentials.json`, and its usage
comes from three places, freshest first:

1. `holt statusline`: every Claude session on that account, every 30 seconds
   (`holt install --statusline` sets it in `~/.claude/settings.json`, shared with every profile).
2. Each worker turn's `rate_limit_event` in Claude's stream.
3. Claude's own cache in `.claude.json`, which it refreshes only now and then.

`agy usage --json` (Antigravity 1.5) gives the Gemini group's 5-hour and weekly windows.

## The account pill in tmux and in Claude

`holt statusline` shows `lead main  5h 30% · 7d 60%` in the theme's colours. Inside tmux it draws
nothing in Claude and sets pane options instead (`@holt_acct`, `@holt_role`, `@holt_5h`,
`@holt_7d`), so the tmux theme draws the pill in the pane border and the status bar. A theme that
defines Omarchy's `@thm_*` palette can use:

```tmux
set -g @holt_on '#{&&:#{@holt_acct},#{==:#{pane_current_command},claude}}'
set -g @holt_badge '#{?pane_active,#{@thm_accent},#{@thm_muted}}'
set -g @holt_badge_fg '#{?pane_active,#{@thm_on_accent},#{@thm_fg}}'
set -g @holt_5h_fg '#{?#{e|>=:#{@holt_5h},80},#{@thm_red},#{?#{e|>=:#{@holt_5h},50},#{@thm_yellow},#{@thm_fg}}}'
set -g @holt_7d_fg '#{?#{e|>=:#{@holt_7d},80},#{@thm_red},#{?#{e|>=:#{@holt_7d},50},#{@thm_yellow},#{@thm_fg}}}'
set -g @holt_pill '#[fg=#{E:@holt_badge}]#[fg=#{E:@holt_badge_fg},bg=#{E:@holt_badge},bold]#{?#{@holt_role},#{@holt_role} ,}#{@holt_acct}#[bg=#{@thm_surface},nobold,fg=#{@thm_fg_dim}] 5h #[fg=#{E:@holt_5h_fg}]#{@holt_5h}%#[fg=#{@thm_fg_dim}] 7d #[fg=#{E:@holt_7d_fg}]#{@holt_7d}%#[default]'
set -g pane-border-format '#[align=centre] #{?#{E:@holt_on},#{E:@holt_pill},#{pane_index} #{pane_title}} '
set -g status-right '#{?#{E:@holt_on},#{E:@holt_pill} ,}'
```

Outside tmux it prints the pill at the right of Claude's status line (`HOLT_STATUSLINE_ALIGN=left`
keeps it left; `HOLT_STATUSLINE_INLINE=1` draws it in tmux too). Without Omarchy's palette files it
uses plain ANSI colours.

## Other Linux details

- **Notifications** (`holt wait --notify`): Omarchy's notifier when it is there, otherwise
  `notify-send`; `notify_cmd` in `holt config` runs as well.
- **Machines**: `holt machines` and `holt dash` read memory and load from `/proc`, and the battery
  from `/sys/class/power_supply` ("AC Power 80%").
- **Install hints** name `pacman`, `apt` or `dnf` instead of Homebrew.
- **Tests**: `tests/test-holt` stubs `omarchy`, `omarchy-shell` and the notifier, so it never
  touches your bar or desktop.

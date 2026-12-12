# holt core: paths, config, registries, git and task-file helpers.
# Sourced by bin/holt and bin/holt-agent. Written for bash 3.2 (macOS) and newer:
# no associative arrays, no ${x,,}, no mapfile; empty arrays expanded as ${a[@]+"${a[@]}"}.

HOLT_VERSION=0.1.0

holt_die() { printf 'holt: %s\n' "$*" >&2; exit 1; }
holt_warn() { printf 'holt: %s\n' "$*" >&2; }
# How to install a package on this OS: "brew install jq", "sudo pacman -S jq", ...
holt_pkg_hint() {
  if [ "$(uname -s)" = Darwin ]; then echo "brew install $1"
  elif command -v pacman >/dev/null 2>&1; then echo "sudo pacman -S --needed $1"
  elif command -v apt-get >/dev/null 2>&1; then echo "sudo apt install $1"
  elif command -v dnf >/dev/null 2>&1; then echo "sudo dnf install $1"
  else echo "install $1 with your package manager"; fi
}
# Omarchy: its shell (bar plugins) and CLI are there.
holt_is_omarchy() { command -v omarchy-shell >/dev/null 2>&1 && [ -d "$HOME/.config/omarchy" ]; }
holt_note() { printf '  %s\n' "$*" >&2; }

# Colours only on a terminal.
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_B=$'\e[1m' C_DIM=$'\e[2m' C_RED=$'\e[31m' C_GRN=$'\e[32m' C_YLW=$'\e[33m' C_CYN=$'\e[36m' C_0=$'\e[0m'
else
  C_B='' C_DIM='' C_RED='' C_GRN='' C_YLW='' C_CYN='' C_0=''
fi

: "${HOLT_CONFIG_DIR:=${XDG_CONFIG_HOME:-$HOME/.config}/holt}"
: "${HOLT_STATE_DIR:=${XDG_STATE_HOME:-$HOME/.local/state}/holt}"
: "${HOLT_WORKTREE_ROOT:=$HOME/.worktrees}"
: "${HOLT_MIRROR_ROOT:=$HOME/holt/repos}"

# Where this install lives (bin/ and lib/ next to each other), following symlinks without
# readlink -f (older macOS lacks it).
holt_resolve_self() {
  local f=$1 d
  while [ -L "$f" ]; do
    d=$(cd -P "$(dirname "$f")" && pwd)
    f=$(readlink "$f")
    case $f in /*) ;; *) f="$d/$f" ;; esac
  done
  cd -P "$(dirname "$f")/.." && pwd
}

holt_now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
holt_epoch() { date +%s; }
# File modification time in epoch seconds. GNU first: GNU `stat -f` means "file system" and
# succeeds with garbage, while BSD `stat` rejects -c, so this order works on both.
holt_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null; }

# "~/x" -> "$HOME/x" (registries store paths with ~ so they work on every machine).
holt_expand() {
  case $1 in
    "~") printf '%s' "$HOME" ;;
    "~/"*) printf '%s/%s' "$HOME" "${1#\~/}" ;;
    *) printf '%s' "$1" ;;
  esac
}

# Shell-quote arguments for a remote command line.
holt_qargs() {
  local a out=""
  for a in "$@"; do out="$out $(printf '%q' "$a")"; done
  printf '%s' "${out# }"
}

holt_trim() { local s=$1; s=${s#"${s%%[![:space:]]*}"}; s=${s%"${s##*[![:space:]]}"}; printf '%s' "$s"; }

# ---------- age formatting ----------
holt_age() { # seconds -> 5s / 12m / 3h / 2d
  local s=${1:-0}
  if [ "$s" -lt 60 ]; then echo "${s}s"
  elif [ "$s" -lt 3600 ]; then echo "$((s / 60))m"
  elif [ "$s" -lt 172800 ]; then echo "$((s / 3600))h"
  else echo "$((s / 86400))d"; fi
}

# ISO-8601 UTC -> epoch, on BSD and GNU date.
holt_iso_epoch() {
  local t=${1%%.*}; t=${t%Z}; t=${t%+00:00}
  date -u -j -f '%Y-%m-%dT%H:%M:%S' "$t" +%s 2>/dev/null || date -u -d "$1" +%s 2>/dev/null || echo 0
}

# ---------- registries (plain text, one record per line, # comments) ----------
# accounts:  <vendor:name>  <machine>  [ENV=VALUE ...]
# machines:  <name>  <ssh_host|->  <slots>  <roles,comma>  [tmux_session|-]
holt_accounts_file() { echo "$HOLT_CONFIG_DIR/accounts"; }
holt_machines_file() { echo "$HOLT_CONFIG_DIR/machines"; }
holt_config_file() { echo "$HOLT_CONFIG_DIR/config"; }

holt_records() { # file -> non-comment, non-empty lines
  [ -r "$1" ] || return 0
  sed -e 's/#.*$//' -e 's/[[:space:]]*$//' "$1" | awk 'NF'
}

holt_account_line() { holt_records "$(holt_accounts_file)" | awk -v a="$1" '$1 == a { print; exit }'; }
holt_machine_line() { holt_records "$(holt_machines_file)" | awk -v m="$1" '$1 == m { print; exit }'; }

# Accept "b" for "claude:b".
holt_norm_account() {
  case $1 in *:*) printf '%s' "$1" ;; *) printf 'claude:%s' "$1" ;; esac
}
holt_vendor() { printf '%s' "${1%%:*}"; }
holt_acct_name() { printf '%s' "${1#*:}"; }
# A slug safe for paths, branches, tmux and session names: claude:b -> b, codex:work -> codex-work.
holt_acct_slug() {
  case $1 in claude:*) printf '%s' "${1#claude:}" ;; *) printf '%s' "$1" | tr ':' '-' ;; esac
}

holt_account_machine() {
  local l; l=$(holt_account_line "$1")
  if [ -n "$l" ]; then printf '%s' "$l" | awk '{print $2}'; else echo local; fi
}

# Environment for an account, one KEY=VALUE per line. "-KEY" means unset KEY.
# Registry entries win; otherwise the conventions: claude:main = unset CLAUDE_CONFIG_DIR,
# claude:x = ~/.claude-x, codex:main = ~/.codex, codex:x = ~/.codex-x, agy = nothing.
#
# Omarchy (Linux) puts wrappers in front of `claude` and `codex` that fill an UNSET
# CLAUDE_CONFIG_DIR / CODEX_HOME with the account picked in Omarchy's menu, or with the account
# the calling session runs on (OMARCHY_AGENT_*_HOME, exported to its children). So a lead running
# on another account would start "main" workers on that account. An empty OMARCHY_AGENT_*_HOME
# means "main" to those wrappers, and nothing to anything else.
holt_account_env() {
  local acct=$1 l extra
  l=$(holt_account_line "$acct")
  extra=$(printf '%s' "$l" | awk '{ for (i = 3; i <= NF; i++) print $i }')
  if [ -n "$extra" ]; then printf '%s\n' "$extra"; return; fi
  case $acct in
    claude:main) echo "-CLAUDE_CONFIG_DIR"; echo "OMARCHY_AGENT_CLAUDE_HOME=" ;;
    claude:*) echo "CLAUDE_CONFIG_DIR=~/.claude-${acct#claude:}" ;;
    codex:main) echo "-CODEX_HOME"; echo "OMARCHY_AGENT_CODEX_HOME=" ;;
    codex:*) echo "CODEX_HOME=~/.codex-${acct#codex:}" ;;
    *) : ;;
  esac
}

# `claude` as the main account (~/.claude), whatever account the caller runs on (see above).
holt_claude_main() { env -u CLAUDE_CONFIG_DIR OMARCHY_AGENT_CLAUDE_HOME= claude "$@"; }

# ---------- live usage: the newest numbers seen for an account on this machine ----------
# Written by `holt statusline` (Claude Code's status line, every refresh) and by holt-agent after
# each worker turn (Claude's rate_limit_event). One JSON object:
#   {five_hour, seven_day, five_resets, seven_resets, at (epoch), source}
holt_live_file() { printf '%s/live/%s.json' "$HOLT_STATE_DIR" "$(printf '%s' "$1" | tr ':' '_')"; }
holt_live_write() { # account json
  local f; f=$(holt_live_file "$1")
  mkdir -p "${f%/*}" && printf '%s\n' "$2" >"$f.$$" && mv "$f.$$" "$f"
}
# Merge a new reading into the account's live record, window by window. Every session on an account
# reports the usage of ITS OWN last API call, so an idle session keeps reporting old, lower numbers;
# written blindly, sessions on one account overwrite each other every 30 s and the number bounces.
# Within one window usage only grows, so: same window (resets within 5 min of each other) -> the
# higher number; a later reset -> a new window, the new reading; an older or already-past reset ->
# keep what is there.
holt_live_merge() { # account json
  local f old new
  f=$(holt_live_file "$1")
  old=$(cat "$f" 2>/dev/null); [ -n "$old" ] || old=null
  new=$(jq -cn --argjson o "$old" --argjson n "$2" --argjson now "$(holt_epoch)" '
    def ep: if type == "number" then (if . > 1e11 then . / 1000 else . end)
            elif type == "string" then (try (sub("\\.[0-9]+"; "") | fromdateiso8601) catch null) else null end;
    def pick(v; r):
      ($o[v] // null) as $ov | ($o[r] // null) as $or | ($n[v] // null) as $nv | ($n[r] // null) as $nr
      | ($or | ep) as $oe | ($nr | ep) as $ne
      | if $nv == null then [$ov, $or]
        elif $ov == null or $oe == null or $oe < $now then (if $ne != null and $ne < $now then [$ov, $or] else [$nv, $nr] end)
        elif $ne == null then [([$ov, $nv] | max), $or]
        elif $ne > $oe + 300 then [$nv, $nr]
        elif $ne < $oe - 300 then [$ov, $or]
        else [([$ov, $nv] | max), $or] end;
    if $o == null then $n
    else pick("five_hour"; "five_resets") as [$f, $fr] | pick("seven_day"; "seven_resets") as [$s, $sr]
      | $n + {five_hour: $f, five_resets: $fr, seven_day: $s, seven_resets: $sr} end' 2>/dev/null) || new=$2
  holt_live_write "$1" "${new:-$2}"
}

holt_list_accounts() { holt_records "$(holt_accounts_file)" | awk '{print $1}'; }
holt_list_machines() { holt_records "$(holt_machines_file)" | awk '{print $1}'; }

holt_machine_field() { # machine field-number -> value ("-" if missing)
  local l; l=$(holt_machine_line "$1")
  if [ -z "$l" ] && [ "$1" = local ]; then
    case $2 in 2) echo - ;; 3) echo 3 ;; 4) echo lead ;; *) echo - ;; esac; return
  fi
  printf '%s' "$l" | awk -v n="$2" '{ v = $n; if (v == "") v = "-"; print v }'
}
holt_machine_host() { holt_machine_field "$1" 2; }
holt_machine_is_local() { [ "$(holt_machine_host "$1")" = - ]; }

# key=value config, with defaults.
holt_cfg() {
  local v=""
  [ -r "$(holt_config_file)" ] &&
    v=$(holt_records "$(holt_config_file)" | awk -F= -v k="$1" '{ kk = $1; gsub(/[[:space:]]/, "", kk) } kk == k { sub(/^[^=]*=[[:space:]]*/, ""); print; exit }')
  if [ -n "$v" ]; then printf '%s' "$v"; else printf '%s' "${2:-}"; fi
}

# Per-account settings live in the same file as "KEY.ACCOUNT = VALUE" (pause_5h.claude:b = 70)
# and win over the global "KEY = VALUE".
HOLT_ACCOUNT_KEYS="role pause_5h pause_7d downgrade_5h no_fable_7d max_workers"
holt_acct_cfg() { holt_cfg "$2.$1" "$(holt_cfg "$2" "${3:-}")"; }
# both (default): lead sessions and workers; lead: the orchestrator's account, no worker tasks;
# worker: workers only; off: no new work.
holt_account_role() { holt_cfg "role.$1" both; }

# Write "key = value" into the config file: replaces the key's live line, or appends one.
# Comments and every other line stay as they are.
holt_cfg_set() {
  local k=$1 v=$2 f tmp
  f=$(holt_config_file); mkdir -p "$HOLT_CONFIG_DIR"; [ -e "$f" ] || : >"$f"
  tmp=$(mktemp "$f.XXXXXX") || return 1
  awk -v k="$k" -v v="$v" -v del="${3:-}" '
    { s = $0; sub(/#.*/, "", s); i = index(s, "="); kk = i ? substr(s, 1, i - 1) : ""; gsub(/[[:space:]]/, "", kk) }
    i && kk == k { if (!done && del == "") print k " = " v; done = 1; next }
    { print }
    END { if (!done && del == "") print k " = " v }' "$f" >"$tmp" && cat "$tmp" >"$f"
  rm -f "$tmp"
}
holt_cfg_unset() { holt_cfg_set "$1" "" delete; }

# ---------- git / repo ----------
# The lead's checkout: the main worktree of whatever repo we are in.
holt_main_root() {
  local common
  common=$(git -C "${1:-.}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
  case $common in
    */.git) dirname "$common" ;;
    *) git -C "${1:-.}" rev-parse --show-toplevel ;;
  esac
}
holt_common_dir() { git -C "${1:-.}" rev-parse --path-format=absolute --git-common-dir; }

# A repo's slug: folder name plus a short hash of its path, so ~/a/app and ~/b/app don't collide.
holt_repo_slug() {
  local root=$1 name h
  name=$(basename "$root" | tr -c 'A-Za-z0-9_\n-' '_')
  h=$(printf '%s' "$root" | cksum | awk '{ printf "%04x", $1 % 65536 }')
  printf '%s-%s' "$name" "$h"
}
holt_repo_name() { basename "$1"; }

# ---------- task files: flat YAML frontmatter + Markdown ----------
fm_get() {
  awk -v k="$2" '
    NR == 1 && $0 == "---" { fm = 1; next }
    fm && $0 == "---" { exit }
    fm { i = index($0, ":"); if (i && substr($0, 1, i - 1) == k) { v = substr($0, i + 1); sub(/^ /, "", v); print v; exit } }
  ' "$1"
}

fm_set() { # file key value (value made single-line)
  local f=$1 k=$2 v tmp
  v=$(printf '%s' "$3" | tr '\n' ' ' | sed 's/[[:space:]]*$//')
  tmp=$(mktemp "${f}.XXXXXX") || return 1
  awk -v k="$k" -v v="$v" '
    NR == 1 && $0 == "---" { fm = 1; print; next }
    fm && $0 == "---" { if (!done) print k ": " v; fm = 0; done = 1; print; next }
    fm { i = index($0, ":"); if (i && substr($0, 1, i - 1) == k) { if (!done) print k ": " v; done = 1; next } }
    { print }
  ' "$f" >"$tmp" && mv "$tmp" "$f"
}

fm_log() { # file who message -> append to the ## Log section (always the last section)
  printf -- '- %s %s: %s\n' "$(date '+%Y-%m-%d %H:%M')" "$2" "$(printf '%s' "$3" | tr '\n' ' ')" >>"$1"
}

fm_body_section() { # file "Brief" -> that section's text
  awk -v s="## $2" '
    $0 == s { on = 1; next }
    on && /^## / { exit }
    on { print }
  ' "$1"
}

# glob_match string pattern (case can't sit inside $( ) in bash 3.2, so it lives here)
glob_match() { case $1 in $2) return 0 ;; *) return 1 ;; esac; }

# Can this vendor's worker commit inside its sandbox? Codex's workspace-write sandbox keeps git
# metadata read-only (even with --add-dir), so holt commits for it after each turn.
driver_self_commits() {
  case " $(holt_cfg autocommit_vendors codex) " in *" $1 "*) return 1 ;; *) return 0 ;; esac
}

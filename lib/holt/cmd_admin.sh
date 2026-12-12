# holt admin commands: init, install, accounts, machines, usage, route, doctor.

# Shared from ~/.claude into every extra Claude profile (never the login itself).
HOLT_SHARED="settings.json CLAUDE.md skills agents commands output-styles themes hooks plugins"

# ---------- holt init ----------
cmd_init() {
  mkdir -p "$HOLT_CONFIG_DIR" "$HOLT_STATE_DIR"
  local af mf cf d
  af=$(holt_accounts_file); mf=$(holt_machines_file); cf=$(holt_config_file)
  if [ -e "$af" ]; then echo "  kept $af"; else
    {
      echo "# holt accounts: one per line.  <vendor:name>  <machine>  [ENV=VALUE ...]"
      echo "# The machine is where the account is signed in (see machines). With no ENV, holt uses the"
      echo "# conventions: claude:main = ~/.claude (CLAUDE_CONFIG_DIR unset), claude:x = ~/.claude-x,"
      echo "# codex:main = ~/.codex, codex:x = ~/.codex-x (CODEX_HOME), agy = the machine's one Google login."
      echo "# Example of an account on the Air:   claude:b   air"
      command -v claude >/dev/null && echo "claude:main   local"
      for d in "$HOME"/.claude-*; do [ -d "$d" ] && printf 'claude:%-8s local\n' "${d##*/.claude-}"; done
      [ -d "$HOME/.codex" ] && echo "codex:main    local"
      for d in "$HOME"/.codex-*; do [ -d "$d" ] && printf 'codex:%-9s local\n' "${d##*/.codex-}"; done
      command -v agy >/dev/null && echo "agy:main      local"
    } >"$af"
    echo "  wrote $af"
  fi
  if [ -e "$mf" ]; then echo "  kept $mf"; else
    cat >"$mf" <<'EOF'
# holt machines: one per line.
# <name>  <ssh host or - for this machine>  <worker slots>  <roles,comma-separated>  [tmux session|-]
# The tmux session matters on macOS workers: jobs started inside a GUI-session tmux can use the
# login Keychain (agy keeps its login there). Add machines with:  holt machine add air my-air.local
local   -   3   lead,review
EOF
    echo "  wrote $mf"
  fi
  if [ -e "$cf" ]; then echo "  kept $cf"; else
    cat >"$cf" <<'EOF'
# holt settings (key = value). Everything here is optional; these are the defaults.
# default_worker = claude:b          # account `holt spawn` uses when none is given
# claude_permission_mode = auto      # auto | acceptEdits | dontAsk | bypassPermissions (headless workers)
# agy_mode = auto                    # auto | accept-edits
# wait_interval = 20                 # seconds between checks in `holt wait`
# warn_amber = 50                    # usage colours
# warn_red = 80
# downgrade_5h = 75                  # at this 5-hour usage, new Claude workers drop to sonnet/medium
# pause_5h = 90                      # refuse new work on an account at this 5-hour usage
# pause_7d = 95                      # ... or this weekly usage
# no_fable_7d = 80                   # no Fable above this weekly usage
# notify_cmd =                       # extra command run on `holt wait --notify` ($HOLT_MESSAGE)
EOF
    echo "  wrote $cf"
  fi
  echo
  echo "Next: holt accounts   (check sign-ins)   ·   holt doctor   ·   docs/quickstart.md"
}

# ---------- holt install ----------
cmd_install() {
  local noplugin=0 statusline=0 nobar=0 bin="$HOME/.local/bin" f
  while [ $# -gt 0 ]; do
    case $1 in --no-plugin) noplugin=1 ;; --statusline) statusline=1 ;; --no-bar) nobar=1 ;;
      *) holt_die "install: --no-plugin, --statusline, --no-bar" ;; esac
    shift
  done
  mkdir -p "$bin"
  for f in holt holt-agent; do
    if [ -L "$bin/$f" ] || [ ! -e "$bin/$f" ]; then ln -sf "$HOLT_HOME/bin/$f" "$bin/$f"; echo "  linked $bin/$f"
    else holt_warn "$bin/$f exists and is not a link: left alone"; fi
  done
  case ":$PATH:" in *":$bin:"*) ;; *) holt_warn "$bin is not on your PATH: add  export PATH=\"\$HOME/.local/bin:\$PATH\"  to ~/.zshrc" ;; esac
  [ -d "$HOLT_CONFIG_DIR" ] || cmd_init
  if [ "$noplugin" = 0 ] && command -v claude >/dev/null; then
    echo "  Claude Code plugin (skills, /holt: commands, reviewer agent, SessionStart hook):"
    holt_claude_main plugin marketplace add "$HOLT_HOME" >/dev/null 2>&1 ||
      holt_claude_main plugin marketplace update holt >/dev/null 2>&1
    if holt_claude_main plugin install holt@holt >/dev/null 2>&1; then
      echo "  installed holt@holt (shared with every profile that links ~/.claude/plugins). Run /reload-plugins in open sessions."
    else
      holt_warn "plugin install failed; inside Claude: /plugin marketplace add $HOLT_HOME  then  /plugin install holt@holt"
    fi
  fi
  [ "$statusline" = 1 ] && install_statusline "$bin/holt"
  holt_is_omarchy && install_omarchy_bar "$nobar"
  return 0
}

# Omarchy: the holt bar widget (linux/omarchy/holt.bar), the Linux counterpart of HoltBar.
# Copied, not linked: the shell resolves a link to its real path and its file watcher doesn't follow
# links, so a linked plugin never reloads. Even a copy's live reload can keep the old code running
# (seen on Omarchy 3.x: the panel kept its old look until the shell restarted), so when `holt install`
# replaces a changed widget it restarts the shell, which takes a second (run it after `git pull`).
OMARCHY_PLUGIN_ID=holt.bar
install_omarchy_bar() { # nobar
  local src="$HOLT_HOME/linux/omarchy/$OMARCHY_PLUGIN_ID" dst="$HOME/.config/omarchy/plugins/$OMARCHY_PLUGIN_ID"
  local updated=0
  [ -d "$src" ] || return 0
  mkdir -p "${dst%/*}"
  if [ -L "$dst" ]; then rm -f "$dst"   # an older holt linked it
  elif [ -e "$dst" ] && ! jq -e --arg id "$OMARCHY_PLUGIN_ID" '.id == $id' "$dst/manifest.json" >/dev/null 2>&1; then
    holt_warn "$dst exists and is not holt's plugin: left alone"; return 0
  fi
  if diff -rq "$src" "$dst" >/dev/null 2>&1; then echo "  Omarchy bar widget: $dst up to date"
  else
    [ -d "$dst" ] && updated=1
    rm -rf "$dst" && mkdir -p "$dst" && cp -R "$src/." "$dst/" && echo "  Omarchy bar widget: installed $dst"
    if [ "$updated" = 1 ] && command -v omarchy-restart-shell >/dev/null && omarchy-shell shell ping >/dev/null 2>&1; then
      omarchy-restart-shell >/dev/null 2>&1 && echo "  Omarchy bar widget: restarted the shell so the new widget loads"
    fi
  fi
  if [ "$1" = 1 ]; then echo "  put it on the bar with:  omarchy bar put $OMARCHY_PLUGIN_ID --section right"; return 0; fi
  # `put` leaves a widget that is already on the bar where it is. A plugin linked a moment ago may
  # not be discovered yet: reload the shell's plugins and try once more.
  if omarchy bar put "$OMARCHY_PLUGIN_ID" --section right >/dev/null 2>&1 ||
    { omarchy-shell shell reloadPlugins >/dev/null 2>&1; sleep 2; omarchy bar put "$OMARCHY_PLUGIN_ID" --section right >/dev/null 2>&1; }; then
    echo "  Omarchy bar widget: on the bar (click: card · right-click: refresh · middle-click: holt dash)"
  else
    holt_warn "omarchy bar put $OMARCHY_PLUGIN_ID failed; run it yourself"
  fi
}

# Claude Code's status line -> `holt statusline`, in ~/.claude/settings.json (shared by every
# profile that links it). Refreshed every 30 s, so idle sessions keep their account's usage
# current. A backup of settings.json goes next to it.
install_statusline() {
  local holt=$1 s="$HOME/.claude/settings.json" cur tmp
  [ -e "$s" ] || { mkdir -p "$HOME/.claude"; echo '{}' >"$s"; }
  cur=$(jq -r '.statusLine.command // empty' "$s" 2>/dev/null) || holt_die "$s is not valid JSON: nothing changed"
  if [ "$cur" = "$holt statusline" ]; then echo "  status line: already holt statusline"; return 0; fi
  cp "$s" "$s.bak-$(date +%Y%m%d-%H%M%S)"
  tmp=$(mktemp "${TMPDIR:-/tmp}/holt-settings.XXXXXX")
  # Write through the file, not a rename: the profiles' settings.json are links to it.
  jq --arg c "$holt statusline" '.statusLine = {type: "command", command: $c, refreshInterval: 30}' "$s" >"$tmp" &&
    cat "$tmp" >"$s" && echo "  status line: holt statusline${cur:+ (was: $cur)}; backup next to $s"
  rm -f "$tmp"
}

# ---------- accounts ----------
cmd_accounts() {
  local json=0; [ "${1:-}" = --json ] && json=1
  local a m u signed
  local machines; machines=$( (holt_list_accounts | while read -r a; do holt_account_machine "$a"; done) | sort -u)
  # Sign-in state, one holt-agent call per machine.
  local states=""
  for m in $machines; do states="$states
$(agent_call "$m" accounts 2>/dev/null | jq -c --arg m "$m" '. + {machine:$m}')"; done
  if [ "$json" = 1 ]; then
    for a in $(holt_list_accounts); do
      m=$(holt_account_machine "$a"); u=$(usage_json "$a")
      local key=$a; [ "$(holt_vendor "$a")" = agy ] && key="agy:(this machine)"
      printf '%s\n' "$states" | jq -c --arg a "$a" --arg k "$key" --arg m "$m" --argjson u "$u" --arg role "$(holt_account_role "$a")" \
        'select(.account == $k and .machine == $m) | . + {account:$a, usage:$u, role:$role}' 2>/dev/null
    done
    return
  fi
  printf '%s%-14s %-8s %-7s %-10s %-9s %-6s %-6s %-13s %s%s\n' "$C_DIM" ACCOUNT MACHINE ROLE SIGNED-IN PLAN 5H 7D "SIGN-IN ENDS" EMAIL "$C_0"
  for a in $(holt_list_accounts); do
    m=$(holt_account_machine "$a")
    local line acc_key=$a
    [ "$(holt_vendor "$a")" = agy ] && acc_key="agy:(this machine)"
    line=$(printf '%s\n' "$states" | jq -c --arg a "$acc_key" --arg m "$m" 'select(.account == $a and .machine == $m)' 2>/dev/null | head -1)
    signed=$(printf '%s' "$line" | jq -r '.signed_in | values' 2>/dev/null)
    case $signed in true) signed="${C_GRN}yes${C_0}" ;; false) signed="${C_RED}no${C_0}" ;; *) signed="${C_DIM}?${C_0}" ;; esac
    u=$(usage_json "$a")
    printf '%-14s %-8s %-7s %-19s %-9s %s  %s  %-13s %s\n' "$a" "$m" "$(holt_account_role "$a")" "$signed" "$(printf '%s' "$line" | jq -r '.plan // "-"' 2>/dev/null)" \
      "$(pct_color "$(printf '%s' "$u" | jq -r '.five_hour // empty')")" "$(pct_color "$(printf '%s' "$u" | jq -r '.seven_day // empty')")" \
      "$(printf '%s' "$line" | jq -r '.ends // "-" | tostring | .[0:10]' 2>/dev/null)" \
      "$(printf '%s' "$line" | jq -r '.email // (if .last_email then "(was \(.last_email))" else "-" end)' 2>/dev/null)"
  done
}

cmd_account() {
  local sub=${1:-}; [ $# -gt 0 ] && shift
  case $sub in
    add) account_add "$@" ;;
    login) account_login "$@" ;;
    set) account_set "$@" ;;
    unset) local a k; a=$(holt_norm_account "${1:?usage: holt account unset ACCOUNT KEY}"); k=${2:?key}
      case " $HOLT_ACCOUNT_KEYS " in *" $k "*) ;; *) holt_die "account keys: $HOLT_ACCOUNT_KEYS" ;; esac
      holt_cfg_unset "$k.$a"; echo "$a $k: back to the global setting ($(holt_acct_cfg "$a" "$k" "$(cfg_default "$k")"))" ;;
    default) local a; a=$(holt_norm_account "${1:?usage: holt account default ACCOUNT}")
      [ -n "$(holt_account_line "$a")" ] || holt_die "$a is not in $(holt_accounts_file)"
      holt_cfg_set default_worker "$a"; echo "default worker: $a" ;;
    rm | remove) local a k; a=$(holt_norm_account "${1:?account}"); local f; f=$(holt_accounts_file)
      awk -v a="$a" '$1 != a' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
      for k in $HOLT_ACCOUNT_KEYS; do holt_cfg_unset "$k.$a"; done
      [ "$(holt_cfg default_worker)" = "$a" ] && holt_cfg_unset default_worker
      echo "removed $a from the registry (its folder and login are untouched)" ;;
    *) holt_die "holt account add|login|set|unset|default|rm ACCOUNT" ;;
  esac
}

# holt account set ACCOUNT KEY VALUE: a role, or a limit just for this account.
account_set() {
  local a k v
  a=$(holt_norm_account "${1:?usage: holt account set ACCOUNT role|pause_5h|pause_7d|downgrade_5h|no_fable_7d|max_workers VALUE}")
  k=${2:?key}; v=${3:?value}
  [ -n "$(holt_account_line "$a")" ] || holt_die "$a is not in $(holt_accounts_file) (holt account add $a)"
  case " $HOLT_ACCOUNT_KEYS " in *" $k "*) ;; *) holt_die "account keys: $HOLT_ACCOUNT_KEYS" ;; esac
  cfg_check "$k" "$v"
  holt_cfg_set "$k.$a" "$v"
  echo "$a $k = $v"
}

# ---------- config ----------
# Defaults of the keys holt knows. Anything else may still be set; it is kept as written.
HOLT_CFG_KEYS="default_worker claude_permission_mode agy_mode wait_interval warn_amber warn_red downgrade_5h pause_5h pause_7d no_fable_7d max_workers autocommit_vendors notify_cmd"
cfg_default() {
  case $1 in
    claude_permission_mode | agy_mode) echo auto ;; wait_interval) echo 20 ;;
    warn_amber) echo 50 ;; warn_red) echo 80 ;; downgrade_5h) echo 75 ;; pause_5h) echo 90 ;;
    pause_7d) echo 95 ;; no_fable_7d) echo 80 ;; autocommit_vendors) echo codex ;; *) echo "" ;;
  esac
}

cfg_check() { # key value -> dies on a value holt can't use
  local k=${1%%.*} v=$2
  case $v in *"#"* | *"
"*) holt_die "a value can't contain # or a newline" ;; esac
  case $k in
    warn_amber | warn_red | downgrade_5h | pause_5h | pause_7d | no_fable_7d)
      case $v in '' | *[!0-9]*) holt_die "$k is a percentage (0-100)" ;; esac
      [ "$v" -le 100 ] || holt_die "$k is a percentage (0-100)" ;;
    wait_interval | max_workers)
      case $v in '' | *[!0-9]*) holt_die "$k is a whole number" ;; esac
      [ "$v" -ge 1 ] || holt_die "$k must be at least 1" ;;
    role) case $v in both | lead | worker | off) ;; *) holt_die "role: both, lead, worker or off" ;; esac ;;
    claude_permission_mode) case $v in auto | acceptEdits | dontAsk | bypassPermissions) ;; *) holt_die "claude_permission_mode: auto, acceptEdits, dontAsk or bypassPermissions" ;; esac ;;
    agy_mode) case $v in auto | accept-edits) ;; *) holt_die "agy_mode: auto or accept-edits" ;; esac ;;
    default_worker) [ -n "$(holt_account_line "$(holt_norm_account "$v")")" ] || holt_die "$v is not in $(holt_accounts_file)" ;;
  esac
  return 0
}

# Every known key with its value now (file, else default), as one JSON object.
cfg_json() {
  local k
  for k in $HOLT_CFG_KEYS; do printf '%s\t%s\n' "$k" "$(holt_cfg "$k" "$(cfg_default "$k")")"; done |
    jq -R -n '[inputs | split("\t") | {key: .[0], value: (.[1] // "" | if test("^[0-9]+$") then tonumber else . end)}] | from_entries'
}

cmd_config() {
  local sub=${1:-list}; [ $# -gt 0 ] && shift
  case $sub in
    list | --json)
      if [ "$sub" = --json ] || [ "${1:-}" = --json ]; then cfg_json; return; fi
      local k v
      for k in $HOLT_CFG_KEYS; do
        v=$(holt_cfg "$k"); if [ -n "$v" ]; then printf '%-24s %s\n' "$k" "$v"
        else v=$(cfg_default "$k"); printf '%-24s %s%s (default)%s\n' "$k" "$C_DIM" "${v:--}" "$C_0"; fi
      done
      holt_records "$(holt_config_file)" | awk -F= '{ k = $1; gsub(/[[:space:]]/, "", k) } k ~ /\./ { v = $0; sub(/^[^=]*=[[:space:]]*/, "", v); printf "%-24s %s\n", k, v }' ;;
    get) local k=${1:?usage: holt config get KEY}; holt_cfg "$k" "$(cfg_default "$k")"; echo ;;
    set) local k=${1:?usage: holt config set KEY VALUE}; [ $# -ge 2 ] || holt_die "usage: holt config set KEY VALUE"
      case $k in *[!A-Za-z0-9_.:-]*) holt_die "bad key '$k'" ;; esac
      cfg_check "$k" "$2"; holt_cfg_set "$k" "$2"; echo "$k = $2" ;;
    unset) local k=${1:?usage: holt config unset KEY} d; holt_cfg_unset "$k"; d=$(cfg_default "${k%%.*}")
      echo "$k: ${d:+default ($d)}${d:-not set}" ;;
    path) holt_config_file ;;
    *) holt_die "holt config [list|--json] | get KEY | set KEY VALUE | unset KEY | path" ;;
  esac
}

account_add() {
  local a="" m=local envs="" nologin=0 mset=0
  while [ $# -gt 0 ]; do
    case $1 in --on) m=$2; mset=1; shift ;; --env) envs="$envs $2"; shift ;; --no-login) nologin=1 ;; *) a=$(holt_norm_account "$1") ;; esac
    shift
  done
  [ -n "$a" ] || holt_die "usage: holt account add claude:b [--on MACHINE] [--env K=V]"
  case $a in *:main) ;; *:*[!a-z0-9_-]*) holt_die "account names: lower-case letters, digits, - and _" ;; esac
  mkdir -p "$HOLT_CONFIG_DIR"; touch "$(holt_accounts_file)"
  local cur; cur=$(holt_account_line "$a")
  if [ -n "$cur" ] && [ "$mset" = 1 ] && [ "$(holt_account_machine "$a")" != "$m" ]; then
    local f; f=$(holt_accounts_file)
    awk -v a="$a" -v m="$m" '$1 == a { $2 = m } { print }' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
    echo "  moved $a to $m"
  elif [ -n "$cur" ]; then echo "  $a is already registered"; else
    printf '%-14s %s%s\n' "$a" "$m" "$envs" >>"$(holt_accounts_file)"; echo "  registered $a on $m"
  fi
  if holt_machine_is_local "$m" && [ "$(holt_vendor "$a")" = claude ] && [ "$a" != claude:main ]; then
    claude_profile_setup "$(holt_acct_name "$a")"
  elif ! holt_machine_is_local "$m"; then
    echo "  on $m, the account must be signed in there once:  holt account login $a"
    return 0
  fi
  [ "$nologin" = 1 ] && return 0
  if [ -t 0 ]; then account_login "$a"; else echo "  sign it in:  holt account login $a"; fi
}

# The extra-profile layout from the original setup script: shared settings, skills and plugins;
# a shared sessions/ folder so /peers sees every account; its own login.
claude_profile_setup() {
  local p=$1 main="$HOME/.claude" d="$HOME/.claude-$1" f
  mkdir -p "$d"
  for f in $HOLT_SHARED; do
    [ -e "$main/$f" ] || continue
    if [ -L "$d/$f" ]; then :; elif [ -e "$d/$f" ]; then holt_note "$f: $d has its own copy (not shared)"; else ln -s "$main/$f" "$d/$f"; fi
  done
  if [ ! -L "$d/sessions" ]; then
    mkdir -p "$main/sessions"
    if [ -d "$d/sessions" ]; then
      for f in "$d/sessions"/* "$d/sessions"/.[!.]*; do [ -e "$f" ] && mv -n "$f" "$main/sessions/"; done
      rmdir "$d/sessions" 2>/dev/null
    fi
    if [ -e "$d/sessions" ]; then holt_note "could not move $d/sessions aside; /peers won't see claude:$p"
    else ln -s "$main/sessions" "$d/sessions"; fi
  fi
  echo "  profile $d ready (shares settings, skills, plugins and the /peers registry with ~/.claude)"
}

account_login() {
  local a; a=$(holt_norm_account "${1:?usage: holt account login ACCOUNT}")
  local m vendor pre="" e run
  m=$(holt_account_machine "$a"); vendor=$(holt_vendor "$a")
  while IFS= read -r e; do
    [ -n "$e" ] || continue
    case $e in -*) pre="$pre -u ${e#-}" ;; *) pre="$pre ${e%%=*}=$(printf '%s' "${e#*=}" | sed 's/^~/$HOME/')" ;; esac
  done < <(holt_account_env "$a")
  case $vendor in
    claude) run="claude auth login" ;;
    codex) run="codex login" ;;
    agy) run="agy login" ;;
    *) holt_die "unknown vendor $vendor" ;;
  esac
  echo "  signing in $a on $m. The browser opens: make sure it is signed in to the account you want for $a."
  if holt_machine_is_local "$m"; then
    eval "env$pre $run"
  else
    [ "$vendor" = claude ] && echo "  (no browser there? On the remote: CLAUDE_CONFIG_DIR=... claude setup-token gives a one-year token; see docs/machines.md)"
    holt_ssh_tty "$(holt_machine_host "$m")" "PATH=\$PATH:\$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin; env$pre $run"
  fi
}

# ---------- machines ----------
cmd_machines() {
  local m host
  printf '%s%-8s %-22s %-5s %-6s %-9s %-5s %-16s %s%s\n' "$C_DIM" MACHINE HOST SLOTS JOBS FREE-RAM LOAD POWER ROLES "$C_0"
  for m in $(holt_list_machines); do
    host=$(holt_machine_host "$m")
    local p
    if p=$(agent_call "$m" probe 2>/dev/null) && [ -n "$p" ]; then
      printf '%-8s %-22s %-5s %-6s %-9s %-5s %-16s %s\n' "$m" "$host" "$(holt_machine_field "$m" 3)" \
        "$(printf '%s' "$p" | jq -r .running_jobs)" "$(printf '%s' "$p" | jq -r '"\(.mem_free_mb / 1024 * 10 | floor / 10) GB"')" \
        "$(printf '%s' "$p" | jq -r .load)" "$(printf '%s' "$p" | jq -r '.power // "" | .[0:16]')" "$(holt_machine_field "$m" 4)"
    else
      printf '%-8s %-22s %s\n' "$m" "$host" "${C_RED}unreachable${C_0} (ssh $host; is holt-agent installed? holt machine install $m)"
    fi
  done
}

cmd_machine() {
  local sub=${1:-}; [ $# -gt 0 ] && shift
  case $sub in
    add)
      local name=${1:?usage: holt machine add NAME SSH_HOST [--slots N] [--roles a,b] [--tmux SESSION]} host=${2:?ssh host} slots=2 roles=worker tm=-
      shift 2
      while [ $# -gt 0 ]; do case $1 in --slots) slots=$2; shift ;; --roles) roles=$2; shift ;; --tmux) tm=$2; shift ;; esac; shift; done
      mkdir -p "$HOLT_CONFIG_DIR"; touch "$(holt_machines_file)"
      [ -n "$(holt_machine_line "$name")" ] && holt_die "$name is already in $(holt_machines_file)"
      printf '%-7s %-20s %-3s %-30s %s\n' "$name" "$host" "$slots" "$roles" "$tm" >>"$(holt_machines_file)"
      echo "  added $name ($host). Next: holt machine install $name" ;;
    install)
      local name=${1:?usage: holt machine install NAME} host
      host=$(holt_machine_host "$name"); [ "$host" != - ] || holt_die "$name is this machine: use holt install"
      echo "  copying holt to $name ($host):~/.local/share/holt"
      (cd "$HOLT_HOME" && tar czf - bin lib) | holt_ssh "$host" \
        'rm -rf ~/.local/share/holt.new && mkdir -p ~/.local/share/holt.new ~/.local/bin && tar xzf - -C ~/.local/share/holt.new && rm -rf ~/.local/share/holt && mv ~/.local/share/holt.new ~/.local/share/holt && ln -sf ~/.local/share/holt/bin/holt-agent ~/.local/bin/holt-agent && ln -sf ~/.local/share/holt/bin/holt ~/.local/bin/holt' ||
        holt_die "copy failed"
      agent_call "$name" version || holt_die "holt-agent does not run on $name (needs bash, git and jq there)"
      agent_call "$name" probe | jq -r '"  \(.host): \(.os), \(.mem_total_mb / 1024 | floor) GB RAM, claude \(.claude), codex \(.codex), agy \(.agy)"' ;;
    set)
      local name=${1:?usage: holt machine set NAME slots|roles|tmux|host VALUE} key=${2:?key} val=${3:?value} n f
      case $key in
        host) n=2 ;; slots) n=3; case $val in '' | *[!0-9]*) holt_die "slots is a whole number" ;; esac ;;
        roles) n=4; case $val in *[!A-Za-z0-9_,-]*) holt_die "roles: comma-separated words, no spaces" ;; esac ;;
        tmux) n=5 ;; *) holt_die "machine keys: host slots roles tmux" ;;
      esac
      case $val in *[[:space:]#]*) holt_die "no spaces or # in a machine field" ;; esac
      mkdir -p "$HOLT_CONFIG_DIR"; f=$(holt_machines_file); touch "$f"
      if [ -z "$(holt_machine_line "$name")" ]; then
        [ "$name" = local ] || holt_die "no machine '$name' (holt machine add)"
        printf '%-7s %-20s %-3s %-30s %s\n' local - 3 lead -  >>"$f"
      fi
      awk -v m="$name" -v n="$n" -v v="$val" '
        { s = $0; sub(/#.*/, "", s); split(s, w, " ") }
        w[1] == m && !done { for (i = 1; i <= 5; i++) if (w[i] == "") w[i] = (i == 3 ? 2 : "-")
                             w[n] = v; printf "%-7s %-20s %-3s %-30s %s\n", w[1], w[2], w[3], w[4], w[5]; done = 1; next }
        { print }' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
      echo "$name $key = $val" ;;
    rm | remove)
      local f; f=$(holt_machines_file); awk -v n="${1:?name}" '$1 != n' "$f" >"$f.tmp" && mv "$f.tmp" "$f"; echo "removed $1" ;;
    *) holt_die "holt machine add|install|set|rm" ;;
  esac
}

# ---------- usage ----------
cmd_usage() {
  local json=0 refresh=0 a list=()
  while [ $# -gt 0 ]; do case $1 in --json) json=1 ;; --refresh) refresh=1 ;; *) list+=("$(holt_norm_account "$1")") ;; esac; shift; done
  [ ${#list[@]} -gt 0 ] || while read -r a; do list+=("$a"); done < <(holt_list_accounts)
  local maxage=300; [ "$refresh" = 1 ] && maxage=0
  if [ "$json" = 1 ]; then for a in ${list[@]+"${list[@]}"}; do usage_json "$a" "$maxage"; done; return; fi
  printf '%s%-14s %-8s %-6s %-6s %-14s %s%s\n' "$C_DIM" ACCOUNT MACHINE 5H 7D "5H RESETS" SOURCE "$C_0"
  for a in ${list[@]+"${list[@]}"}; do
    local u; u=$(usage_json "$a" "$maxage")
    printf '%-14s %-8s %s  %s  %-14s %s\n' "$a" "$(holt_account_machine "$a")" \
      "$(pct_color "$(printf '%s' "$u" | jq -r '.five_hour // empty')")" "$(pct_color "$(printf '%s' "$u" | jq -r '.seven_day // empty')")" \
      "$(printf '%s' "$u" | jq -r 'if .five_reset_passed then "reset" elif .five_resets_epoch then (.five_resets_epoch | localtime | strftime("%a %H:%M")) else "-" end')" \
      "${C_DIM}$(printf '%s' "$u" | jq -r '.source + (if .age_s then " (" + ((.age_s / 60) | floor | tostring) + "m old)" else "" end)')${C_0}"
  done
  echo "${C_DIM}Usage is read from each CLI's own files after it runs; an account idle for hours shows old numbers.${C_0}"
}

# ---------- route ----------
cmd_route() {
  local f="$HOLT_HOME/lib/holt/routing.tsv"
  if [ -n "${1:-}" ]; then
    local r; r=$(route_line "$1"); [ -n "$r" ] || holt_die "no route '$1' (holt route lists them)"; echo "$r"; return
  fi
  printf '%s%-12s %-7s %-18s %-7s %s%s\n' "$C_DIM" KIND VENDOR MODEL EFFORT WHY "$C_0"
  awk -F'\t' '!/^#/ && NF { printf "%-12s %-7s %-18s %-7s %s\n", $1, $2, $3, $4, $5 }' "$f"
}

# ---------- doctor ----------
cmd_doctor() {
  local worst=0
  ok() { printf '  %sOK%s   %s\n' "$C_GRN" "$C_0" "$*"; }
  wn() { printf '  %sWARN%s %s\n' "$C_YLW" "$C_0" "$*"; [ $worst -lt 1 ] && worst=1; }
  bad() { printf '  %sFAIL%s %s\n' "$C_RED" "$C_0" "$*"; worst=2; }
  echo "${C_B}Tools${C_0}"
  local t
  for t in git jq; do command -v $t >/dev/null && ok "$t" || bad "$t missing ($(holt_pkg_hint $t))"; done
  git --version >/dev/null 2>&1 || bad "git does not run (macOS: xcode-select --install)"
  for t in claude codex agy tmux; do command -v $t >/dev/null && ok "$t $($t --version 2>/dev/null | head -1 | awk '{print $NF}')" || wn "$t not installed (only needed for that vendor)"; done
  command -v holt >/dev/null && ok "holt on PATH" || wn "holt not on PATH (holt install)"
  [ -n "${ANTHROPIC_API_KEY:-}${ANTHROPIC_AUTH_TOKEN:-}${CLAUDE_CODE_OAUTH_TOKEN:-}" ] &&
    wn "ANTHROPIC_API_KEY / ANTHROPIC_AUTH_TOKEN / CLAUDE_CODE_OAUTH_TOKEN is set in this shell: it overrides every profile's own login" ||
    ok "no Anthropic key or token overriding the profiles"
  [ -n "${ANTHROPIC_BASE_URL:-}" ] && wn "ANTHROPIC_BASE_URL is set: Claude traffic goes to $ANTHROPIC_BASE_URL"

  echo; echo "${C_B}Config${C_0} ($HOLT_CONFIG_DIR)"
  [ -r "$(holt_accounts_file)" ] && ok "accounts: $(holt_list_accounts | tr '\n' ' ')" || bad "no accounts file (holt init)"
  [ -r "$(holt_machines_file)" ] && ok "machines: $(holt_list_machines | tr '\n' ' ')" || wn "no machines file (holt init)"

  echo; echo "${C_B}Machines${C_0}"
  local m
  for m in $(holt_list_machines); do
    local p; if p=$(agent_call "$m" probe 2>/dev/null) && [ -n "$p" ]; then
      ok "$m: $(printf '%s' "$p" | jq -r '"\(.os), \(.mem_free_mb) MB free, load \(.load), \(.running_jobs) job(s), holt \(.holt)"')"
      [ "$(printf '%s' "$p" | jq -r .holt)" = "$HOLT_VERSION" ] || wn "$m runs holt-agent $(printf '%s' "$p" | jq -r .holt), here $HOLT_VERSION: holt machine install $m"
      case $(printf '%s' "$p" | jq -r .power) in *"Battery Power"*) wn "$m is on battery power: $(printf '%s' "$p" | jq -r .power)" ;; esac
    else bad "$m: unreachable (ssh $(holt_machine_host "$m"); holt machine install $m)"; fi
  done

  echo; echo "${C_B}Accounts${C_0}"
  local a line
  local states=""
  for m in $( (holt_list_accounts | while read -r a; do holt_account_machine "$a"; done) | sort -u); do
    states="$states
$(agent_call "$m" accounts 2>/dev/null | jq -c --arg m "$m" '. + {machine:$m}')"
  done
  for a in $(holt_list_accounts); do
    m=$(holt_account_machine "$a")
    local key=$a; [ "$(holt_vendor "$a")" = agy ] && key="agy:(this machine)"
    line=$(printf '%s\n' "$states" | jq -c --arg a "$key" --arg m "$m" 'select(.account == $a and .machine == $m)' 2>/dev/null | head -1)
    case $(printf '%s' "$line" | jq -r '.signed_in | values' 2>/dev/null) in
      true) ok "$a @ $m signed in$(printf '%s' "$line" | jq -r 'if .ends then ", ends " + (.ends | tostring | .[0:10]) else "" end')" ;;
      false) bad "$a @ $m not signed in (holt account login $a)" ;;
      *) wn "$a @ $m: no such profile on $m (holt account add $a --on $m)" ;;
    esac
  done
  if command -v jq >/dev/null; then
    local dup; dup=$(printf '%s\n' "$states" | jq -r 'select(.email != null and .signed_in) | (.account | split(":")[0]) + " " + .email' 2>/dev/null | sort | uniq -d)
    [ -n "$dup" ] && wn "the same login in two profiles shares one quota: $dup"
  fi

  echo; echo "${C_B}Claude Code plugin${C_0}"
  if command -v claude >/dev/null; then
    holt_claude_main plugin list 2>/dev/null | grep 'holt@holt' >/dev/null && ok "holt plugin installed" || wn "holt plugin not installed (holt install)"
    local sl; sl=$(jq -r '.statusLine.command // empty' "$HOME/.claude/settings.json" 2>/dev/null)
    case $sl in
      *"holt statusline") ok "status line is holt statusline (keeps every account's usage current)" ;;
      *) wn "status line is '${sl:-none}': usage of accounts without workers may be stale (holt install --statusline)" ;;
    esac
  fi
  if holt_is_omarchy; then
    echo; echo "${C_B}Omarchy${C_0}"
    case $(command -v claude 2>/dev/null) in
      */omarchy/agent-accounts/*) ok "Omarchy's account wrapper in front of claude: holt pins claude:main to ~/.claude" ;;
    esac
    local pd="$HOME/.config/omarchy/plugins/$OMARCHY_PLUGIN_ID"
    if [ ! -e "$pd" ]; then wn "bar widget not installed (holt install)"
    elif [ -L "$pd" ]; then wn "bar widget is a link, which Omarchy never reloads (holt install copies it)"
    elif diff -rq "$HOLT_HOME/linux/omarchy/$OMARCHY_PLUGIN_ID" "$pd" >/dev/null 2>&1; then ok "bar widget $OMARCHY_PLUGIN_ID matches this holt"
    else wn "bar widget $OMARCHY_PLUGIN_ID differs from this holt (holt install updates it)"; fi
    command -v notify-send >/dev/null || command -v omarchy-notification-send >/dev/null || wn "no notify-send: holt wait --notify stays silent"
  fi

  if ROOT=$(holt_main_root . 2>/dev/null); then
    holt_need_repo
    echo; echo "${C_B}This repo${C_0} ($RNAME, board $BOARD)"
    local x n=0
    for x in $(all_tasks); do
      local st; st=$(sync_task "$(task_file "$x")")
      case $st in lost) bad "$x: its job is lost (machine rebooted?): holt logs $x, then re-spawn" ;; failed) wn "$x failed: holt logs $x" ;; esac
      n=$((n + 1))
    done
    ok "$n task(s) on the board"
    for x in .holt/hooks/setup .holt/hooks/cleanup; do [ -x "$ROOT/$x" ] && ok "hook $x"; done
    [ -x "$HOLT_CONFIG_DIR/repos/$RNAME/setup" ] && ok "personal setup hook $HOLT_CONFIG_DIR/repos/$RNAME/setup"
  fi
  echo
  case $worst in 0) echo "All OK." ;; 1) echo "Works, with warnings." ;; 2) echo "Something is broken: see FAIL." ;; esac
  return $worst
}

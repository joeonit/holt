# holt lead side: talking to holt-agent on each machine, the task board, syncing job state.
# Sourced by bin/holt after core.sh.

# ---------- reaching a machine ----------
holt_ssh_opts() {
  mkdir -p "$HOLT_STATE_DIR"
  printf '%s\n' -o BatchMode=yes -o ConnectTimeout=8 -o ServerAliveInterval=20 \
    -o ControlMaster=auto -o "ControlPath=$HOLT_STATE_DIR/ssh-%C" -o ControlPersist=10m
}

holt_ssh() { # host command-string   (stdin passes through)
  local host=$1; shift
  if [ -n "${HOLT_SSH:-}" ]; then $HOLT_SSH "$host" "$@"; return; fi
  local opts=() o
  while IFS= read -r o; do opts+=("$o"); done < <(holt_ssh_opts)
  ssh "${opts[@]}" "$host" "$@"
}

holt_ssh_tty() { # host command-string, interactive
  local host=$1; shift
  if [ -n "${HOLT_SSH:-}" ]; then $HOLT_SSH "$host" "$@"; return; fi
  local opts=() o
  while IFS= read -r o; do [ "$o" = BatchMode=yes ] && o=BatchMode=no; opts+=("$o"); done < <(holt_ssh_opts)
  ssh -t "${opts[@]}" "$host" "$@"
}

# agent_call machine verb args...  -> holt-agent on that machine
agent_call() {
  local m=$1; shift
  if holt_machine_is_local "$m"; then
    "$HOLT_HOME/bin/holt-agent" "$@"
  else
    local host; host=$(holt_machine_host "$m")
    [ -n "$host" ] && [ "$host" != - ] || holt_die "machine '$m' is not in $(holt_machines_file)"
    holt_ssh "$host" "PATH=\$PATH:\$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin; export PATH; holt-agent $(holt_qargs "$@")"
  fi
}

# A git URL for a path on a machine (tests use plain paths through HOLT_FAKE_REMOTES=1).
holt_git_url() {
  if [ "${HOLT_FAKE_REMOTES:-}" = 1 ]; then printf '%s' "$2"; else printf '%s:%s' "$(holt_machine_host "$1")" "$2"; fi
}
holt_git_ssh_env() {
  [ -n "${HOLT_SSH:-}" ] && return 0
  local o s="ssh"
  while IFS= read -r o; do s="$s $(printf '%q' "$o")"; done < <(holt_ssh_opts)
  export GIT_SSH_COMMAND="$s"
}

# ---------- the repo and its board ----------
holt_need_repo() {
  ROOT=$(holt_main_root .) || holt_die "not inside a git repository"
  COMMON=$(holt_common_dir "$ROOT")
  BOARD="$COMMON/holt/tasks"
  SLUG=$(holt_repo_slug "$ROOT")
  RNAME=$(holt_repo_name "$ROOT")
  mkdir -p "$BOARD"
}

task_file() { # id -> path (accepts "1", "t1", "t01")
  local id=$1
  case $id in [0-9]*) id="t$id" ;; esac
  case $id in t[0-9]) id="t0${id#t}" ;; esac
  printf '%s/%s.md' "$BOARD" "$id"
}
need_task() {
  TF=$(task_file "$1")
  [ -f "$TF" ] || holt_die "no task '$1' in this repo (holt task list)"
  TID=$(fm_get "$TF" id)
}

next_task_id() {
  local n=0 f i
  for f in "$BOARD"/t*.md; do
    [ -e "$f" ] || continue
    i=$(basename "$f" .md); i=${i#t}; i=$((10#$i))
    [ "$i" -gt "$n" ] && n=$i
  done
  printf 't%02d' $((n + 1))
}

all_tasks() { local f; for f in "$BOARD"/t*.md; do [ -e "$f" ] && basename "$f" .md; done; }

slugify() { printf '%s' "$1" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9\n' '-' | sed -e 's/--*/-/g' -e 's/^-//' -e 's/-$//' | cut -c1-30 | sed 's/-$//'; }

is_active() { case $1 in working) return 0 ;; *) return 1 ;; esac; }
is_open_job() { case $1 in working | review | input-required | failed | limited | canceled | lost) return 0 ;; *) return 1 ;; esac; }

# Job state (holt-agent) -> board status.
board_status() {
  case $1 in
    completed) echo review ;;
    working | input-required | failed | limited | canceled | lost) echo "$1" ;;
    *) echo "$1" ;;
  esac
}

# Bring one task's board entry up to date with its job. Prints the new status.
SYNC_CHANGED=0
sync_task() {
  local tf=$1 job m cur js st new head
  SYNC_CHANGED=0
  job=$(fm_get "$tf" job); m=$(fm_get "$tf" machine); cur=$(fm_get "$tf" status)
  if [ -z "$job" ] || ! is_open_job "$cur"; then echo "$cur"; return 0; fi
  js=$(agent_call "$m" status "$job" 2>/dev/null) || { echo "$cur"; return 1; }
  st=$(printf '%s' "$js" | jq -r .state)
  new=$(board_status "$st")
  head=$(printf '%s' "$js" | jq -r .head)
  [ -n "$head" ] && fm_set "$tf" result_head "$head"
  fm_set "$tf" result_dirty "$(printf '%s' "$js" | jq -r .dirty)"
  fm_set "$tf" result_commits "$(printf '%s' "$js" | jq -r .ahead)"
  fm_set "$tf" cost "$(printf '%s' "$js" | jq -r .cost)"
  if [ "$new" != "$cur" ]; then
    SYNC_CHANGED=1
    fm_set "$tf" status "$new"
    fm_set "$tf" updated "$(holt_now)"
    if [ "$new" != working ]; then
      local first
      first=$(agent_call "$m" result "$job" 2>/dev/null | report_summary)
      fm_set "$tf" result_summary "$first"
      holt_machine_is_local "$m" || fetch_branch "$tf" >/dev/null 2>&1
    fi
    fm_log "$tf" "$(fm_get "$tf" account)" "$new${head:+ @ $head}"
  fi
  echo "$new"
}

fetch_branch() { # tf : bring a remote worker's branch into the lead's repo
  local tf=$1 m br mirror
  m=$(fm_get "$tf" machine); br=$(fm_get "$tf" branch); mirror=$(fm_get "$tf" mirror)
  holt_machine_is_local "$m" && return 0
  [ -n "$mirror" ] || return 1
  holt_git_ssh_env
  git -C "$ROOT" fetch -q "$(holt_git_url "$m" "$mirror")" "+refs/heads/$br:refs/heads/$br"
}

# ---------- usage, cached ----------
# A usage window whose reset time has passed is empty again, whatever the cached number says.
usage_fresh() {
  jq -c --argjson now "$(holt_epoch)" '
    def ts: if . == null then null elif type == "number" then (if . > 100000000000 then . / 1000 else . end)
            else (tostring | sub("\\.[0-9]+"; "") | sub("(\\+00:00|Z)$"; "Z") | (fromdateiso8601? // null)) end;
    (.five_resets | ts) as $f | (.seven_resets | ts) as $s
    | .five_resets_epoch = $f | .seven_resets_epoch = $s
    | if $f != null and $f < $now and .five_hour != null then .five_hour = 0 | .five_reset_passed = true else . end
    | if $s != null and $s < $now and .seven_day != null then .seven_day = 0 | .seven_reset_passed = true else . end'
}

usage_json() { # account [max-age-seconds] -> JSON line
  usage_json_raw "$@" | usage_fresh
}
usage_json_raw() {
  local acct=$1 maxage=${2:-300} f m envs=() e
  f="$HOLT_STATE_DIR/usage/$(printf '%s' "$acct" | tr ':' '_').json"
  m=$(holt_account_machine "$acct")
  # The cache stands unless the account has live numbers on this machine (status line) written in
  # the same second as the cache or later. Not `-nt`: bash 3.2 compares whole seconds there, so an
  # update in the cache's own second would be missed.
  local lf; lf=$(holt_live_file "$acct")
  if [ -r "$f" ] && [ $(($(holt_epoch) - $(holt_mtime "$f"))) -lt "$maxage" ] &&
    ! { holt_machine_is_local "$m" && [ -r "$lf" ] && [ "$(holt_mtime "$lf")" -ge "$(holt_mtime "$f")" ]; }; then cat "$f"; return; fi
  while IFS= read -r e; do [ -n "$e" ] && envs+=(--env "$e"); done < <(holt_account_env "$acct")
  mkdir -p "$HOLT_STATE_DIR/usage"
  # A temp file per process: several holt runs at once (the Omarchy bar starts one per monitor)
  # shared one, and one run's mv took it from under the others, which then said "unreachable".
  local tmp="$f.tmp.$$"
  if agent_call "$m" usage "$acct" ${envs[@]+"${envs[@]}"} >"$tmp" 2>/dev/null && [ -s "$tmp" ]; then
    mv "$tmp" "$f"; cat "$f"
  else
    rm -f "$tmp"
    # Better the last reading than none.
    if [ -s "$f" ]; then cat "$f"; return; fi
    jq -cn --arg a "$acct" --arg m "$m" '{account:$a, five_hour:null, seven_day:null, source:("unreachable: " + $m)}'
  fi
}

pct_color() { # number -> coloured "NN%"
  local v=$1
  case $v in "" | null) printf '%s' "${C_DIM}   ?${C_0}"; return ;; esac   # as wide as "%3d%%"
  v=${v%.*}
  if [ "$v" -ge "$(holt_cfg warn_red 80)" ]; then printf '%s%3d%%%s' "$C_RED" "$v" "$C_0"
  elif [ "$v" -ge "$(holt_cfg warn_amber 50)" ]; then printf '%s%3d%%%s' "$C_YLW" "$v" "$C_0"
  else printf '%3d%%' "$v"; fi
}

# One line from a worker report for boards and notifications: the keyword plus the question, or
# the done-test result, or the first line of text.
report_summary() {
  awk 'NF { n++
         if (n == 1) { head = $0; next }
         if (q == "" && /^Question for the lead:/) q = $0
         if (t == "" && /^Done-test:/) t = $0
         if (n == 2) second = $0 }
       END { kw = head; if (sub(/^REPORT [^:]*: */, "", kw) == 0) kw = ""
             line = (q != "") ? q : ((t != "") ? t : second)
             if (kw != "" && line != "") print kw " · " line
             else if (head != "" && line != "" && kw == "") print head " · " line
             else print head }' | cut -c1-200
}

# ---------- routing ----------
route_line() { # kind -> "vendor model effort"
  awk -F'\t' -v k="$1" '$1 == k { print $2, $3, $4; exit }' "$HOLT_HOME/lib/holt/routing.tsv"
}

# ---------- notifications ----------
holt_notify() {
  local msg=$1
  if command -v omarchy-notification-send >/dev/null; then
    # Omarchy: its own notifier (theme, glyph), and the bar widget refreshes now, not at its next poll.
    omarchy-notification-send --app-name holt -g $'\xf3\xb0\x9b\xa1' holt "$msg" >/dev/null 2>&1
    omarchy-shell holt.bar refresh >/dev/null 2>&1 &
  elif [ "$(uname -s)" = Darwin ] && command -v osascript >/dev/null; then
    osascript -e "display notification \"$(printf '%s' "$msg" | tr '"' "'")\" with title \"holt\"" >/dev/null 2>&1
  elif command -v notify-send >/dev/null; then
    notify-send -a holt holt "$msg" >/dev/null 2>&1
  fi
  [ -n "$(holt_cfg notify_cmd)" ] && HOLT_MESSAGE=$msg sh -c "$(holt_cfg notify_cmd)" >/dev/null 2>&1
  return 0
}

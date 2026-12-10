# holt task commands: the board, spawning workers, waiting, reviewing, merging, cleaning.

# ---------- holt task ----------
cmd_task() {
  local sub=${1:-list}; [ $# -gt 0 ] && shift
  holt_need_repo
  case $sub in
    new | add) task_new "$@" ;;
    list | ls) cmd_status "$@" ;;
    show) need_task "${1:?task id}"; sync_task "$TF" >/dev/null; cat "$TF" ;;
    brief) need_task "${1:?task id}"; shift
      if [ "${1:-}" = --file ] || [ "${1:-}" = --brief-file ]; then set_brief "$TF" "$2"; echo "brief of $TID replaced"
      else fm_body_section "$TF" Brief; fi ;;
    set) need_task "${1:?task id}"; fm_set "$TF" "${2:?key}" "${3-}"; fm_set "$TF" updated "$(holt_now)"; echo "$TID $2 = ${3-}" ;;
    drop) need_task "${1:?task id}"
      is_active "$(fm_get "$TF" status)" && holt_die "$TID is working: holt cancel $TID first"
      fm_set "$TF" status dropped; fm_log "$TF" lead dropped; echo "$TID dropped (holt clean $TID removes its worktree)" ;;
    path) echo "$BOARD" ;;
    *) holt_die "holt task: new | list | show | brief | set | drop | path" ;;
  esac
}

set_brief() { # tf file|-
  local tf=$1 src=$2 tmp body
  if [ "$src" = - ]; then body=$(cat); else body=$(cat "$src") || holt_die "cannot read $src"; fi
  tmp=$(mktemp "$tf.XXXXXX")
  awk -v b="$body" '
    /^## Brief$/ { print; print ""; print b; print ""; skip = 1; next }
    skip && /^## / { skip = 0 }
    !skip { print }
  ' "$tf" >"$tmp" && mv "$tmp" "$tf"
}

task_new() {
  local title="" brief="" brieffile="" owns="" test="" kind=implement deps="" acct="" model="" effort="" id=""
  while [ $# -gt 0 ]; do
    case $1 in
      --brief) brief=$2; shift ;; --brief-file) brieffile=$2; shift ;;
      --owns) owns=$2; shift ;; --test) test=$2; shift ;; --kind) kind=$2; shift ;;
      --depends) deps=$2; shift ;; --as) acct=$(holt_norm_account "$2"); shift ;;
      --model) model=$2; shift ;; --effort) effort=$2; shift ;; --id) id=$2; shift ;;
      -*) holt_die "task new: unknown option $1" ;;
      *) title="${title:+$title }$1" ;;
    esac
    shift
  done
  [ -n "$title" ] || holt_die 'usage: holt task new "Title" --brief-file F|- [--owns GLOBS] [--test CMD] [--kind K] [--as ACCOUNT]'
  if [ -n "$brieffile" ]; then
    if [ "$brieffile" = - ]; then brief=$(cat); else brief=$(cat "$brieffile") || holt_die "cannot read $brieffile"; fi
  fi
  [ -n "$id" ] || id=$(next_task_id)
  local tf; tf=$(task_file "$id")
  [ -e "$tf" ] && holt_die "task $id exists"
  cat >"$tf" <<EOF
---
id: $id
title: $title
status: open
kind: $kind
account: $acct
machine:
model: $model
effort: $effort
owns: $owns
test: $test
depends: $deps
repo: $ROOT
lead_branch:
base:
branch: holt/$id-$(slugify "$title")
worktree:
mirror:
job:
created: $(holt_now)
updated: $(holt_now)
result_head:
result_commits:
result_dirty:
result_test:
result_summary:
cost:
---
## Brief

${brief:-(no brief yet: holt task brief $id --file FILE)}

## Log

EOF
  fm_log "$tf" lead "created"
  holt_remember_repo "$ROOT"
  echo "$id"
}

# ---------- holt spawn ----------
render_prompt() { # tf [vendor] -> worker prompt on stdout
  local tf=$1 vendor=${2:-claude} tpl commit_rule done_rule
  tpl=$(cat "$HOLT_HOME/lib/holt/prompts/worker.md")
  if driver_self_commits "$vendor"; then
    commit_rule='Commit your work on this branch in small steps with clear messages. Leave nothing uncommitted
  at the end: the lead merges commits, not files. Never `git push`, never switch branches,
  never `git stash pop`.'
    done_rule='everything committed'
  else
    commit_rule="Do NOT run git add or git commit: your sandbox can't write git metadata. When your turn
  ends, holt commits every change in this worktree for you, so leave only files that belong to the
  task (delete scratch files). Never switch branches."
    done_rule='holt commits it for you'
  fi
  tpl=${tpl//@COMMIT_RULE@/$commit_rule}
  tpl=${tpl//@DONE_RULE@/$done_rule}
  tpl=${tpl//@TASK@/$(fm_get "$tf" id)}
  tpl=${tpl//@TITLE@/$(fm_get "$tf" title)}
  tpl=${tpl//@REPO@/$RNAME}
  tpl=${tpl//@BRANCH@/$(fm_get "$tf" branch)}
  tpl=${tpl//@LEAD_BRANCH@/$(fm_get "$tf" lead_branch)}
  local owns; owns=$(fm_get "$tf" owns)
  tpl=${tpl//@OWNS@/${owns:-not limited (keep to what the task needs)}}
  tpl=${tpl//@TEST@/$(fm_get "$tf" test)}
  tpl=${tpl//@ACCOUNT@/$(fm_get "$tf" account)}
  printf '%s\n\n# Brief\n\n%s\n' "$tpl" "$(fm_body_section "$tf" Brief)"
}

cmd_spawn() {
  holt_need_repo
  local t="" acct="" m="" model="" effort="" kind="" force=0 nodown=0
  while [ $# -gt 0 ]; do
    case $1 in
      --as) acct=$(holt_norm_account "$2"); shift ;; --on) m=$2; shift ;;
      --model) model=$2; shift ;; --effort) effort=$2; shift ;; --kind) kind=$2; shift ;;
      --force) force=1 ;; --no-downgrade) nodown=1 ;;
      -*) holt_die "spawn: unknown option $1" ;;
      *) t=$1 ;;
    esac
    shift
  done
  [ -n "$t" ] || holt_die "usage: holt spawn TASK --as ACCOUNT [--on MACHINE] [--model M] [--effort E]"
  need_task "$t"
  local cur; cur=$(fm_get "$TF" status)
  case $cur in working) holt_die "$TID is already working (holt wait $TID)" ;; merged) holt_die "$TID is merged" ;; esac
  [ -n "$(fm_body_section "$TF" Brief | grep -v '^(no brief yet' | awk 'NF')" ] || holt_die "$TID has no brief: holt task brief $TID --file FILE"

  # Who and where.
  [ -n "$acct" ] || acct=$(fm_get "$TF" account)
  [ -n "$acct" ] || acct=$(holt_cfg default_worker)
  [ -n "$acct" ] || holt_die "which account? holt spawn $TID --as claude:b   (holt accounts lists them)"
  [ -n "$(holt_account_line "$acct")" ] || holt_warn "$acct is not in $(holt_accounts_file); assuming it lives on this machine"
  local vendor; vendor=$(holt_vendor "$acct")
  [ -n "$m" ] || m=$(holt_account_machine "$acct")
  if ! holt_machine_is_local "$m"; then [ -n "$(holt_machine_line "$m")" ] || holt_die "unknown machine '$m' (holt machines)"; fi

  # Model and effort: flags, then the task, then the routing table for its kind.
  [ -n "$kind" ] || kind=$(fm_get "$TF" kind)
  [ -n "$model" ] || model=$(fm_get "$TF" model)
  [ -n "$effort" ] || effort=$(fm_get "$TF" effort)
  local r rv rm re
  r=$(route_line "${kind:-implement}"); rv=${r%% *}; rm=$(echo "$r" | awk '{print $2}'); re=$(echo "$r" | awk '{print $3}')
  if [ -z "$model" ] && [ "$rv" = "$vendor" ] && [ "$rm" != - ]; then model=$rm; fi
  [ -n "$effort" ] || effort=${re:-medium}

  # Role: the lead's own account and accounts turned off take no worker tasks.
  case $(holt_account_role "$acct") in
    lead) [ "$force" = 1 ] || holt_die "$acct is the lead (orchestrator) account: it doesn't take worker tasks. Pick a worker account, or --force (holt account set $acct role both)" ;;
    off) [ "$force" = 1 ] || holt_die "$acct is turned off (role off): holt account set $acct role worker, or --force" ;;
  esac

  # Limits (per account, else global): never switch accounts; refuse, downgrade or warn.
  local u five week p5 p7 d5 nf maxw
  p5=$(holt_acct_cfg "$acct" pause_5h 90); p7=$(holt_acct_cfg "$acct" pause_7d 95)
  d5=$(holt_acct_cfg "$acct" downgrade_5h 75); nf=$(holt_acct_cfg "$acct" no_fable_7d 80)
  u=$(usage_json "$acct" 300); five=$(printf '%s' "$u" | jq -r '.five_hour // empty' | cut -d. -f1); week=$(printf '%s' "$u" | jq -r '.seven_day // empty' | cut -d. -f1)
  if [ -n "$five" ] || [ -n "$week" ]; then
    echo "  $acct usage: 5h ${five:-?}% · 7d ${week:-?}%"
    if { [ -n "$five" ] && [ "$five" -ge "$p5" ]; } || { [ -n "$week" ] && [ "$week" -ge "$p7" ]; }; then
      [ "$force" = 1 ] || holt_die "$acct is at its limit (pauses at 5h $p5% / 7d $p7%); pick another account (your choice) or --force"
    fi
    if [ "$nodown" = 0 ] && [ "$vendor" = claude ]; then
      if [ -n "$five" ] && [ "$five" -ge "$d5" ]; then
        case $model in opus | fable | claude-opus* | claude-fable*) holt_note "5h ≥ $d5%: $model -> sonnet (--no-downgrade keeps it)"; model=sonnet ;; esac
        case $effort in high | xhigh | max) effort=medium ;; esac
      fi
      if [ -n "$week" ] && [ "$week" -ge "$nf" ]; then
        case $model in fable | claude-fable*) holt_note "7d ≥ $nf%: no Fable; using opus"; model=opus ;; esac
      fi
    fi
  fi
  # How many workers this account may run at once (boards of every repo holt knows).
  maxw=$(holt_acct_cfg "$acct" max_workers "")
  if [ -n "$maxw" ] && [ "$force" = 0 ]; then
    local nw; nw=$(dash_tasks | jq -s --arg a "$acct" --arg id "$TID" --arg root "$ROOT" \
      '[.[] | select(.account == $a and .status == "working" and (.id != $id or .root != $root))] | length' 2>/dev/null)
    [ "${nw:-0}" -lt "$maxw" ] || holt_die "$acct already runs $nw of its $maxw workers (holt account set $acct max_workers N, or --force)"
  fi
  [ "$effort" = max ] && [ "$force" = 0 ] && holt_die "max effort costs about twice as much for little gain; pass --force if you mean it"

  # Machine capacity.
  local slots busy=0 x
  slots=$(holt_machine_field "$m" 3); case $slots in '' | - | *[!0-9]*) slots=3 ;; esac
  for x in $(all_tasks); do
    [ "$(fm_get "$(task_file "$x")" machine)" = "$m" ] && is_active "$(fm_get "$(task_file "$x")" status)" && busy=$((busy + 1))
  done
  # The machine's own count includes workers from other repos.
  local onm; onm=$(agent_call "$m" probe 2>/dev/null | jq -r '.running_jobs // empty' 2>/dev/null)
  case $onm in '' | *[!0-9]*) ;; *) [ "$onm" -gt "$busy" ] && busy=$onm ;; esac
  if [ "$busy" -ge "$slots" ] && [ "$force" = 0 ]; then holt_die "$m already runs $busy of $slots workers (--force, or wait)"; fi

  # Dependencies.
  local dep
  for dep in $(fm_get "$TF" depends | tr ',' ' '); do
    [ -f "$(task_file "$dep")" ] || continue
    [ "$(fm_get "$(task_file "$dep")" status)" = merged ] || [ "$force" = 1 ] || holt_die "$TID depends on $dep, which is not merged yet (--force to start anyway)"
  done

  # Base: the lead's branch as it is now. Only committed work reaches the worker.
  local lead_branch base_sha
  lead_branch=$(git -C "$ROOT" branch --show-current)
  base_sha=$(git -C "$ROOT" rev-parse HEAD)
  if ! git -C "$ROOT" diff --quiet HEAD 2>/dev/null; then holt_note "the lead's checkout has uncommitted changes: the worker starts from the last commit ($(git -C "$ROOT" rev-parse --short HEAD))"; fi
  fm_set "$TF" lead_branch "${lead_branch:-HEAD}"
  fm_set "$TF" base "$base_sha"
  fm_set "$TF" account "$acct"; fm_set "$TF" machine "$m"; fm_set "$TF" model "$model"; fm_set "$TF" effort "$effort"

  local job="$SLUG-$TID" br wt repo_arg base_arg mirror=""
  br=$(fm_get "$TF" branch)
  if holt_machine_is_local "$m"; then
    repo_arg=$ROOT; base_arg=$base_sha; wt="$HOLT_WORKTREE_ROOT/$SLUG/$TID"
  else
    echo "  sending $RNAME to $m ..."
    mirror=$(agent_call "$m" ensure-repo "$SLUG") || holt_die "cannot reach $m (holt machines)"
    holt_git_ssh_env
    git -C "$ROOT" push -q --force "$(holt_git_url "$m" "$mirror")" "$base_sha:refs/heads/holt-base/$TID" ||
      holt_die "git push to $m failed"
    if git -C "$ROOT" show-ref --verify --quiet "refs/heads/$br"; then
      git -C "$ROOT" push -q --force "$(holt_git_url "$m" "$mirror")" "refs/heads/$br:refs/heads/$br" 2>/dev/null
    fi
    repo_arg=$mirror; base_arg="holt-base/$TID"; wt="~/.worktrees/$SLUG/$TID"
  fi
  fm_set "$TF" mirror "$mirror"

  local args=(start --job "$job" --vendor "$vendor" --account "$acct" --repo "$repo_arg" --base "$base_arg"
    --branch "$br" --worktree "$wt" --repo-name "$RNAME" --task "$TID" --title "$(fm_get "$TF" title)")
  [ -n "$model" ] && args+=(--model "$model")
  [ -n "$effort" ] && args+=(--effort "$effort")
  local e tm
  while IFS= read -r e; do [ -n "$e" ] && args+=(--env "$e"); done < <(holt_account_env "$acct")
  tm=$(holt_machine_field "$m" 5); [ "$tm" != - ] && args+=(--tmux "$tm")

  render_prompt "$TF" "$vendor" | agent_call "$m" "${args[@]}" >/dev/null || holt_die "starting the worker on $m failed"
  holt_remember_repo "$ROOT"
  local st; st=$(agent_call "$m" status "$job" | jq -r .worktree)
  fm_set "$TF" job "$job"; fm_set "$TF" worktree "$st"; fm_set "$TF" status working; fm_set "$TF" updated "$(holt_now)"
  fm_set "$TF" result_test ""; fm_set "$TF" result_summary ""
  fm_log "$TF" lead "spawned on $acct @ $m (${model:-default}/${effort:-default})"
  echo "${C_GRN}$TID working${C_0}: $acct @ $m, ${model:-default model}, effort ${effort:-default}, branch $br"
  echo "  next: holt wait $TID   (run it in the background; it returns when $TID needs you)"
}

# ---------- holt wait ----------
cmd_wait() {
  holt_need_repo
  local targets=() all=0 timeout=0 interval notify=0 x
  interval=$(holt_cfg wait_interval 20)
  while [ $# -gt 0 ]; do
    case $1 in
      --all) all=1 ;; --timeout) timeout=$2; shift ;; --interval) interval=$2; shift ;; --notify) notify=1 ;;
      -*) holt_die "wait: unknown option $1" ;;
      *) need_task "$1"; targets+=("$TID") ;;
    esac
    shift
  done
  if [ ${#targets[@]} -eq 0 ]; then
    for x in $(all_tasks); do is_active "$(fm_get "$(task_file "$x")" status)" && targets+=("$x"); done
  fi
  if [ ${#targets[@]} -eq 0 ]; then echo "nothing is working."; cmd_status; return 0; fi

  local start; start=$(holt_epoch)
  local done_list=""
  while :; do
    local still=0 t tf st
    for t in "${targets[@]}"; do
      tf=$(task_file "$t")
      case " $done_list " in *" $t "*) continue ;; esac
      st=$(sync_task "$tf")
      if is_active "$st"; then still=$((still + 1)); else done_list="$done_list $t"; fi
    done
    if [ -n "$done_list" ] && { [ "$all" = 0 ] || [ "$still" = 0 ]; }; then break; fi
    if [ "$timeout" -gt 0 ] && [ $(($(holt_epoch) - start)) -ge "$timeout" ]; then
      echo "still working after ${timeout}s: ${targets[*]}"; return 2
    fi
    sleep "$interval"
  done

  local msg=""
  for t in $done_list; do
    tf=$(task_file "$t")
    st=$(fm_get "$tf" status)
    printf '%s%s%s %s (%s @ %s): %s\n' "$C_B" "$t" "$C_0" "$st" "$(fm_get "$tf" account)" "$(fm_get "$tf" machine)" "$(fm_get "$tf" result_summary)"
    case $st in
      review) echo "  next: holt result $t   then   holt merge $t" ;;
      input-required) echo "  next: holt result $t   then answer:   holt send $t \"...\"" ;;
      limited) echo "  next: the account hit its limit. Resume later (holt send $t \"continue\") or re-spawn on another account you choose" ;;
      failed | lost) echo "  next: holt logs $t   (then holt send $t \"...\" or re-spawn)" ;;
    esac
    msg="$msg $t:$st"
  done
  [ "$notify" = 1 ] && holt_notify "$RNAME:$msg"
  return 0
}

# ---------- holt status ----------
cmd_status() {
  holt_need_repo
  local json=0 showall=0 x tf st
  while [ $# -gt 0 ]; do case $1 in --json) json=1 ;; --all) showall=1 ;; esac; shift; done
  if [ "$json" = 1 ]; then
    for x in $(all_tasks); do
      tf=$(task_file "$x"); sync_task "$tf" >/dev/null
      awk 'NR == 1 { next } /^---$/ { exit } { i = index($0, ":"); printf "%s\t%s\n", substr($0, 1, i - 1), substr($0, i + 2) }' "$tf" |
        jq -Rn '[inputs | split("\t") | {(.[0]): .[1]}] | add'
    done | jq -cs .
    return
  fi
  printf '%s%s%s  %s @ %s\n' "$C_B" "$RNAME" "$C_0" "$(git -C "$ROOT" branch --show-current)" "$(git -C "$ROOT" rev-parse --short HEAD)"
  local n=0
  printf '%s%-4s %-15s %-14s %-8s %-12s %-6s %s%s\n' "$C_DIM" ID STATUS ACCOUNT MACHINE MODEL AGE TITLE "$C_0"
  for x in $(all_tasks); do
    tf=$(task_file "$x")
    st=$(sync_task "$tf")
    case $st in merged | dropped) [ "$showall" = 1 ] || continue ;; esac
    n=$((n + 1))
    local col="" upd age
    case $st in working) col=$C_CYN ;; review) col=$C_GRN ;; input-required | limited) col=$C_YLW ;; failed | lost | canceled) col=$C_RED ;; esac
    upd=$(fm_get "$tf" updated); age=$(holt_age $(($(holt_epoch) - $(holt_iso_epoch "$upd"))))
    printf '%-4s %s%-15s%s %-14s %-8s %-12s %-6s %s\n' "$x" "$col" "$st" "$C_0" "$(fm_get "$tf" account)" \
      "$(fm_get "$tf" machine)" "$(fm_get "$tf" model)/$(fm_get "$tf" effort | cut -c1-4)" "$age" "$(fm_get "$tf" title | cut -c1-50)"
  done
  [ "$n" = 0 ] && echo "  (no open tasks; holt task new \"Title\" --brief-file F)"
  return 0
}

# ---------- holt result / logs ----------
cmd_result() {
  holt_need_repo; need_task "${1:?usage: holt result TASK}"
  local st; st=$(sync_task "$TF")
  local m job br base; m=$(fm_get "$TF" machine); job=$(fm_get "$TF" job); br=$(fm_get "$TF" branch); base=$(fm_get "$TF" base)
  printf '%s%s%s %s — %s\n' "$C_B" "$TID" "$C_0" "$st" "$(fm_get "$TF" title)"
  echo "  $(fm_get "$TF" account) @ $m · branch $br · head $(fm_get "$TF" result_head) · $(fm_get "$TF" result_commits) commit(s) · $(fm_get "$TF" result_dirty) uncommitted · ${C_DIM}$(fm_get "$TF" cost)${C_0}"
  [ -n "$job" ] || { echo "  (never spawned)"; return 0; }
  echo; echo "${C_B}Report${C_0}"
  agent_call "$m" result "$job" 2>/dev/null | sed 's/^/  /'
  holt_machine_is_local "$m" || fetch_branch "$TF" 2>/dev/null
  if git -C "$ROOT" show-ref --verify --quiet "refs/heads/$br"; then
    echo; echo "${C_B}Commits${C_0} (not in $(fm_get "$TF" lead_branch))"
    git -C "$ROOT" log --oneline "HEAD..$br" | head -20 | sed 's/^/  /'
    echo; echo "${C_B}Diff${C_0}"
    git -C "$ROOT" diff --stat "${base:-HEAD}...$br" | tail -25 | sed 's/^/  /'
    local owns; owns=$(fm_get "$TF" owns)
    if [ -n "$owns" ]; then
      local outside
      outside=$(git -C "$ROOT" diff --name-only "${base:-HEAD}...$br" | while IFS= read -r f; do
        ok=0; for g in $(printf "%s" "$owns" | tr "," " "); do glob_match "$f" "$g" && ok=1; done; [ $ok = 0 ] && echo "$f"; done)
      [ -n "$outside" ] && { echo; echo "${C_YLW}Outside its files ($owns):${C_0}"; printf '%s\n' "$outside" | sed 's/^/  /'; }
    fi
  fi
  echo; echo "  diff: git diff ${base:0:9}...$br   test: holt verify $TID   merge: holt merge $TID"
}

cmd_logs() {
  holt_need_repo
  local t="" n=60 follow=0 raw=0
  while [ $# -gt 0 ]; do case $1 in -f | --follow) follow=1 ;; -n) n=$2; shift ;; --raw) raw=1 ;; *) t=$1 ;; esac; shift; done
  need_task "${t:?usage: holt logs TASK [-f] [-n N]}"
  local m job; m=$(fm_get "$TF" machine); job=$(fm_get "$TF" job)
  [ -n "$job" ] || holt_die "$TID was never spawned"
  local pretty='fromjson? |
    if .type == "assistant" then (.message.content[]? | if .type == "text" then "· " + .text elif .type == "tool_use" then "→ " + .name + " " + ((.input.command // .input.file_path // .input.pattern // .input.description // "") | tostring | .[0:120]) else empty end)
    elif .type == "result" then "■ " + (.subtype // "result") + " " + ((.total_cost_usd // "") | tostring)
    elif .type == "item.completed" then (.item | if .type == "agent_message" then "· " + .text elif .type == "command_execution" then "→ $ " + (.command | tostring | .[0:120]) elif .type == "file_change" then "→ edit " + ([.changes[]?.path] | join(", ")) else "· " + .type end)
    elif .event == "step_update" then (.step_update | if .step_type == "tool" and .state != "DONE" then (if .state == "ERROR" then "✗ " else "→ " end) + .tool_name + " " + (((.tool_info.parameters? // {}) | .CommandLine // .Path // ([.[]? | strings] | first) // "") | gsub("\n"; " ") | .[0:120]) elif ((.text_delta // "") | test("\\S")) then "· " + .text_delta else empty end)
    elif .event == "result" then "■ " + ((.result.status? // "result") | ascii_downcase)
    elif .event == "init" then "○ init " + (.init.model? // "")
    elif .type == "system" then "○ " + (.subtype // "system") + " " + (.model // "")
    else ("· " + (.type // "event") + " " + ((.text // .message // "") | tostring | .[0:160])) end'
  if [ "$raw" = 1 ]; then agent_call "$m" events "$job" -n "$n"; return; fi
  agent_call "$m" events "$job" -n "$n" | jq -Rr "$pretty"
  if [ "$follow" = 1 ]; then
    local last; last=$(agent_call "$m" events "$job" -n 100000 | wc -l)
    while is_active "$(sync_task "$TF")"; do
      sleep 3
      local all now; all=$(agent_call "$m" events "$job" -n 100000); now=$(printf '%s\n' "$all" | wc -l)
      [ "$now" -gt "$last" ] && printf '%s\n' "$all" | tail -n $((now - last)) | jq -Rr "$pretty"
      last=$now
    done
    echo "— $TID is $(fm_get "$TF" status)"
  fi
}

# ---------- holt send ----------
cmd_send() {
  holt_need_repo; need_task "${1:?usage: holt send TASK \"message\"}"; shift
  local msg="$*"; [ -n "$msg" ] || msg=$(cat)
  local st; st=$(sync_task "$TF")
  is_active "$st" && holt_die "$TID is still working; holt wait $TID first"
  case $st in merged | dropped) holt_die "$TID is $st" ;; open) holt_die "$TID was never spawned (holt spawn $TID)" ;; esac
  printf '%s\n' "$msg" | agent_call "$(fm_get "$TF" machine)" prompt "$(fm_get "$TF" job)" >/dev/null || holt_die "could not resume $TID"
  fm_set "$TF" status working; fm_set "$TF" updated "$(holt_now)"
  fm_log "$TF" lead "sent: $(printf '%s' "$msg" | cut -c1-80)"
  echo "$TID working again (holt wait $TID)"
}

# ---------- holt verify ----------
cmd_verify() {
  holt_need_repo; need_task "${1:?usage: holt verify TASK}"
  local test m job rc out
  test=$(fm_get "$TF" test); m=$(fm_get "$TF" machine); job=$(fm_get "$TF" job)
  [ -n "$test" ] || { echo "$TID has no done-test (holt task set $TID test \"CMD\")"; return 0; }
  [ -n "$job" ] || holt_die "$TID was never spawned"
  is_active "$(sync_task "$TF")" && holt_die "$TID is still working"
  echo "  $TID done-test on $m: $test"
  out=$(agent_call "$m" exec "$job" -- "$test" 2>&1); rc=$?
  printf '%s\n' "$out" | tail -n 15 | sed 's/^/  | /'
  if [ "$rc" = 0 ]; then fm_set "$TF" result_test pass; echo "  ${C_GRN}pass${C_0}"
  else fm_set "$TF" result_test fail; echo "  ${C_RED}fail (exit $rc)${C_0}"; fi
  fm_log "$TF" lead "verify: $(fm_get "$TF" result_test)"
  return "$rc"
}

# ---------- holt merge ----------
cmd_merge() {
  holt_need_repo
  local t="" skip=0 clean=0 force=0
  while [ $# -gt 0 ]; do case $1 in --skip-test) skip=1 ;; --clean) clean=1 ;; --force) force=1 ;; *) t=$1 ;; esac; shift; done
  need_task "${t:?usage: holt merge TASK [--skip-test] [--clean]}"
  local st br lead; st=$(sync_task "$TF"); br=$(fm_get "$TF" branch)
  case $st in
    review) ;;
    merged) echo "$TID is already merged"; return 0 ;;
    working) holt_die "$TID is still working" ;;
    *) [ "$force" = 1 ] || holt_die "$TID is $st, not review (--force to merge anyway)" ;;
  esac
  holt_machine_is_local "$(fm_get "$TF" machine)" || fetch_branch "$TF" || holt_die "could not fetch $br from $(fm_get "$TF" machine)"
  [ "$(fm_get "$TF" result_dirty)" = 0 ] || [ -z "$(fm_get "$TF" result_dirty)" ] ||
    holt_die "the worker left $(fm_get "$TF" result_dirty) uncommitted file(s): holt send $TID \"commit your work\""
  git -C "$ROOT" show-ref --verify --quiet "refs/heads/$br" || holt_die "branch $br not found"
  lead=$(git -C "$ROOT" branch --show-current)
  [ "$lead" = "$(fm_get "$TF" lead_branch)" ] || holt_warn "you are on '$lead', the task started from '$(fm_get "$TF" lead_branch)'"
  if [ "$(git -C "$ROOT" rev-list --count "HEAD..$br")" = 0 ]; then
    echo "$TID has no commits that $lead lacks"
  else
    git -C "$ROOT" diff --quiet && git -C "$ROOT" diff --cached --quiet || holt_die "the lead's checkout has uncommitted changes; commit or stash them first"
    if [ "$skip" = 0 ]; then cmd_verify "$TID" || holt_die "done-test failed: not merged (--skip-test to merge anyway)"; fi
    if ! git -C "$ROOT" merge --no-ff -q -m "holt: merge $TID $(fm_get "$TF" title) ($br)" "$br"; then
      git -C "$ROOT" merge --abort 2>/dev/null
      holt_die "merging $br conflicts: merge undone. Ask the worker to rebase (holt send $TID \"rebase on $lead\") or merge by hand"
    fi
    echo "${C_GRN}merged${C_0} $br into $lead ($(git -C "$ROOT" rev-parse --short HEAD))"
  fi
  fm_set "$TF" status merged; fm_set "$TF" updated "$(holt_now)"; fm_log "$TF" lead "merged into $lead"
  if [ "$clean" = 1 ]; then cmd_clean "$TID"; else echo "  next: run the full tests here, then holt clean $TID"; fi
}

# ---------- holt clean ----------
cmd_clean() {
  holt_need_repo
  local list=() discard=0 yes=0 x
  while [ $# -gt 0 ]; do
    case $1 in
      --discard) discard=1 ;; --yes | -y) yes=1 ;;
      --merged) for x in $(all_tasks); do [ "$(fm_get "$(task_file "$x")" status)" = merged ] && [ -n "$(fm_get "$(task_file "$x")" job)" ] && list+=("$x"); done ;;
      *) need_task "$1"; list+=("$TID") ;;
    esac
    shift
  done
  [ ${#list[@]} -gt 0 ] || { echo "nothing to clean"; return 0; }
  local t tf st br m job ahead
  for t in "${list[@]}"; do
    tf=$(task_file "$t"); st=$(sync_task "$tf"); br=$(fm_get "$tf" branch); m=$(fm_get "$tf" machine); job=$(fm_get "$tf" job)
    is_active "$st" && { holt_warn "$t is working: holt cancel $t first"; continue; }
    ahead=0
    git -C "$ROOT" show-ref --verify --quiet "refs/heads/$br" && ahead=$(git -C "$ROOT" rev-list --count "HEAD..$br")
    local dirty; dirty=$(fm_get "$tf" result_dirty); case $dirty in '' | *[!0-9]*) dirty=0 ;; esac
    if [ "$st" != merged ] && [ "$discard" = 0 ] && { [ "$ahead" -gt 0 ] || [ "$dirty" -gt 0 ]; }; then
      holt_warn "$t has work not merged ($ahead commit(s), $dirty uncommitted): kept. holt merge $t, or holt clean $t --discard"
      continue
    fi
    if [ "$discard" = 1 ] && [ "$yes" = 0 ] && [ -t 0 ]; then
      local r; read -r -p "  throw away $t's work ($ahead commit(s))? [y/N] " r; case $r in [Yy]*) ;; *) echo "  kept"; continue ;; esac
    fi
    if [ -n "$job" ]; then
      if holt_machine_is_local "$m"; then agent_call "$m" stop "$job" >/dev/null
      else agent_call "$m" stop "$job" --delete-branch >/dev/null; fi
    fi
    git -C "$ROOT" worktree prune 2>/dev/null
    git -C "$ROOT" branch -D "$br" >/dev/null 2>&1
    [ "$st" = merged ] || fm_set "$tf" status dropped
    fm_set "$tf" job ""; fm_set "$tf" updated "$(holt_now)"
    fm_log "$tf" lead "cleaned"
    echo "cleaned $t (worktree, branch${job:+, job on $m})"
  done
}

cmd_cancel() {
  holt_need_repo; need_task "${1:?usage: holt cancel TASK}"
  local job; job=$(fm_get "$TF" job); [ -n "$job" ] || holt_die "$TID was never spawned"
  agent_call "$(fm_get "$TF" machine)" cancel "$job"
  fm_set "$TF" status canceled; fm_log "$TF" lead canceled
}

# ---------- holt attach: open the worker's conversation interactively ----------
cmd_attach() {
  holt_need_repo; need_task "${1:?usage: holt attach TASK}"
  local st m job js sid wt vendor acct pre="" e
  st=$(sync_task "$TF"); m=$(fm_get "$TF" machine); job=$(fm_get "$TF" job); acct=$(fm_get "$TF" account)
  [ -n "$job" ] || holt_die "$TID was never spawned"
  is_active "$st" && holt_die "$TID is working; attach when it is idle (holt wait $TID), or watch it: holt logs $TID -f"
  js=$(agent_call "$m" status "$job"); sid=$(printf '%s' "$js" | jq -r .session); wt=$(printf '%s' "$js" | jq -r .worktree)
  vendor=$(holt_vendor "$acct")
  while IFS= read -r e; do
    [ -n "$e" ] || continue
    case $e in -*) pre="$pre -u ${e#-}" ;; *) pre="$pre $(printf '%q' "${e%%=*}")=$(printf '%s' "${e#*=}" | sed 's/^~/$HOME/')" ;; esac
  done < <(holt_account_env "$acct")
  local run
  case $vendor in
    claude) run="claude --resume $(printf '%q' "$sid")" ;;
    codex) run="codex resume $(printf '%q' "$sid")" ;;
    agy) run="agy --conversation $(printf '%q' "$sid")" ;;
  esac
  echo "  attaching to $TID ($acct @ $m). When you exit, holt sees any new commits; holt send/merge as usual."
  if holt_machine_is_local "$m"; then
    cd "$wt" && eval "env$pre $run"
  else
    holt_ssh_tty "$(holt_machine_host "$m")" "PATH=\$PATH:\$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin; cd $(printf '%q' "$wt") && env$pre $run"
  fi
}

# ---------- holt report: a worker states its result (interactive workers, or any worker) ----------
cmd_report() {
  local kind=${1:?usage: holt report done|blocked|question \"text\"}; shift
  local text="$*"; [ -n "$text" ] || text=$(cat)
  [ -n "${HOLT_JOB_DIR:-}" ] || holt_die "holt report runs inside a worker (HOLT_JOB_DIR is not set)"
  local word
  case $kind in done) word=DONE ;; blocked) word=BLOCKED ;; question) word=QUESTION ;; partial) word=PARTIAL ;; *) holt_die "report: done, blocked, question or partial" ;; esac
  printf 'REPORT %s: %s\n%s\n' "${HOLT_TASK:-}" "$word" "$text" >"$HOLT_JOB_DIR/report.worker"
  echo "reported $word for ${HOLT_TASK:-this task}"
}

# ---------- holt hook: Claude Code SessionStart context for the lead ----------
cmd_hook() {
  case ${1:-} in
    session-start)
      [ "${HOLT_ROLE:-}" = worker ] && return 0
      ROOT=$(holt_main_root . 2>/dev/null) || return 0
      BOARD="$(holt_common_dir "$ROOT")/holt/tasks"
      [ -d "$BOARD" ] || return 0
      local x tf st lines=""
      for x in $(all_tasks); do
        tf=$(task_file "$x"); st=$(fm_get "$tf" status)
        case $st in merged | dropped) continue ;; esac
        lines="$lines
- $x [$st] $(fm_get "$tf" title) — $(fm_get "$tf" account)@$(fm_get "$tf" machine)"
      done
      [ -n "$lines" ] && printf 'holt board for this repo (open tasks):%s\nUse the holt:orchestrate skill to continue as the lead.\n' "$lines"
      return 0 ;;
    *) holt_die "holt hook session-start" ;;
  esac
}

# holt dash: everything at a glance (accounts, usage, machines, running work, what needs you),
# as text or as one JSON document for the menu-bar app (macos/HoltBar) and other front ends.

# Repos the lead has planned or spawned work in, so the dashboard can list their boards.
holt_repos_file() { printf '%s/repos' "$HOLT_STATE_DIR"; }
holt_remember_repo() {
  local f; f=$(holt_repos_file); mkdir -p "$HOLT_STATE_DIR"; touch "$f"
  grep -Fx -- "$1" "$f" >/dev/null 2>&1 || printf '%s\n' "$1" >>"$f"
}

# Board tasks of every remembered repo, one JSON object per line.
dash_tasks() {
  local r common board f
  { cat "$(holt_repos_file)" 2>/dev/null; holt_main_root . 2>/dev/null; } | awk 'NF && !seen[$0]++' |
    while IFS= read -r r; do
      [ -d "$r" ] || continue
      common=$(git -C "$r" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || continue
      board="$common/holt/tasks"
      for f in "$board"/t*.md; do
        [ -e "$f" ] || continue
        jq -cn --arg repo "$(basename "$r")" --arg root "$r" --arg id "$(fm_get "$f" id)" --arg title "$(fm_get "$f" title)" \
          --arg status "$(fm_get "$f" status)" --arg account "$(fm_get "$f" account)" --arg machine "$(fm_get "$f" machine)" \
          --arg job "$(fm_get "$f" job)" --arg summary "$(fm_get "$f" result_summary)" --arg updated "$(fm_get "$f" updated)" \
          --arg created "$(fm_get "$f" created)" --arg cost "$(fm_get "$f" cost)" --arg kind "$(fm_get "$f" kind)" \
          --arg model "$(fm_get "$f" model)" --arg test "$(fm_get "$f" result_test)" --arg commits "$(fm_get "$f" result_commits)" \
          '{repo:$repo, root:$root, id:$id, title:$title, status:$status, account:$account, machine:$machine,
            job:$job, summary:$summary, updated:$updated, created:$created, cost:$cost, kind:$kind, model:$model,
            test:$test, commits:($commits | tonumber? // 0)}'
      done
    done
}

dash_json() {
  local tmp m a pids=""
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/holt-dash.XXXXXX")
  # One round trip per machine, all at once.
  for m in $(holt_list_machines); do
    (agent_call "$m" dash >"$tmp/m.$m" 2>/dev/null || : >"$tmp/m.$m") &
    pids="$pids $!"
  done
  for a in $(holt_list_accounts); do usage_json "$a" 300; done >"$tmp/usage" 2>/dev/null &
  pids="$pids $!"
  dash_tasks >"$tmp/tasks" 2>/dev/null
  for m in $pids; do wait "$m" 2>/dev/null; done

  {
    for m in $(holt_list_machines); do
      jq -cn --arg name "$m" --arg host "$(holt_machine_host "$m")" --arg slots "$(holt_machine_field "$m" 3)" \
        --arg roles "$(holt_machine_field "$m" 4)" --arg tmux "$(holt_machine_field "$m" 5)" --slurpfile d "$tmp/m.$m" \
        '{name:$name, host:$host, slots:($slots | tonumber? // 0), roles:($roles | split(",")), tmux:$tmux,
          reachable:($d | length > 0), data:($d[0] // null)}'
    done
  } >"$tmp/machines"
  local dw k ov lim; dw=$(holt_cfg default_worker)
  for a in $(holt_list_accounts); do
    ov=""; lim=""
    for k in pause_5h pause_7d downgrade_5h no_fable_7d max_workers; do
      [ -n "$(holt_cfg "$k.$a")" ] && ov="$ov $k"
      lim="$lim $k=$(holt_acct_cfg "$a" "$k" "$(cfg_default "$k")")"
    done
    jq -cn --arg a "$a" --arg v "$(holt_vendor "$a")" --arg m "$(holt_account_machine "$a")" --arg role "$(holt_account_role "$a")" \
      --arg dw "$dw" --arg ov "$ov" --arg lim "$lim" \
      '{account:$a, vendor:$v, machine:$m, role:$role, default:($a == $dw), overrides:($ov | split(" ") | map(select(. != ""))),
        limits:($lim | split(" ") | map(select(. != "") | split("=") | {key:.[0], value:(.[1] | tonumber? // null)}) | from_entries)}'
  done >"$tmp/accounts"

  cfg_json >"$tmp/config"
  jq -n --slurpfile machines "$tmp/machines" --slurpfile accounts "$tmp/accounts" --slurpfile usage "$tmp/usage" \
    --slurpfile tasks "$tmp/tasks" --slurpfile config "$tmp/config" --arg version "$HOLT_VERSION" --argjson now "$(holt_epoch)" \
    --argjson amber "$(holt_cfg warn_amber 50)" --argjson red "$(holt_cfg warn_red 80)" \
    --argjson pause5 "$(holt_cfg pause_5h 90)" --argjson pause7 "$(holt_cfg pause_7d 95)" '
    def lvl($p): if $p == null then "unknown" elif $p >= $red then "red" elif $p >= $amber then "amber" else "ok" end;
    ($machines | map(. as $m | ($m.data.jobs // []) | map(. + {machine:$m.name})) | add // []) as $jobs |
    ($machines | map(. as $m | ($m.data.accounts // []) | map(. + {machine:$m.name})) | add // []) as $signins |
    {
      generated: $now, version: $version, config: ($config[0] // {}),
      accounts: [ $accounts[] | . as $a
        | ($usage | map(select(.account == $a.account)) | .[0] // {}) as $u
        | ($signins | map(select(.machine == $a.machine and
             (.account == $a.account or ($a.vendor == "agy" and (.account | startswith("agy:")))))) | .[0]) as $s
        | ($jobs | map(select(.account == $a.account and .state == "working")) | length) as $run
        | $a + {
            signed_in: $s.signed_in, email: ($s.email // null), last_email: ($s.last_email // null), plan: ($s.plan // null), ends: ($s.ends // null),
            five_hour: $u.five_hour, seven_day: $u.seven_day, five_resets: ($u.five_resets // null),
            seven_resets: ($u.seven_resets // null), usage_source: ($u.source // null), usage_age_s: ($u.age_s // null),
            running: $run,
            level: (if $s.signed_in == false then "signed_out"
                    elif (($u.five_hour // 0) >= ($a.limits.pause_5h // $pause5)) or (($u.seven_day // 0) >= ($a.limits.pause_7d // $pause7)) then "limit"
                    else lvl([($u.five_hour // null), ($u.seven_day // null)] | map(select(. != null)) | max) end)
          } ],
      machines: [ $machines[] | {name, host, slots, roles, tmux, reachable}
        + (if .data then (.data.probe | {os, mem_total_mb, mem_free_mb, disk_total_mb, disk_free_mb, cpus, load, power, holt,
              claude, codex, agy, running: .running_jobs}) else {} end) ],
      jobs: [ $jobs[] | {machine, job, task, title, repo: .repo_name, state, account, vendor, model, effort,
              started, finished, last_event, idle_s: (if .last_event > 0 then $now - .last_event else null end),
              activity, ahead, dirty, cost, branch} ] | sort_by(if .state == "working" then 0 else 1 end),
      sessions: ([ $machines[] | .name as $m | (.data.sessions // [])[] | . + {machine:$m} ]
        | sort_by([(.status != "busy"), -(.since // 0)])),
      attention: [ $tasks[] | . as $t
        | (($jobs | map(select(.job == $t.job)) | .[0].state) // null) as $js
        | (if $t.status == "working" and $js != null and $js != "working"
             then (if $js == "completed" then "review" else $js end) else $t.status end) as $st
        | select($st == "review" or $st == "input-required" or $st == "failed" or $st == "limited" or $st == "lost")
        | $t + {status: $st} ],
      tasks_open: ([ $tasks[] | select(.status != "merged" and .status != "dropped") ] | length),
      tasks: [ $tasks[] | {repo, root, id, title, status, account, machine, kind, model, cost, test, commits, created, updated} ]
    }
    | .summary = {
        accounts: (.accounts | length),
        signed_out: ([.accounts[] | select(.level == "signed_out")] | length),
        at_limit: ([.accounts[] | select(.level == "limit")] | length),
        machines: (.machines | length),
        reachable: ([.machines[] | select(.reachable)] | length),
        running: ([.jobs[] | select(.state == "working")] | length),
        attention: (.attention | length),
        sessions_busy: ([.sessions[] | select(.status == "busy")] | length),
        queued: ([.tasks[] | select(.status == "open")] | length),
        worst_5h: ([.accounts[] | select(.vendor == "claude") | .five_hour // empty] | max)
      }'
  rm -rf "$tmp"
}

cmd_dash() {
  case ${1:-} in
    --json) dash_json; return ;;
  esac
  local j; j=$(dash_json) || holt_die "dash failed"
  printf '%s' "$j" | jq -r --arg B "$C_B" --arg D "$C_DIM" --arg Z "$C_0" '
    def pct: if . == null then "  ?" else (. | floor | tostring | (" " * (3 - length)) + .) + "%" end;
    "\($B)holt\($Z)  \(.summary.accounts) accounts · \(.summary.reachable)/\(.summary.machines) machines up · \(.summary.running) running · \(.summary.queued) queued · \(.summary.attention) need you",
    "",
    "\($B)Accounts\($Z)",
    (.accounts[] | "  \(.account | . + " " * (14 - length)) \(.machine | . + " " * (8 - length)) 5h \(.five_hour | pct)  7d \(.seven_day | pct)  \(if .signed_in == false then "NOT SIGNED IN" elif .level == "limit" then "AT LIMIT" else "" end)\(if .running > 0 then "  ▶ \(.running) running" else "" end)"),
    "",
    "\($B)Machines\($Z)",
    (.machines[] | if .reachable then "  \(.name | . + " " * (8 - length)) \(.running)/\(.slots) slots · \((.mem_free_mb / 1024 * 10 | floor) / 10) GB free · load \(.load) · \(.power // "")" else "  \(.name | . + " " * (8 - length)) unreachable (\(.host))" end),
    "",
    "\($B)Running\($Z)",
    (if ([.jobs[] | select(.state == "working")] | length) == 0 then "  \($D)nothing\($Z)" else
      (.jobs[] | select(.state == "working") | "  \(.task) \(.title // "")  \($D)\(.repo) · \(.account) @ \(.machine) · \(.model)\($Z)\n      \($D)\(if (.activity // "") == "" then "starting…" else .activity end)\($Z)") end),
    "",
    (if .summary.sessions_busy == 0 then empty else
      "\($B)Claude sessions\($Z)",
      (.sessions[] | select(.status == "busy") | "  \(.name)  \($D)\(.dir) @ \(.machine)\($Z)"),
      "" end),
    (if .summary.queued == 0 then empty else
      "\($B)Queued\($Z)",
      (.tasks[] | select(.status == "open") | "  \(.id) \(.title)  \($D)\(.repo)\(if .account != "" then " · for " + .account else "" end)\($Z)"),
      "" end),
    "\($B)Needs you\($Z)",
    (if (.attention | length) == 0 then "  \($D)nothing\($Z)" else
      (.attention[] | "  \(.id) \(.status | ascii_upcase)  \(.title)  \($D)\(.repo)\($Z)\(if .summary != "" then "\n      \($D)\(.summary)\($Z)" else "" end)") end)'
}

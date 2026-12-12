# holt drivers: the only vendor-specific code. Each vendor answers the same questions:
# how to start a turn, how to resume one, where the conversation id and the final answer are in
# its JSON stream, and how to read the account's usage. Sourced by holt-agent.

driver_known() { case $1 in claude | codex | agy) return 0 ;; *) return 1 ;; esac; }

# driver_cmd vendor first|resume session-id job-dir
# Sets the caller's `cmd` array and DRIVER_STDIN (the file the CLI reads its prompt from).
driver_cmd() {
  local vendor=$1 how=$2 sid=$3 d=$4 model effort wt add
  model=$(cat "$d/model" 2>/dev/null); effort=$(cat "$d/effort" 2>/dev/null); wt=$(cat "$d/worktree")
  DRIVER_STDIN="$d/prompt.md"
  case $vendor in
    claude)
      cmd=(claude -p --output-format stream-json --verbose
        --permission-mode "$(holt_cfg claude_permission_mode auto)"
        --allowedTools "$(holt_cfg claude_allowed_tools 'Bash(git add:*),Bash(git commit:*),Bash(git status:*),Bash(git diff:*),Bash(git log:*),Bash(git show:*),Bash(holt report:*)')"
        --disallowedTools "$(holt_cfg claude_disallowed_tools 'Bash(git push:*),Bash(git switch:*),Bash(git remote:*),Bash(git worktree:*)')")
      [ -n "$model" ] && cmd+=(--model "$model")
      [ -n "$effort" ] && cmd+=(--effort "$effort")
      while IFS= read -r add; do [ -n "$add" ] && cmd+=(--add-dir "$add"); done <"$d/add_dirs"
      if [ "$how" = resume ]; then cmd+=(--resume "$sid"); else cmd+=(--name "holt-$(basename "$d")"); fi
      ;;
    codex)
      local eff=$effort
      case $eff in max) eff=xhigh ;; none) eff=minimal ;; esac
      if [ "$how" = resume ]; then
        cmd=(codex exec resume --json -c 'sandbox_mode="workspace-write"')
      else
        cmd=(codex exec --json -C "$wt" -s workspace-write)
        while IFS= read -r add; do [ -n "$add" ] && cmd+=(--add-dir "$add"); done <"$d/add_dirs"
      fi
      [ -n "$model" ] && cmd+=(-m "$model")
      [ -n "$eff" ] && cmd+=(-c "model_reasoning_effort=\"$eff\"")
      if [ "$how" = resume ]; then cmd+=("$sid" -); else cmd+=(-); fi
      ;;
    agy)
      cmd=(agy -p "$(cat "$d/prompt.md")" --output-format stream-json --mode "$(holt_cfg agy_mode auto)")
      [ -n "$model" ] && cmd+=(--model "$model")
      [ -n "$effort" ] && cmd+=(--effort "$effort")
      while IFS= read -r add; do [ -n "$add" ] && cmd+=(--add-dir "$add"); done <"$d/add_dirs"
      [ "$how" = resume ] && cmd+=(--conversation "$sid")
      DRIVER_STDIN=/dev/null
      ;;
  esac
}

# The conversation id: Claude's init event, Codex's thread.started, agy's session/conversation id.
driver_session_id() {
  jq -Rr 'fromjson? | [.session_id, .thread_id, .conversation_id, .conversationId, .sessionId]
          | map(select(type == "string" and . != "")) | first // empty' "$1" 2>/dev/null | head -1
}

# The worker's final message for this turn (stdin: this turn's events).
driver_final_text() {
  jq -Rrn '[inputs | fromjson?] as $e
    | ( [ $e[] | select(.type == "result" and (.result | type) == "string") | .result ]
      + [ $e[] | select(.type == "item.completed" and .item.type == "agent_message") | .item.text ]
      + [ $e[] | select(.event == "result") | .result.response? | strings | select(test("\\S"))
          # agy joins every message of the turn; the report is what follows the last "REPORT " line
          | split("\nREPORT ") | if length > 1 then "REPORT " + .[-1] else .[0] end ]
      + [ $e[] | select(.type == "result" and (.text | type) == "string") | .text ]
      + [ $e[] | select((.type == "assistant" or .type == "message" or .type == "agent_message")
                        and (.text | type) == "string") | .text ] )
    | last // ""' 2>/dev/null
}

# A short cost line for this turn: Claude reports dollars, Codex and agy tokens.
driver_cost() {
  jq -Rrn '[inputs | fromjson?] as $e
    | ([ $e[] | select(.type == "result") | .total_cost_usd | numbers ] | add) as $usd
    | ([ $e[] | (select(.type == "turn.completed") | (.usage.input_tokens // 0) + (.usage.output_tokens // 0)),
               (select(.event == "result") | .result.usage.total_tokens? | numbers) ] | add) as $tok
    | if $usd then "$" + (($usd * 100 | round) / 100 | tostring)
      elif $tok then ((($tok / 1000) | floor | tostring) + "k tok")
      else empty end' 2>/dev/null
}

# Claude Code's own /usage, run headless: no model call, no quota, and it saves the numbers in the
# profile's .claude.json. Needed because sessions in the desktop app don't save them there.
claude_usage_refresh() {
  local pid v i=0
  (
    # Run as a plain claude, not as part of the Claude Code session holt may have been called from.
    for v in $(compgen -e | grep '^CLAUDE'); do
      case $v in CLAUDE_CONFIG_DIR | CLAUDE_CODE_OAUTH_TOKEN) ;; *) unset "$v" ;; esac
    done
    cd "$HOLT_STATE_DIR" 2>/dev/null || cd /
    exec claude -p /usage --output-format json --no-session-persistence --safe-mode </dev/null >/dev/null 2>&1
  ) &
  pid=$!
  while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 90 ]; do sleep 0.5; i=$((i + 1)); done
  kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
  return 0
}

# One JSON line: {account, vendor, five_hour, seven_day, five_resets, seven_resets, age_s, source}.
# Passive sources only: files the CLIs keep themselves, or the CLI's own usage command.
driver_usage() {
  local vendor=$1 acct=$2 f now
  now=$(holt_epoch)
  case $vendor in
    claude)
      # The freshest of: Claude Code's own cache in .claude.json (written only now and then, e.g.
      # when /usage is opened), and holt's live record (`holt statusline` on every status-line
      # refresh, and every worker turn's rate_limit_event).
      local cache="" live="" lf
      if [ -n "${CLAUDE_CONFIG_DIR:-}" ]; then f="$CLAUDE_CONFIG_DIR/.claude.json"; else f="$HOME/.claude.json"; fi
      lf=$(holt_live_file "$acct")
      if [ -r "$lf" ]; then
        live=$(jq -c --arg a "$acct" --argjson now "$now" '{account:$a, vendor:"claude", five_hour, seven_day,
          five_resets, seven_resets, age_s:($now - (.at // 0)), source:(.source // "live")}' "$lf" 2>/dev/null)
      fi
      # The cache is older than 5 minutes, missing, or left over from another login: ask Claude Code
      # again, unless a session on this account reported its usage in the last 5 minutes.
      if [ "$(printf '%s' "$live" | jq -r '(.age_s // 1e9) < 300' 2>/dev/null)" != true ] &&
        [ -r "$f" ] && command -v claude >/dev/null && jq -e --argjson now "$now" '.oauthAccount != null
          and (.cachedUsageUtilization.accountUuid != .oauthAccount.accountUuid
               or ($now - ((.cachedUsageUtilization.fetchedAtMs // 0) / 1000)) > 300)' "$f" >/dev/null 2>&1; then
        claude_usage_refresh; now=$(holt_epoch)
      fi
      if [ -r "$f" ] && jq -e '.cachedUsageUtilization.utilization != null and (.cachedUsageUtilization.accountUuid == null
          or .oauthAccount.accountUuid == null or .cachedUsageUtilization.accountUuid == .oauthAccount.accountUuid)' "$f" >/dev/null 2>&1; then
        cache=$(jq -c --arg a "$acct" --argjson now "$now" '.cachedUsageUtilization as $c | $c.utilization as $u
          | {account:$a, vendor:"claude", five_hour:($u.five_hour.utilization // null), seven_day:($u.seven_day.utilization // null),
             five_resets:($u.five_hour.resets_at // null), seven_resets:($u.seven_day.resets_at // null),
             age_s:(if $c.fetchedAtMs then ($now - ($c.fetchedAtMs / 1000 | floor)) else null end), source:"claude cache"}' "$f")
      fi
      printf '%s\n%s\n' "$cache" "$live" | jq -cs --arg a "$acct" '
        if length == 0 then {account:$a, vendor:"claude", five_hour:null, seven_day:null,
                             source:"no usage yet (is this account signed in?)"}
        else sort_by(.age_s // 1e12) | .[0] end'
      ;;
    codex)
      local dir=${CODEX_HOME:-$HOME/.codex} last
      last=$(find "$dir/sessions" -name 'rollout-*.jsonl' -type f 2>/dev/null | sort | tail -1)
      if [ -n "$last" ] && grep -q rate_limits "$last" 2>/dev/null; then
        grep rate_limits "$last" | tail -1 | jq -c --arg a "$acct" --argjson now "$now" --arg m "$(holt_mtime "$last")" '
          [.. | objects | select(has("rate_limits")) | .rate_limits] | last as $r
          | {account:$a, vendor:"codex", five_hour:($r.primary.used_percent // null), seven_day:($r.secondary.used_percent // null),
             five_resets:($r.primary.resets_at // null), seven_resets:($r.secondary.resets_at // null),
             age_s:($now - ($m | tonumber)), source:"codex session log"}'
      else
        jq -cn --arg a "$acct" '{account:$a, vendor:"codex", five_hour:null, seven_day:null, source:"none yet"}'
      fi
      ;;
    agy)
      local raw
      if raw=$(agy usage --json 2>/dev/null) && [ -n "$raw" ]; then
        # agy reports what is LEFT (remaining_fraction 0-1) per model group and window ("5h", "weekly").
        # holt shows what is used; with several groups, the fullest one counts. Older shapes: used_percent.
        printf '%s' "$raw" | jq -c --arg a "$acct" '
          def fullest($w): [.. | objects | select(.window? == $w and (.remaining_fraction? | type) == "number")
              | {used: ((1 - .remaining_fraction) * 1000 | round / 10), resets: (.reset_time // null)}]
            | max_by([.used, .resets != null]);
          fullest("5h") as $f | fullest("weekly") as $s
          | [.. | objects | (.used_percent? // .usedPercent? // .percent_used? // .percentUsed? // empty) | numbers] as $p
          | {account:$a, vendor:"agy", five_hour:(if $f then $f.used else ($p | max) end), seven_day:$s.used,
             five_resets:$f.resets, seven_resets:$s.resets, age_s:0,
             source:(if $f or $s or ($p | length) > 0 then "agy usage" else "agy usage (unparsed)" end), raw:.}' 2>/dev/null ||
          jq -cn --arg a "$acct" '{account:$a, vendor:"agy", five_hour:null, seven_day:null, source:"agy usage (unparsed)"}'
      else
        jq -cn --arg a "$acct" '{account:$a, vendor:"agy", five_hour:null, seven_day:null, source:"agy usage failed (signed in? on macOS over SSH it needs the GUI tmux)"}'
      fi
      ;;
  esac
}

# The CLI's own error messages from a turn's events (any vendor), for a failed turn's report:
# "ERROR: The 'x' model is not supported ...". Nested JSON error bodies are unwrapped.
driver_errors() {
  jq -Rr 'fromjson? // empty
    | select(.type == "error" or .type == "turn.failed" or (.type == "result" and .is_error == true)
             or (.item?.type? == "error") or (.event == "result" and (.result.status? // "SUCCESS") != "SUCCESS"))
    | (if .event == "result" then .result | (.error.message? // .error // .message // ("agy: " + .status)) else
       .message // .error.message // .item.message // .result // empty end) | tostring
    | (fromjson? | .error.message // .message // tostring) // .' 2>/dev/null |
    awk 'NF && !seen[$0]++ { l[++n] = "ERROR: " $0 } END { for (i = n; i > 0 && i > n - 3; i--) print l[i] }'
}

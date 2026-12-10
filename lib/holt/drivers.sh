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
      + [ $e[] | select(.type == "result" and (.text | type) == "string") | .text ]
      + [ $e[] | select((.type == "assistant" or .type == "message" or .type == "agent_message")
                        and (.text | type) == "string") | .text ] )
    | last // ""' 2>/dev/null
}

# A short cost line for this turn: Claude reports dollars, Codex tokens.
driver_cost() {
  jq -Rrn '[inputs | fromjson?] as $e
    | ([ $e[] | select(.type == "result") | .total_cost_usd | numbers ] | add) as $usd
    | ([ $e[] | select(.type == "turn.completed") | (.usage.input_tokens // 0) + (.usage.output_tokens // 0) ] | add) as $tok
    | if $usd then "$" + (($usd * 100 | round) / 100 | tostring)
      elif $tok then ((($tok / 1000) | floor | tostring) + "k tok")
      else empty end' 2>/dev/null
}

# One JSON line: {account, vendor, five_hour, seven_day, five_resets, seven_resets, age_s, source}.
# Passive sources only: files the CLIs keep themselves, or the CLI's own usage command.
driver_usage() {
  local vendor=$1 acct=$2 f now
  now=$(holt_epoch)
  case $vendor in
    claude)
      if [ -n "${CLAUDE_CONFIG_DIR:-}" ]; then f="$CLAUDE_CONFIG_DIR/.claude.json"; else f="$HOME/.claude.json"; fi
      if [ -r "$f" ] && jq -e '.cachedUsageUtilization.utilization' "$f" >/dev/null 2>&1; then
        jq -c --arg a "$acct" --argjson now "$now" '.cachedUsageUtilization as $c | $c.utilization as $u
          | {account:$a, vendor:"claude", five_hour:($u.five_hour.utilization // null), seven_day:($u.seven_day.utilization // null),
             five_resets:($u.five_hour.resets_at // null), seven_resets:($u.seven_day.resets_at // null),
             age_s:(if $c.fetchedAtMs then ($now - ($c.fetchedAtMs / 1000 | floor)) else null end), source:"claude cache"}' "$f"
      else
        jq -cn --arg a "$acct" '{account:$a, vendor:"claude", five_hour:null, seven_day:null, source:"none yet (no session has run on this account)"}'
      fi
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
        printf '%s' "$raw" | jq -c --arg a "$acct" '
          [.. | objects | (.used_percent? // .usedPercent? // .percent_used? // .percentUsed? // empty) | numbers] as $p
          | {account:$a, vendor:"agy", five_hour:($p | max // null), seven_day:null, age_s:0, source:"agy usage", raw:.}' 2>/dev/null ||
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
             or (.item?.type? == "error"))
    | (.message // .error.message // .item.message // .result // empty) | tostring
    | (fromjson? | .error.message // .message // tostring) // .' 2>/dev/null |
    awk 'NF && !seen[$0]++ { l[++n] = "ERROR: " $0 } END { for (i = n; i > 0 && i > n - 3; i--) print l[i] }'
}

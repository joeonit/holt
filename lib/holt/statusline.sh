# holt statusline: Claude Code's status line. Shows which account a session runs on and how much
# of its 5-hour and 7-day limits it has used:
#    lead main  5h 30% · 7d 60%
# and records those numbers as the account's live usage, so `holt spawn` and `holt accounts` see
# every account's usage while any session on it is open, not only when Claude refreshes its cache.
#
# Set it up with `holt install --statusline` (settings.json: statusLine.command = "holt statusline",
# refreshInterval 30). Claude Code pipes the session's JSON on stdin; its rate_limits appear for
# Pro/Max accounts after the session's first reply.
#
# Inside tmux it draws nothing itself: it sets @holt_acct, @holt_role, @holt_5h and @holt_7d on its
# own pane, for a tmux theme to draw (docs/linux.md has a pill for the pane border and status bar).
# HOLT_STATUSLINE_INLINE=1 draws it in Claude as well.
# Outside tmux it prints the pill on the right (HOLT_STATUSLINE_ALIGN=left keeps it left). On
# Omarchy it uses the theme's colours; elsewhere plain ANSI colours.

cmd_statusline() {
  local in dir name acct five week f5 f7 live role
  in=$(cat)
  dir=$(basename "${CLAUDE_CONFIG_DIR:-$HOME/.claude}")
  case $dir in .claude) name=main ;; .claude-*) name=${dir#.claude-} ;; *) name=$dir ;; esac
  acct="claude:$name"

  # This session's numbers, and when the windows reset.
  read -r five week f5 f7 < <(printf '%s' "$in" | jq -r '.rate_limits as $r
    | [($r.five_hour.used_percentage // "-"), ($r.seven_day.used_percentage // "-"),
       ($r.five_hour.resets_at // "-"), ($r.seven_day.resets_at // "-")] | map(tostring) | join(" ")' 2>/dev/null)
  [ "${five:--}" = - ] && five=""; [ "${week:--}" = - ] && week=""
  if [ -n "$five$week" ]; then
    holt_live_merge "$acct" "$(jq -cn --arg f "$five" --arg w "$week" --arg f5 "$f5" --arg f7 "$f7" --argjson now "$(holt_epoch)" '
      def num: if . == "" or . == "-" then null else (tonumber? // null) end;
      {five_hour:($f | num), seven_day:($w | num), five_resets:($f5 | num // (if $f5 == "-" then null else $f5 end)),
       seven_resets:($f7 | num // (if $f7 == "-" then null else $f7 end)), at:$now, source:"statusline"}')"
  fi
  # Usage belongs to the account: show its merged numbers (the freshest any session on it has seen),
  # also before this session's first reply.
  live=$(holt_live_file "$acct")
  if [ -r "$live" ]; then
    read -r five week < <(jq -r '[(.five_hour // "-"), (.seven_day // "-")] | map(tostring) | join(" ")' "$live" 2>/dev/null)
    [ "${five:--}" = - ] && five=""; [ "${week:--}" = - ] && week=""
  fi
  five=${five%%.*}; week=${week%%.*}
  role=$(holt_account_role "$acct"); [ "$role" = both ] && role=""

  if [ -n "${TMUX_PANE:-}" ] && command -v tmux >/dev/null &&
    tmux set -p -t "$TMUX_PANE" @holt_acct "$name" \; set -p -t "$TMUX_PANE" @holt_role "$role" \; \
      set -p -t "$TMUX_PANE" @holt_5h "${five:-?}" \; set -p -t "$TMUX_PANE" @holt_7d "${week:-?}" 2>/dev/null; then
    [ "${HOLT_STATUSLINE_INLINE:-}" = 1 ] || return 0
  fi
  statusline_draw "${role:+$role }$name" "${five:-?}" "${week:-?}"
}

# The pill, in the Omarchy theme's colours when its palette files are there.
statusline_draw() { # label five week
  local label=$1 five=$2 week=$3 e=$'\e' k v theme pal=""
  local acc="" on="" sur="" dim="" fg="" red="" amber="" mode="" bg=""
  theme=$(cat "$HOME/.local/state/omarchy/current/theme.name" 2>/dev/null)
  pal=$(awk '$1 == "set" && $3 ~ /^@thm_/ { k = substr($3, 6); v = $4; gsub(/"/, "", v); print k, v }' \
    "$HOME/.local/state/omarchy/current/theme/tmux.conf" "$HOME/.config/tmux/themes/$theme.conf" 2>/dev/null)
  rgb() { case $1 in \#[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]) printf '%d;%d;%d' "0x${1:1:2}" "0x${1:3:2}" "0x${1:5:2}" ;; *) return 1 ;; esac; }
  while read -r k v; do
    case $k in
      accent) acc=$(rgb "$v") ;; on_accent) on=$(rgb "$v") ;; surface) sur=$(rgb "$v") ;;
      fg_dim) dim=$(rgb "$v") ;; fg) fg=$(rgb "$v") ;; red) red=$(rgb "$v") ;; yellow) amber=$(rgb "$v") ;;
      mode) mode=$v ;; bg) bg=$(rgb "$v") ;;
    esac
  done <<EOF
$pal
EOF
  # Light themes: dark text on the accent is too faint, so it uses the page background.
  [ "$mode" = light ] && [ -n "$bg" ] && on=$bg
  local amber_lvl=$(holt_cfg warn_amber 50) red_lvl=$(holt_cfg warn_red 80)
  level() { # pct plain|rgb -> colour for that level
    case $1 in '' | *[!0-9]*) [ "$2" = rgb ] && echo "38;2;$fg" || echo 0; return ;; esac
    if [ "$1" -ge "$red_lvl" ]; then [ "$2" = rgb ] && echo "38;2;${red:-$fg}" || echo 31
    elif [ "$1" -ge "$amber_lvl" ]; then [ "$2" = rgb ] && echo "38;2;${amber:-$fg}" || echo 33
    else [ "$2" = rgb ] && echo "38;2;$fg" || echo 0; fi
  }
  local L R out visible
  if [ -n "$acc" ] && [ -n "$on" ] && [ -n "$sur" ] && [ -n "$dim" ] && [ -n "$fg" ]; then
    L=$'\xee\x82\xb6'; R=$'\xee\x82\xb4'   # Nerd Font rounded caps U+E0B6 / U+E0B4
    visible="$L$label 5h $five% · 7d $week%$R"
    out="$e[38;2;${acc}m$L$e[48;2;${acc};38;2;${on};1m$label$e[22;48;2;${sur};38;2;${dim}m 5h $e[$(level "$five" rgb)m$five%$e[38;2;${dim}m · 7d $e[$(level "$week" rgb)m$week%$e[0;38;2;${sur}m$R$e[0m"
  else
    visible="$label  5h $five% · 7d $week%"
    out="$e[1m$label$e[0m  5h $e[$(level "$five" plain)m$five%$e[0m · 7d $e[$(level "$week" plain)m$week%$e[0m"
  fi
  # Right-aligned, like tmux's status-right, using the width Claude passes in COLUMNS. Measured on
  # Claude Code 2.1: it indents the line by 2 columns, cuts it past COLUMNS - 4 and trims leading
  # spaces, so the padding starts with a colour reset and the pill ends one column short.
  if [ "${HOLT_STATUSLINE_ALIGN:-right}" = right ]; then
    case ${COLUMNS:-} in '' | *[!0-9]*) ;; *)
      local pad n
      n=$(printf '%s' "$visible" | LC_ALL=C.UTF-8 wc -m | tr -d ' ')
      pad=$((COLUMNS - 5 - n))
      [ "$pad" -gt 0 ] && printf '\e[0m%*s' "$pad" '' ;;
    esac
  fi
  printf '%s\n' "$out"
}

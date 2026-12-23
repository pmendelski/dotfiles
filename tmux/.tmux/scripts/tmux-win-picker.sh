#!/usr/bin/env bash
# Tmux window picker: find a window by name, with a preview of its active pane.
# Designed to run inside a tmux display-popup.
#
# Usage: tmux-win-picker.sh [--all]
#   (none)  Windows of the current session, sorted by recent activity
#           (ctrl-s: by name).
#   --all   Windows of all sessions (sessions starting with _ are hidden), in
#           two views, switched by ctrl-t:
#           - sessions: one row per session (by name); the query matches
#             session names. right: drill into the session's windows (by
#             index; the query then matches those), left: back to sessions.
#           - all windows: one session:window row per window, as without
#             --all (ctrl-s: sort by recency or name).
#
# Every list is built once at startup (one tmux call) into files of a state
# dir, and each row carries the fzf actions its keys run in hidden fields, so
# switching views is a `cat` with no callback into this script.

fzf_bin="fzf"

scope=""
if [ "${1:-}" = "--all" ]; then
  scope="--all"
  shift
fi

# Outputs: activity_time TAB name TAB display TAB target TAB session
#          TAB window_index TAB is_current (1|0) TAB session_display
#   display: the flat row (session:name with --all)
#   session_display: the row in a drilled-into session (name without session)
_collect_windows() {
  if [ -n "$scope" ]; then
    list_args=(-a)
  else
    list_args=()
  fi
  # Window the finder was opened from: inside a popup tmux resolves this via the
  # popup's client ($TMUX_PANE is unset there, formats in the command are not expanded)
  current=$(tmux display-message -p '#{session_name}:#{window_index}.#{pane_index}' 2>/dev/null)
  window="${current##*:}"
  current="${current%:*}:${window%.*}"

  tmux list-windows "${list_args[@]}" \
    -F "#{window_activity}	#{session_name}	#{window_index}	#{window_name}	#{window_panes}	#{pane_current_command}	#{pane_current_path}" \
    2>/dev/null \
  | awk -F'\t' -v all="$scope" -v current="$current" -v cur_session="${current%:*}" -v home="$HOME" -v now="$(date +%s)" '
    function ago(t,    e) {
      e = now - t; if (e < 0) e = 0
      if (e < 60) return e "s"
      if (e < 3600) return int(e / 60) "m"
      if (e < 172800) return int(e / 3600) "h"
      return int(e / 86400) "d"
    }
    NF >= 7 {
      if (all != "" && substr($2, 1, 1) == "_") next
      n++
      act[n] = $1; session[n] = $2; widx[n] = $3; target[n] = $2 ":" $3; cmd[n] = $6
      tname[n] = $4
      if ($5 > 1) tname[n] = tname[n] " [" $5 "]"
      name[n] = (all != "") ? $2 ":" tname[n] : tname[n]
      path[n] = $7
      if (index(path[n], home) == 1) path[n] = "~" substr(path[n], length(home) + 1)
      if (length(name[n]) > nw) nw = length(name[n])
      if (length(tname[n]) > tw) tw = length(tname[n])
      if (length(cmd[n]) > cw) cw = length(cmd[n])
    }
    # Fixed-width columns first, then the name padded so the details line up
    END {
      for (i = 1; i <= n; i++) {
        # ▶ the window the finder was opened from, • another window of its session (--all)
        cur = (target[i] == current) ? 1 : 0
        marker = cur ? "▶" : (all != "" && session[i] == cur_session) ? "•" : " "
        printf "%s\t%s\t%s %3s %-*s  %-*s  %s\t%s\t%s\t%s\t%s\t%s %-*s  %-*s  %s\n", \
          act[i], name[i], marker, ago(act[i]), nw, name[i], cw, cmd[i], path[i], target[i], \
          session[i], widx[i], cur, cur ? "▶" : " ", tw, tname[i], cw, cmd[i], path[i]
      }
    }
  '
}

state=$(mktemp -d "${TMPDIR:-/tmp}/tmux-win-picker.XXXXXX") || exit 1
trap 'rm -rf "$state"' EXIT

_collect_windows > "$state/windows"
if [ ! -s "$state/windows" ]; then
  printf '\n  No windows found\n'
  sleep 2
  exit 0
fi

# fzf actions shared by rows. track-current (with --id-nth=3, the session
# field) keeps the cursor on the same session across the reload; the query is
# cleared first, or the old query would hide the tracked row. Actions after a
# tracked reload-sync are dropped, so it comes last (the load event untracks).
hint_common='C-/ layout  ╱  S-←↑↓→ scroll'
if [ -n "$scope" ]; then
  hdr_sessions="→: windows  ╱  ctrl-t: all windows  ╱  $hint_common"
  hdr_session="←: sessions  ╱  ctrl-t: all windows  ╱  $hint_common"
  hdr_all="ctrl-t: sessions  ╱  ctrl-s: sort  ╱  $hint_common"
  to_sessions="change-prompt(> )+change-header($hdr_sessions)+track-current+clear-query+reload-sync(cat '$state/sessions')"
  to_all="change-prompt(recent> )+change-header($hdr_all)+track-current+clear-query+reload-sync(cat '$state/all.recent')"
else
  hdr_all="ctrl-s: sort  ╱  $hint_common"
  to_sessions=""
  to_all=""
fi
to_recent="reload-sync(cat '$state/all.recent')+change-prompt(recent> )+first"
to_az="reload-sync(cat '$state/all.a-z')+change-prompt(a-z> )+first"

# Row fields: display TAB target TAB session, then the action of each key:
# right TAB left TAB ctrl-t TAB ctrl-s (empty: the key does nothing)

# Flat rows (all windows), sorted by recency / by name; ctrl-s flips between them
sort -t$'\t' -k1,1rn "$state/windows" \
  | awk -F'\t' -v OFS='\t' -v t="$to_sessions" -v s="$to_az" \
    '{ print $3, $4, $5, "forward-char", "backward-char", t, s }' > "$state/all.recent"
sort -t$'\t' -k2,2f "$state/windows" \
  | awk -F'\t' -v OFS='\t' -v t="$to_sessions" -v s="$to_recent" \
    '{ print $3, $4, $5, "forward-char", "backward-char", t, s }' > "$state/all.a-z"

if [ -n "$scope" ]; then
  # Sessions by name (▶ the one the finder was opened from), each with its
  # windows by index in w.<n>; right on a session row drills into w.<n>
  sort -t$'\t' -k5,5f -k5,5 -k6,6n "$state/windows" \
  | awk -F'\t' -v OFS='\t' -v dir="$state" -v hdr="$hdr_session" \
      -v back="$to_sessions" -v all="$to_all" '
    $5 != s {
      if (file != "") close(file)
      s = $5; n++; file = dir "/w." n
      name[n] = s
    }
    $7 { cur = n }
    { print $8, $4, $5, "forward-char", back, all, "" > file }
    END {
      if (file != "") close(file)
      for (i = 1; i <= n; i++) {
        # fzf runs this string as actions: a session name (from a directory or
        # branch) with ")+execute(...)" in it would run a command
        safe = name[i]; gsub(/[^A-Za-z0-9_@\/ -]/, "_", safe)
        drill = "reload-sync(cat '\''" dir "/w." i "'\'')+change-prompt(" safe "> )" \
          "+change-header(" hdr ")+clear-query+first"
        print ((i == cur) ? "▶" : " ") " " name[i], "=" name[i] ":", name[i], \
          drill, "backward-char", all, "" > (dir "/sessions")
      }
      # Row to start on: the session the finder was opened from
      print cur + 0 > (dir "/start")
    }
  '
  list="$state/sessions"
  prompt='> '
  header="$hdr_sessions"
  start_pos=$(cat "$state/start")
else
  list="$state/all.recent"
  prompt='recent> '
  header="$hdr_all"
  start_pos=0
fi

# --sync: rows are loaded before the start event, so pos() can land on them
start_opts=(--sync --bind='load:untrack-current')
[ "${start_pos:-0}" -gt 0 ] && start_opts+=(--bind="start:pos($start_pos)")

# Each key runs the action stored in its field of the row under the cursor
preview="$HOME/.tmux/scripts/tmux-pane-preview"
selected=$("$fzf_bin" < "$list" \
  --exact \
  --tiebreak=index \
  --delimiter=$'\t' \
  --with-nth=1 \
  --id-nth=3 \
  --prompt="$prompt" \
  --header="$header" \
  --color='header:italic' \
  --preview="\"$preview\" {2}" \
  --preview-window='right:60%:wrap' \
  --bind='right:transform(printf %s {4})' \
  --bind='left:transform(printf %s {5})' \
  --bind='ctrl-t:transform(printf %s {6})' \
  --bind='ctrl-s:transform(printf %s {7})' \
  --bind='ctrl-/:change-preview-window(down|hidden|right)' \
  --bind='shift-up:preview-up,shift-down:preview-down' \
  --bind="shift-left:transform(\"$preview\" --pan -20),shift-right:transform(\"$preview\" --pan 20)" \
  "${start_opts[@]}" \
  --ansi \
  --layout=reverse \
  --height=100%
) || exit 0

target=$(printf '%s' "$selected" | cut -f2)
[ -z "$target" ] && exit 0

tmux switch-client -t "$target" 2>/dev/null || tmux select-window -t "$target"

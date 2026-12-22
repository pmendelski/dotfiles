#!/usr/bin/env bash
# Tmux window picker: find a window by name, sorted by recent activity
# (newest first), with a preview of its active pane.
# Designed to run inside a tmux display-popup.
#
# Usage: tmux-win-picker.sh [--all] [--list-recent|--list-alpha]
#   --all          Windows of all sessions (sessions starting with _ are hidden),
#                  instead of the current session only.
#   --list-recent  Output display TAB target lines, sorted by recency.
#   --list-alpha   Output display TAB target lines, sorted alphabetically.

fzf_bin="fzf"
script="$0"

scope=""
if [ "${1:-}" = "--all" ]; then
  scope="--all"
  shift
fi

# Outputs: activity_time TAB name TAB display TAB target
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
      act[n] = $1; session[n] = $2; target[n] = $2 ":" $3; cmd[n] = $6
      name[n] = (all != "") ? $2 ":" $4 : $4
      if ($5 > 1) name[n] = name[n] " [" $5 "]"
      path[n] = $7
      if (index(path[n], home) == 1) path[n] = "~" substr(path[n], length(home) + 1)
      if (length(name[n]) > nw) nw = length(name[n])
      if (length(cmd[n]) > cw) cw = length(cmd[n])
    }
    # Fixed-width columns first, then the name padded so the details line up
    END {
      for (i = 1; i <= n; i++) {
        # ▶ the window the finder was opened from, • another window of its session (--all)
        marker = (target[i] == current) ? "▶" : (all != "" && session[i] == cur_session) ? "•" : " "
        printf "%s\t%s\t%s %3s %-*s  %-*s  %s\t%s\n", act[i], name[i], marker, ago(act[i]), \
          nw, name[i], cw, cmd[i], path[i], target[i]
      }
    }
  '
}

_list_recent() {
  _collect_windows | sort -t$'\t' -k1,1rn | cut -f3-
}

_list_alpha() {
  _collect_windows | sort -t$'\t' -k2,2f | cut -f3-
}

# For fzf transform(): switch to the next sort order; the prompt shows the current one
_sort_next() {
  if [ "${FZF_PROMPT:-}" = "a-z> " ]; then
    printf 'change-prompt(recent> )+reload("%s" %s --list-recent)\n' "$script" "$scope"
  else
    printf 'change-prompt(a-z> )+reload("%s" %s --list-alpha)\n' "$script" "$scope"
  fi
}

case "${1:-}" in
  --list-recent) _list_recent; exit ;;
  --list-alpha)  _list_alpha;  exit ;;
  --sort-next)   _sort_next;   exit ;;
esac

list=$(_list_recent)
if [ -z "$list" ]; then
  printf '\n  No windows found\n'
  sleep 2
  exit 0
fi

preview="$HOME/.tmux/scripts/tmux-pane-preview"
selected=$(printf '%s\n' "$list" | "$fzf_bin" \
  --exact \
  --tiebreak=index \
  --delimiter=$'\t' \
  --with-nth=1 \
  --prompt='recent> ' \
  --header='ctrl-s: sort  ╱  C-/ layout  ╱  S-←↑↓→ scroll' \
  --color='header:italic' \
  --preview="\"$preview\" {2}" \
  --preview-window='right:60%:wrap' \
  --bind='ctrl-/:change-preview-window(down|hidden|right)' \
  --bind='shift-up:preview-up,shift-down:preview-down' \
  --bind="shift-left:transform(\"$preview\" --pan -20),shift-right:transform(\"$preview\" --pan 20)" \
  --bind="ctrl-s:transform(\"$script\" $scope --sort-next)" \
  --ansi \
  --layout=reverse \
  --height=100%
) || exit 0

target=$(printf '%s' "$selected" | cut -f2)
[ -z "$target" ] && exit 0

tmux switch-client -t "$target" 2>/dev/null || tmux select-window -t "$target"

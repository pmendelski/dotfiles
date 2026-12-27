#!/usr/bin/env bash
# Shared presentation for tmux notifications and pane finders: every state is
# defined once here, so toasts, tab tints, the inbox, the AI finder and the
# jump keys stay consistent. Used by tmux-notify, tmux-attention-next,
# tmux-inbox and tmux-ai-panes.
#
# Source it:  . "$(dirname "${BASH_SOURCE[0]}")/tmux-ui.sh"
#
# Per-window state written by tmux-notify, cleared on visit (.tmux.conf hooks):
#   @attention       tab style, the toast tint ("bg=#1f3326"); set = unvisited
#   @attention_type  permission | failed | notice | done
#   @attention_at    epoch seconds of the event
#   @attention_msg   notification text
#   @attention_pane  pane the event came from
# Global: @notify_last_pane, the pane of the latest notification; @toast,
# @toast_window, @toast_id: the toast shown in status-right (tmux-notify).

UI_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# 256-color palette shared by tmux styles (colourN) and ANSI (38;5;N):
#   UI_TEXT toast and finder text, UI_DIM secondary text (locations, busy
#   state), UI_MUTED markers
# shellcheck disable=SC2034 # read by the scripts sourcing this file
UI_TEXT=250 UI_DIM=244 UI_MUTED=240

# ui_state <type>: sets UI_ICON UI_GLYPH UI_COLOUR UI_CHIP_BG UI_TIER
#   UI_ICON     toast emoji: 2 columns wide, without a variation selector
#               (⚠️/ℹ️ are 1 column to tmux but 2 in the terminal)
#   UI_GLYPH    single-width glyph for the inbox and finder, colored UI_COLOUR
#   UI_CHIP_BG  toast and tab background, a dark tint of UI_COLOUR (RGB; terminals
#               without it get the nearest 256 color)
#   UI_TIER     <prefix> A order, lowest first
# shellcheck disable=SC2034 # read by the scripts sourcing this file
ui_state() {
  case "$1" in
    permission) UI_ICON="❗" UI_GLYPH="!" UI_COLOUR=179 UI_CHIP_BG="#3a2c16" UI_TIER=0 ;;
    failed)     UI_ICON="❌" UI_GLYPH="✗" UI_COLOUR=203 UI_CHIP_BG="#3a1d20" UI_TIER=1 ;;
    done)       UI_ICON="✅" UI_GLYPH="✓" UI_COLOUR=114 UI_CHIP_BG="#1f3326" UI_TIER=3 ;;
    *)          UI_ICON="🔔" UI_GLYPH="•" UI_COLOUR=75 UI_CHIP_BG="#1b2a3d" UI_TIER=2 ;;
  esac
}

# The helpers below set REPLY instead of printing: the pickers call them several
# times per row, and a $(...) for each would be a process each.

# ui_ansi <colour> <text>: text in a 256-color ANSI color (for fzf --ansi)
ui_ansi() {
  printf -v REPLY '\e[38;5;%sm%s\e[0m' "$1" "$2"
}

# ui_glyph <type>: the state's glyph in ANSI colors
ui_glyph() {
  ui_state "$1"
  ui_ansi "$UI_COLOUR" "$UI_GLYPH"
}

# ui_label <WAIT|BUSY|IDLE>: AI agent state label, colored like the matching
# badge (WAIT = permission, IDLE = done, BUSY dim: nothing needed from you)
ui_label() {
  case "$1" in
    WAIT) ui_state permission; ui_ansi "$UI_COLOUR" "[WAIT]" ;;
    IDLE) ui_state "done"; ui_ansi "$UI_COLOUR" "[IDLE]" ;;
    BUSY) ui_ansi "$UI_DIM" "[BUSY]" ;;
    *)    REPLY='      ' ;;
  esac
}

# ui_ago <seconds>: 42s, 5m, 3h, 2d
ui_ago() {
  local -r s=$(( $1 < 0 ? 0 : $1 ))
  if   [ "$s" -lt 60 ];     then REPLY="${s}s"
  elif [ "$s" -lt 3600 ];   then REPLY="$(( s / 60 ))m"
  elif [ "$s" -lt 172800 ]; then REPLY="$(( s / 3600 ))h"
  else                           REPLY="$(( s / 86400 ))d"
  fi
}

# ui_fzf <header> [fzf args...]: the finders' common popup picker. Input lines
# are "display TAB target [TAB ...]"; the preview shows the target pane.
ui_fzf() {
  local -r header="$1" preview="$UI_DIR/tmux-pane-preview"
  shift
  fzf \
    --exact \
    --tiebreak=index \
    --delimiter=$'\t' \
    --with-nth=1 \
    --header="$header  ╱  C-/ layout  ╱  S-←↑↓→ scroll" \
    --color='header:italic' \
    --preview="\"$preview\" {2}" \
    --preview-window='right:60%:wrap' \
    --bind='ctrl-/:change-preview-window(down|hidden|right)' \
    --bind='shift-up:preview-up,shift-down:preview-down' \
    --bind="shift-left:transform(\"$preview\" --pan -20),shift-right:transform(\"$preview\" --pan 20)" \
    --ansi \
    --layout=reverse \
    --height=100% \
    "$@"
}

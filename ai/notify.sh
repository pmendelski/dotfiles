#!/bin/bash
# Usage: notify.sh <event_type> <message> [session_id] [app]
#   event_type: stop | notification | permission
#   message:    text to display/send
#   session_id: Claude session ID (used to check remote mode)
#   app:        notification title (default: Claude Code)
event_type="${1:-stop}"
message="${2:-Claude notification}"
session_id="${3:-}"
app="${4:-Claude Code}"

# icon: emoji for toasts, macOS and Telegram; all 2 columns wide, without a
#   variation selector (⚠️/ℹ️ are 1 column to tmux but 2 in the terminal)
# badge: single-width colored glyph for tabs and the AI finder
case "$event_type" in
stop)
  icon="✅"
  badge="#[fg=colour114]✓"
  chip_bg="#1f3326" # toast: dark tint of the badge color
  sound="Hero.aiff"
  ;;
notification)
  icon="🔔"
  badge="#[fg=colour075]•"
  chip_bg="#1b2a3d"
  sound="Ping.aiff"
  ;;
permission)
  icon="❗"
  badge="#[fg=colour179]!"
  chip_bg="#3a2c16"
  sound="Sosumi.aiff"
  ;;
*)
  icon="🔔"
  badge="#[fg=colour075]•"
  chip_bg="#1b2a3d"
  sound="Ping.aiff"
  ;;
esac

# Tmux: hooks inherit $TMUX_PANE from the pane the agent runs in
title="$app"
focused=0 # a terminal window showing tmux has OS focus
if [[ -n "$TMUX_PANE" ]] && command -v tmux >/dev/null 2>&1; then
  IFS=$'\t' read -r where window_id window_visible < <(
    tmux display-message -p -t "$TMUX_PANE" \
      '#{session_name}:#{window_name}	#{window_id}	#{&&:#{window_active},#{session_attached}}' 2>/dev/null
  )
  if [[ -n "$where" ]]; then
    title="$app · $where"
    # Toast on every client that isn't already showing this window: a quiet chip,
    # tinted per event (chip_bg), at the right end of the message line, not the
    # theme's warning-style message-style (kept for real tmux messages). Hex
    # tints need RGB; other terminals get the nearest 256 color. Messages paint
    # the whole line in message-style first and ignore fill=, so pad the left
    # with spaces in the terminal's own colors.
    # display-message expands formats (#{}, #[], #()): escape # in untrusted text
    text="${where}  ${message}"
    chip_width=$(( ${#text} + 5 )) # " <icon> <text> ", icon 2 columns
    toast="#[fg=colour250,bg=${chip_bg}] ${icon} ${text//#/##} "
    while IFS=$'\t' read -r client client_window client_flags client_width; do
      [[ ",$client_flags," == *,focused,* ]] && focused=1
      [[ "$client_window" == "$window_id" ]] && continue
      pad=$(( client_width - chip_width ))
      (( pad < 0 )) && pad=0
      # No -d: lasts display-time (.tmux.conf), like every other tmux message
      tmux display-message -c "$client" \
        "#[nobold,fg=terminal,bg=terminal]$(printf '%*s' "$pad" '')${toast}"
    done < <(tmux list-clients -F '#{client_name}	#{window_id}	#{client_flags}	#{client_width}' 2>/dev/null)
    # Badge in the status line until the window is visited (cleared by tmux hooks).
    # A colored single-width glyph: subtler than the emoji kept for notifications
    # @ai_attention_at orders the badges for tmux-ai-next (prefix A).
    [[ "$window_visible" == 1 ]] ||
      tmux set-option -w -t "$TMUX_PANE" @ai_attention "$badge" \; \
        set-option -w -t "$TMUX_PANE" @ai_attention_at "$(date +%s)" 2>/dev/null
  fi
fi

display="${icon} ${message}"

# Outside tmux: is the terminal the frontmost macOS app?
if [[ -z "$where" ]] && command -v lsappinfo >/dev/null 2>&1; then
  [[ "$(lsappinfo info -only bundleID "$(lsappinfo front)" 2>/dev/null)" == *com.mitchellh.ghostty* ]] && focused=1
fi

# Local notifications (skipped while the terminal is focused: tmux toast/badge suffice)
if [[ "$focused" == 0 ]]; then
  terminal-notifier -title "$title" -message "$display" -activate 'com.mitchellh.ghostty' 2>/dev/null
  afplay "/System/Library/Sounds/${sound}" 2>/dev/null
fi

# Telegram (only for sessions marked as remote)
token="${TELEGRAM_AI_BOT_TOKEN:-$TELEGRAM_BOT_TOKEN}"
chat="${TELEGRAM_AI_CHAT_ID:-$TELEGRAM_CHAT_ID}"
if [[ -n "$session_id" && -f "$HOME/.claude/remote-sessions/$session_id" ]] &&
  [[ -n "$token" && -n "$chat" ]]; then
  curl -s -X POST "https://api.telegram.org/bot${token}/sendMessage" \
    -d chat_id="${chat}" \
    -d text="${where:+$where: }$display" 2>/dev/null || true
fi

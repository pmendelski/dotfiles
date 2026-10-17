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

case "$event_type" in
stop)
  icon="✅"
  sound="Hero.aiff"
  ;;
notification)
  icon="ℹ️"
  sound="Ping.aiff"
  ;;
permission)
  icon="⚠️"
  sound="Sosumi.aiff"
  ;;
*)
  icon="ℹ️"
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
    # Toast on every client that isn't already showing this window.
    # display-message expands formats (#{}, #[], #()): escape # in untrusted text
    toast="${icon} ${where}: ${message}"
    toast="${toast//#/##}"
    while IFS=$'\t' read -r client client_window client_flags; do
      [[ ",$client_flags," == *,focused,* ]] && focused=1
      [[ "$client_window" == "$window_id" ]] && continue
      tmux display-message -c "$client" -d 4000 "$toast"
    done < <(tmux list-clients -F '#{client_name}	#{window_id}	#{client_flags}' 2>/dev/null)
    # Badge in the status line until the window is visited (cleared by tmux hooks)
    [[ "$window_visible" == 1 ]] ||
      tmux set-option -w -t "$TMUX_PANE" @ai_attention "$icon" 2>/dev/null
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

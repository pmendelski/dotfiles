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

# icon: emoji for macOS and Telegram (the tmux toast uses the same set, see
#   tmux-notify); tmux_type: tmux-notify event type (toast and tab tint)
case "$event_type" in
stop)
  icon="✅"
  tmux_type="done"
  sound="Hero.aiff"
  ;;
permission)
  icon="❗"
  tmux_type="permission"
  sound="Sosumi.aiff"
  ;;
*)
  icon="🔔"
  tmux_type="notice"
  sound="Ping.aiff"
  ;;
esac

# Tmux: hooks inherit $TMUX_PANE from the pane the agent runs in
title="$app"
focused=0 # a terminal window showing tmux has OS focus
if [[ -n "$TMUX_PANE" ]] && command -v tmux >/dev/null 2>&1; then
  where=$(tmux display-message -p -t "$TMUX_PANE" '#{session_name}:#{window_name}' 2>/dev/null)
  if [[ -n "$where" ]]; then
    title="$app · $where"
    [[ "$("$HOME/.tmux/scripts/tmux-notify" "$tmux_type" "$message" "$TMUX_PANE")" == focused ]] &&
      focused=1
  fi
fi

display="${icon} ${message}"

# Outside tmux: is the terminal the frontmost macOS app?
if [[ -z "$where" ]] && command -v lsappinfo >/dev/null 2>&1; then
  [[ "$(lsappinfo info -only bundleID "$(lsappinfo front)" 2>/dev/null)" == *com.mitchellh.ghostty* ]] && focused=1
fi

# Local notifications (skipped while the terminal is focused: tmux toast/tab tint suffice)
if [[ "$focused" == 0 ]]; then
  # A click opens the terminal and, for an agent in tmux, its pane
  click=()
  [[ -n "$where" ]] && click=(-execute "TMUX='$TMUX' '$HOME/.tmux/scripts/tmux-goto-pane' '$TMUX_PANE'")
  terminal-notifier -title "$title" -message "$display" -activate 'com.mitchellh.ghostty' \
    ${click[@]+"${click[@]}"} 2>/dev/null
  afplay "/System/Library/Sounds/${sound}" 2>/dev/null
fi

# Telegram (only for sessions marked as remote)
token="${TELEGRAM_AI_BOT_TOKEN:-$TELEGRAM_BOT_TOKEN}"
chat="${TELEGRAM_AI_CHAT_ID:-$TELEGRAM_CHAT_ID}"
if [[ -n "$session_id" && -f "$HOME/.claude/remote-sessions/$session_id" ]] &&
  [[ -n "$token" && -n "$chat" ]]; then
  curl -s -X POST "https://api.telegram.org/bot${token}/sendMessage" \
    --data-urlencode chat_id="${chat}" \
    --data-urlencode text="${where:+$where: }$display" 2>/dev/null || true
fi

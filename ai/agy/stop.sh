#!/bin/bash
# Antigravity CLI Stop hook: notify when a turn ends (skips user cancels).
# Stdout must be a JSON object; "{}" lets the agent stop.
reason=$(jq -r '.terminationReason // ""')
echo '{}'

case "$reason" in
USER_CANCELED) exit 0 ;;
NO_TOOL_CALL | TERMINAL_STEP_TYPE | "") msg='Task complete' ;;
*) msg="Stopped: $reason" ;;
esac
~/.dotfiles/ai/notify.sh stop "$msg" "" "Antigravity" >/dev/null 2>&1 &

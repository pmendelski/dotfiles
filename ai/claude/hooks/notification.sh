#!/bin/bash
input=$(cat)
msg=$(jq -r '.message // "Needs your attention"' <<< "$input")
session=$(jq -r '.session_id // ""' <<< "$input")

# Skip noisy or already-handled notifications
case "$msg" in
  *"waiting for your input"*) exit 0 ;;
  *"ermission"*)              exit 0 ;;
esac

~/.dotfiles/ai/notify.sh notification "$msg" "$session"

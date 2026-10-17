#!/bin/bash
session=$(jq -r '.session_id // ""')
~/.dotfiles/ai/notify.sh stop 'Task complete' "$session"

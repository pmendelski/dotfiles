#!/bin/bash
# Notify with the first line of prose in Claude's last reply, without markdown
input=$(cat)
session=$(jq -r '.session_id // ""' <<< "$input")
msg=$(jq -r '
  (.last_assistant_message // "") | tostring
  | gsub("(?s)```.*?(```|$)"; "")                   # code blocks
  | gsub("(?s)`★.*?`─+`"; "")                       # insight boxes
  | split("\n")
  | map(select(test("^\\s*\\|") | not)       # tables
      | gsub("!?\\[(?<text>[^\\]]*)\\]\\([^)]*\\)"; .text)
      | gsub("\\*\\*|__|`"; "")
      | sub("^\\s*(#+|>|[-*+]|[0-9]+\\.)\\s+"; "")
      | gsub("[[:cntrl:]]"; " ") | gsub("\\s+"; " ") | sub("^ "; "") | sub(" $"; "")
      | select(test("[[:alnum:]]")))
  | (.[0] // "Task complete")
  | if length > 160 then .[:159] + "…" else . end
' <<< "$input" 2>/dev/null)
~/.dotfiles/ai/notify.sh stop "${msg:-Task complete}" "$session"

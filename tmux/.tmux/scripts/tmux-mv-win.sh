#!/usr/bin/env bash
# Move the current window to an index. A taken index shifts the windows in
# between by one, instead of swapping the two.
# Usage: tmux-mv-win.sh <index>

index="${1:-}"
if ! [[ "$index" =~ ^[0-9]+$ ]]; then
  tmux display-message "Expected a window index"
  exit 0
fi

# Current index first, then every index of the session
{ read -r current; indexes=$(cat); } < <(tmux display-message -p '#I' \; list-windows -F '#I')
[ -n "$current" ] || exit 1

if ! grep -qx "$index" <<< "$indexes"; then
  exec tmux move-window -t "$index"
fi

# All swaps in one tmux call: one redraw, no process per step
step=+1
[ "$current" -le "$index" ] || step=-1
swaps=()
for i in $indexes; do
  if { [ "$i" -gt "$current" ] && [ "$i" -le "$index" ]; } ||
    { [ "$i" -lt "$current" ] && [ "$i" -ge "$index" ]; }; then
    swaps+=(swap-window -t "$step" \; select-window -t "$step" \;)
  fi
done
[ "${#swaps[@]}" -eq 0 ] || tmux "${swaps[@]}"

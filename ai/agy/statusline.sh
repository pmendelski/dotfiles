#!/usr/bin/env bash
# Antigravity CLI status line: dir git (left)  |  quota, ctx, model (right)
# Same layout as ai/claude/statusline.sh; agy's payload mirrors Claude's for
# cwd/model/context_window, but reports usage as per-model-family weekly
# quota buckets ("gemini-weekly", "3p-weekly" for third-party models).

input=$(cat)
# shellcheck source=../statusline-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../statusline-lib.sh"

DIM=$'\033[2m'

# ---------------------------------------------------------------------------
# Right side: quota buckets, then ctx and model
# ---------------------------------------------------------------------------
model=$(printf '%s' "$input" | jq -r '.model.display_name // .model.id // empty')
ctx_pct=$(printf '%s' "$input" | jq -r '.context_window.used_percentage // empty')

# Buckets of the active model's family, plus any other bucket already in use.
# Outputs: label used_pct reset_epoch (e.g. "gemini-7d 0.36 1792827918")
family=3p
case "$model" in [Gg]emini*) family=gemini ;; esac
buckets=$(printf '%s' "$input" | jq -r --arg fam "$family" --argjson now "$(date +%s)" '
  .quota // {} | to_entries | sort_by(.key)[]
  | (.key | split("-")) as [$f, $period]
  | ((1 - (.value.remaining_fraction // 1)) * 100) as $used
  | select($f == $fam or $used > 0)
  | ($period // "" | if . == "weekly" then "7d" elif . == "daily" then "1d" else . end) as $p
  | "\($f)\(if $p == "" then "" else "-" + $p end) \($used) \($now + (.value.reset_in_seconds // 0) | floor)"')

right=""
while read -r label used resets_at; do
  [ -n "$label" ] && append_right "$label" "" "$used" "$resets_at"
done <<< "$buckets"

[ -n "$ctx_pct" ] && [ -n "$right" ] && right="${right}${DIM} -${RESET}"
[ -n "$ctx_pct" ] && append_right "ctx" "" "$ctx_pct"
# "Gemini 3.8 Flash (High)" -> "gemini-3.8-flash"
model=$(printf '%s' "$model" | sed -e 's/ *(.*)$//' -e 's/ /-/g' | tr '[:upper:]' '[:lower:]')
[ -n "$model" ] && { [ -n "$right" ] && right="${right} "; right="${right}${GREY}${model}${RESET}"; }

# ---------------------------------------------------------------------------
# Left side: dir git
# ---------------------------------------------------------------------------
left=$(sl_left "$(printf '%s' "$input" | jq -r '.workspace.current_dir // .cwd // empty')")

# ---------------------------------------------------------------------------
# Assemble: dir git  -  usage
# ---------------------------------------------------------------------------
if [ -n "$right" ]; then
  printf '%s' "${left}${DIM} - ${RESET}${right}"
else
  printf '%s' "$left"
fi

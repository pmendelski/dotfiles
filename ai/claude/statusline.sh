#!/usr/bin/env bash
# Claude Code status line: dir git (left)  |  usage (right, color-coded)

input=$(cat)
# shellcheck source=../statusline-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../statusline-lib.sh"

DIM=$'\033[2m'
VIOLET=$'\033[38;5;147m'

# ---------------------------------------------------------------------------
# Right side: usage labels + colored percentages
# ---------------------------------------------------------------------------
five_pct=$(printf '%s'   "$input" | jq -r '.rate_limits.five_hour.used_percentage  // empty')
week_pct=$(printf '%s'   "$input" | jq -r '.rate_limits.seven_day.used_percentage  // empty')
five_reset=$(printf '%s' "$input" | jq -r '.rate_limits.five_hour.resets_at        // empty')
week_reset=$(printf '%s' "$input" | jq -r '.rate_limits.seven_day.resets_at        // empty')
ctx_pct=$(printf '%s'    "$input" | jq -r '.context_window.used_percentage         // empty')
model=$(printf '%s'      "$input" | jq -r '.model.id // empty' | sed 's/^claude-//')

# Rate limits aren't reported by Claude Code until the first API response.
# Cache the last known values so the statusline shows usage from the very
# first prompt (marked with "~" while stale).
cache_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/cache"
cache_file="$cache_dir/statusline-rate-limits"
five_stale=""
week_stale=""
if [ -n "$five_pct" ] && [ -n "$week_pct" ]; then
  mkdir -p "$cache_dir" 2>/dev/null
  printf '%s %s %s %s\n' "$five_pct" "$week_pct" \
    "${five_reset:-0}" "${week_reset:-0}" > "$cache_file" 2>/dev/null
elif [ -f "$cache_file" ]; then
  read -r cached_five cached_week cached_five_reset cached_week_reset < "$cache_file"
  # A cached value is only valid until its window resets. Past that, nothing
  # has been used in the new window yet, so show 0% (Claude Code drops an
  # expired window from its payload until the next API response).
  now=$(date +%s)
  if [ -z "$five_pct" ] && [ -n "$cached_five" ]; then
    five_stale="~"
    if [ "${cached_five_reset:-0}" -gt "$now" ]; then
      five_pct="$cached_five"; five_reset="$cached_five_reset"
    else
      five_pct=0
    fi
  fi
  if [ -z "$week_pct" ] && [ -n "$cached_week" ]; then
    week_stale="~"
    if [ "${cached_week_reset:-0}" -gt "$now" ]; then
      week_pct="$cached_week"; week_reset="$cached_week_reset"
    else
      week_pct=0
    fi
  fi
fi

right=""
[ -n "$five_pct" ] && append_right "5h"  "$five_stale" "$five_pct" "$five_reset"
[ -n "$week_pct" ] && append_right "7d"  "$week_stale" "$week_pct" "$week_reset"

# Paid credits (claude.ai extra usage) against the spend cap. Shown only while
# a plan window is exhausted, i.e. while requests are billed to credits.
# Claude Code doesn't pass this to the statusline, so it comes from the
# undocumented OAuth usage endpoint (the one /usage uses), refreshed in the
# background at most every 5 minutes; renders only ever read the cache.
credits_file="$cache_dir/statusline-credits"

# Claude Code OAuth access token: macOS Keychain, else the credentials file.
oauth_token() {
  local creds="" file="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/.credentials.json"
  command -v security >/dev/null 2>&1 \
    && creds=$(security find-generic-password -s 'Claude Code-credentials' -w 2>/dev/null)
  [ -z "$creds" ] && [ -r "$file" ] && creds=$(cat "$file")
  printf '%s' "$creds" | jq -r '.claudeAiOauth.accessToken // empty' 2>/dev/null
}

# Cache the spend as "used|limit|exponent|currency|percent" (minor units).
# Token goes via stdin (-H @-) so it never shows up in the process list.
refresh_credits() {
  local token
  token=$(oauth_token)
  [ -n "$token" ] || return 0
  printf 'Authorization: Bearer %s\n' "$token" \
    | curl -sf --max-time 5 -H @- -H 'anthropic-beta: oauth-2025-04-20' \
        https://api.anthropic.com/api/oauth/usage \
    | jq -r '.spend | select(.enabled == true)
        | [.used.amount_minor, .limit.amount_minor, .used.exponent, .used.currency, .percent]
        | map(. // "" | tostring) | join("|")' > "$credits_file.tmp" 2>/dev/null \
    && mv "$credits_file.tmp" "$credits_file"
}

if awk -v a="${five_pct:-0}" -v b="${week_pct:-0}" 'BEGIN { exit !(a >= 100 || b >= 100) }'; then
  if [ -z "$(find "$credits_file" -mmin -5 2>/dev/null)" ]; then
    # touch doubles as a lock: no parallel refreshes while one is in flight.
    # Detach stdio so Claude Code doesn't wait on the background job.
    mkdir -p "$cache_dir" 2>/dev/null && touch "$credits_file" 2>/dev/null
    refresh_credits </dev/null >/dev/null 2>&1 &
  fi
  # "|" not tab: IFS whitespace would collapse empty fields and shift the rest.
  IFS='|' read -r cr_used cr_limit cr_exp cr_cur cr_pct 2>/dev/null < "$credits_file"
  if [ -n "$cr_used" ] && [ -n "$cr_limit" ]; then
    case "$cr_cur" in
      EUR) cr_sym="€" ;; USD) cr_sym="\$" ;; GBP) cr_sym="£" ;; *) cr_sym="${cr_cur} " ;;
    esac
    # Minor units -> major; the cap drops its decimals when whole (€20, not €20.00)
    cr_text=$(awk -v u="$cr_used" -v l="$cr_limit" -v e="${cr_exp:-2}" -v s="$cr_sym" 'BEGIN {
      d = 10 ^ e
      printf "%s%.*f/", s, e, u / d
      if (l % d == 0) printf "%s%d", s, l / d; else printf "%s%.*f", s, e, l / d
    }')
    [ -n "$right" ] && right="${right} "
    right="${right}${GREY}cr:${RESET}$(pct_color "${cr_pct:-0}")${cr_text%/*}${GREY}/${cr_text#*/}${RESET}"
  fi
fi
# Separate session info (ctx, model) from account usage with the same " - "
# used between the left and right sides. append_right adds a plain space
# after a non-empty $right, so the separator goes in without its own spaces.
[ -n "$ctx_pct" ] && [ -n "$right" ] && right="${right}${DIM} -${RESET}"
[ -n "$ctx_pct"  ] && append_right "ctx" ""             "$ctx_pct"
[ -n "$model"    ] && { [ -n "$right" ] && right="${right} "; right="${right}${GREY}${model}${RESET}"; }

# Config dir indicator — shown only when not the default ~/.claude
claude_cfg="${CLAUDE_CONFIG_DIR:-}"
if [ -n "$claude_cfg" ] && [ "$claude_cfg" != "$HOME/.claude" ]; then
  cfg_suffix="${claude_cfg#"$HOME/.claude"}"
  if [ -n "$cfg_suffix" ]; then
    cfg_label="${VIOLET}[c${cfg_suffix}]${RESET}"
    [ -n "$right" ] && right="${right} ${cfg_label}" || right="$cfg_label"
  fi
fi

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

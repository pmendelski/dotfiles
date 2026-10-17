# shellcheck shell=bash
# Shared by the AI agent status lines (ai/claude, ai/agy): colors, percentage
# formatting and the "dir git" left side. Callers set $right before append_right.

RESET=$'\033[0m'
BLUE_BOLD=$'\033[1;34m'    # matches PS1 PWD color
MAGENTA_BOLD=$'\033[1;35m' # matches PS1 git color
GREEN=$'\033[32m'
YELLOW=$'\033[33m'
ORANGE=$'\033[38;5;208m'
RED=$'\033[31m'
GREY=$'\033[38;5;245m'

# Color escape for a percentage: green <60, yellow <85, orange <95, red >=95
pct_color() {
  local r
  r=$(printf '%.0f' "$1")
  if   [ "$r" -ge 95 ]; then printf '%s' "$RED"
  elif [ "$r" -ge 85 ]; then printf '%s' "$ORANGE"
  elif [ "$r" -ge 60 ]; then printf '%s' "$YELLOW"
  else                       printf '%s' "$GREEN"
  fi
}

color_pct() {
  printf '%s%.0f%%%s' "$(pct_color "$1")" "$1" "$RESET"
}

# Format a Unix epoch as local HH:MM, prefixed with DD.MM when more than 24h
# away; empty for junk or already-past times.
reset_time() {
  local epoch=$1 now fmt=+%H:%M
  case "$epoch" in '' | *[!0-9]*) return 0 ;; esac
  now=$(date +%s)
  [ "$epoch" -gt "$now" ] || return 0
  [ $((epoch - now)) -gt 86400 ] && fmt=+%d.%mT%H:%M
  # BSD date uses -r for epoch, GNU date uses -d @epoch (and -r for files)
  date -r "$epoch" "$fmt" 2>/dev/null || date -d "@$epoch" "$fmt" 2>/dev/null
}

# append_right <label> <stale-marker> <pct> [reset-epoch]
# The reset time is only worth screen space once the window is over half spent.
append_right() {
  local label=$1 stale=$2 pct=$3 reset=${4:-} at=""
  if [ -n "$reset" ] && [ "$(printf '%.0f' "$pct")" -gt 50 ]; then
    at=$(reset_time "$reset")
    [ -n "$at" ] && at="${GREY}@${at}${RESET}"
  fi
  [ -n "$right" ] && right="${right} "
  right="${right}${GREY}${stale}${label}:${RESET}$(color_pct "$pct")${at}"
}

# sl_left <cwd>: prints "dir git" (bold blue dir, matching PS1 PWD;
# bold magenta git, matching PS1 git color, no parens)
sl_left() {
  local cwd=$1 left
  [ -z "$cwd" ] && cwd="$(pwd)"

  home="$HOME"
  if   [ "$cwd" = "$home" ]; then pwd_display="~"
  elif [ "$cwd" = "/"     ]; then pwd_display="/"
  else
    short="$(dirname "$cwd" \
      | sed -e "s|/$||" -e "s|$home|~|" \
            -e "s|/\(.\)[^/]*/|/\1/|g"  \
            -e "s|/\(.\)[^/]*$|/\1|")/$(basename "$cwd")"
    pwd_display="$(printf '%s' "$short" \
      | sed -E 's|((/[^/]+){3,})((/[^/]+){3})$|...\3|')"
  fi

  left="${BLUE_BOLD}${pwd_display}${RESET}"

  # ---------------------------------------------------------------------------
  # Left side: git status (bold magenta, matching PS1 git color, no parens)
  # ---------------------------------------------------------------------------
  _skip_git=0
  if [ -n "${REMOTE_FS-}" ]; then
    _rem=":$REMOTE_FS:"
    while [ -n "$_rem" ] && [ "$_rem" != ":" ]; do
      _rem="${_rem#:}"
      _fs="${_rem%%:*}"
      _rem="${_rem#"$_fs"}"
      [ -z "$_fs" ] && continue
      _clean_fs="${_fs%/}"
      if [[ "$cwd" == "$_clean_fs" || "$cwd" == "$_clean_fs/"* ]]; then
        _skip_git=1
        break
      fi
    done
  fi

  if [ "$_skip_git" = 0 ] && command -v git >/dev/null 2>&1 \
      && git_out=$(git -C "$cwd" rev-parse --is-inside-work-tree --short HEAD 2>/dev/null); then
    inside=$(printf '%s' "$git_out" | awk 'NR==1')
    sha=$(printf '%s'    "$git_out" | awk 'NR==2')
    if [ "$inside" = "true" ]; then
      branch=$(git -C "$cwd" symbolic-ref --short HEAD 2>/dev/null) || branch="(${sha}...)"

      staged=0; unstaged=0; untracked=0
      while IFS= read -r line; do
        x="${line:0:1}"; y="${line:1:1}"
        if [ "$x" = "?" ] && [ "$y" = "?" ]; then untracked=1
        else
          [ "$x" != " " ]                    && staged=1
          [ "$y" != " " ] && [ "$y" != "?" ] && unstaged=1
        fi
      done < <(git -C "$cwd" status --porcelain=v1 -unormal 2>/dev/null)

      dirty=""
      [ "$staged"    = 1 ] && dirty="${dirty}+"
      [ "$unstaged"  = 1 ] && dirty="${dirty}*"
      [ "$untracked" = 1 ] && dirty="${dirty}%"

      count=$(git -C "$cwd" rev-list --count --left-right "@{upstream}...HEAD" 2>/dev/null || true)
      upstream=""
      case "$count" in
        "0	0") ;;
        "0	"*) upstream=" u+${count#0	}" ;;
        *"	0") upstream=" u-${count%	0}" ;;
        ?*)     upstream=" u+${count#*	}-${count%	*}" ;;
      esac

      stash=""
      sc=$(git -C "$cwd" rev-list --walk-reflogs --count refs/stash 2>/dev/null || true)
      [ -n "$sc" ] && [ "$sc" -gt 0 ] && stash=" s${sc}"

      git_info="${branch}${dirty}${stash}${upstream}"
      left="${left} ${MAGENTA_BOLD}${git_info}${RESET}"
    fi
  fi

  printf '%s' "$left"
}

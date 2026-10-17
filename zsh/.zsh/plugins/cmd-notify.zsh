#!/bin/zsh
# Tmux toast + tab tint when a command finishes in a pane you are not looking
# at (another window or session): ✅ on success, ❌ with the exit code otherwise.
# No duration threshold: a command that ends while you watch notifies nobody
# (tmux-notify skips visible windows), so interactive tools (vim, less) never do.
# Skipped:
#   - exit 130 / 143 / 148 (Ctrl-C, kill, Ctrl-Z): you already know
#   - commands whose first word is in $TMUX_CMD_NOTIFY_IGNORE (default: tmux),
#     e.g. `tmux switch-client` ends "elsewhere" by design

[ -n "$ZSH_VERSION" ] && [ -n "$TMUX" ] || return 0
zmodload -F zsh/datetime p:EPOCHSECONDS

__cmdNotifyPreExec() {
  __CMD_NOTIFY_CMD="$1"
  __CMD_NOTIFY_START=$EPOCHSECONDS
}

# 42s, 3m05s, 1h02m
__cmdNotifyDuration() {
  local -r s=$1
  if (( s < 60 )); then
    print -r -- "${s}s"
  elif (( s < 3600 )); then
    printf '%dm%02ds\n' $(( s / 60 )) $(( s % 60 ))
  else
    printf '%dh%02dm\n' $(( s / 3600 )) $(( s % 3600 / 60 ))
  fi
}

__cmdNotifyPreCmd() {
  local -r exit=$?
  [ -n "${__CMD_NOTIFY_CMD-}" ] || return $exit
  local cmd="$__CMD_NOTIFY_CMD"
  local -r took="$(__cmdNotifyDuration $(( EPOCHSECONDS - __CMD_NOTIFY_START )))"
  unset __CMD_NOTIFY_CMD __CMD_NOTIFY_START

  case $exit in 130 | 143 | 148) return $exit ;; esac
  local -r word="${${(z)cmd}[1]}"
  [[ " ${TMUX_CMD_NOTIFY_IGNORE:-tmux} " == *" $word "* ]] && return $exit

  cmd="${cmd%%$'\n'*}"
  (( ${#cmd} > 60 )) && cmd="${cmd[1,59]}…"
  if (( exit == 0 )); then
    "$HOME/.bash/scripts/tmux-notify" done "$cmd · $took" "$TMUX_PANE" &>/dev/null &!
  else
    "$HOME/.bash/scripts/tmux-notify" failed "$cmd · exit $exit · $took" "$TMUX_PANE" &>/dev/null &!
  fi
  return $exit
}

autoload -U add-zsh-hook
add-zsh-hook preexec __cmdNotifyPreExec
# First in precmd_functions: only there $? is still the command's exit status
precmd_functions=(__cmdNotifyPreCmd ${precmd_functions:#__cmdNotifyPreCmd})

#!/bin/zsh

# Ctrl-R is left free for atuin in bash/.bash/plugins/fzf.sh
if [[ $- == *i* ]] && command -v atuin &>/dev/null; then
  eval "$(atuin init zsh)"
fi

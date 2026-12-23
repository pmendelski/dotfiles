#!/usr/bin/env bash

# Ctrl-R is left free for atuin in fzf.sh
if [ -n "$BASH_VERSION" ] && [[ $- == *i* ]] && command -v atuin &>/dev/null; then
  eval "$(atuin init bash)"
fi

#!/bin/zsh

# https://github.com/zsh-users/zsh-syntax-highlighting
# Requested by index.zsh, the plugin loop and fzf.zsh (load order); load it once
(( ${+ZSH_HIGHLIGHT_VERSION} )) && return
source $ZSH_DIR/deps/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh

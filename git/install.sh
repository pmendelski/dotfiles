#!/usr/bin/env bash
set -euf -o pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && echo "$PWD")" || exit 1
readonly DIR
source "$DIR/../bash/.bash/util/terminal.sh"

initFile() {
  local -r file="git/_$1"
  local -r target="$HOME/.$1"
  if [ ! -f "$target" ]; then
    cp "$file" "$target"
    printSuccess "Created: ~/.$1"
  else
    printInfo "File already exists. Skipping: ~/.$1"
  fi
}

# Hooks of this repository only
installHook() {
  local gitdir
  gitdir="$(git -C "$DIR" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 0
  local -r file="$DIR/hooks/$1"
  local -r target="$gitdir/hooks/$1"
  if [ "$(readlink "$target")" = "$file" ]; then
    printInfo "Git hook already installed. Skipping: $1"
  elif [ -e "$target" ]; then
    printWarn "Another git hook exists. Skipping: $target"
  else
    mkdir -p "$gitdir/hooks"
    ln -fs "$file" "$target"
    printSuccess "Installed git hook: $1"
  fi
}

initFile "gitconfig"
installHook "pre-commit"

printSuccess "Installed: git"

#!/usr/bin/env bash
set -euf -o pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && echo "$PWD")" || exit 1
readonly DIR
source "$DIR/../../bash/.bash/util/terminal.sh"

# Antigravity CLI global hooks: agy reads them from the shared Gemini config dir
file="$HOME/.dotfiles/ai/agy/hooks.json"
target="$HOME/.gemini/config/hooks.json"
if [ "$file" -ef "$target" ]; then
  printInfo "Symlink already exists: $file"
else
  if [ -f "$target" ] || [ -L "$target" ]; then
    mv "$target" "$target.bak"
    printInfo "File already exists. Created backup: ${target//$HOME/\~}.bak"
  else
    mkdir -p "$(dirname "$target")"
  fi
  ln -s "$file" "$target"
  printSuccess "Symlink: ${target//${HOME}/\~} → ${file//$HOME/\~}"
fi

printSuccess "Installed: agy"

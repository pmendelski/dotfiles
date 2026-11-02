#!/usr/bin/env bash
set -euf -o pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && echo "$PWD")" || exit 1
readonly DIR
source "$DIR/../../bash/.bash/util/terminal.sh"

linkFile() {
  local -r file="$HOME/.dotfiles/ai/claude/$2"
  local -r target="$1/$2"
  if [ "$file" -ef "$target" ]; then
    printInfo "Symlink already exists: $file"
    return 0
  fi
  if [ -f "$target" ] || [ -L "$target" ]; then
    if [ -f "$target.bak" ] || [ -L "$target.bak" ]; then
      rm "$target.bak"
    fi
    mv "$target" "$target.bak"
    printInfo "File already exists. Created backup: ${target//$HOME/\~}.bak"
  else
    mkdir -p "$(dirname "$target")"
  fi
  ln -s "$file" "$target"
  printSuccess "Symlink: ${target//${HOME}/\~} → ${file//$HOME/\~}"
}

linkDir() {
  local -r file="$HOME/.dotfiles/ai/claude/$2"
  local -r target="$1/$2"
  if [ "$file" -ef "$target" ]; then
    printInfo "Symlink already exists: $file"
    return 0
  fi
  if [ -d "$target" ] || [ -L "$target" ]; then
    if [ -f "$target.bak" ] || [ -L "$target.bak" ]; then
      rm -r "$target.bak"
    fi
    mv "$target" "$target.bak"
    printInfo "Dir already exists. Created backup: ${target//$HOME/\~}.bak"
  else
    mkdir -p "$(dirname "$target")"
  fi
  ln -s "$file" "$target"
  printSuccess "Symlink: ${target//${HOME}/\~} → ${file//$HOME/\~}"
}

# Share config across accounts: ~/.claude plus any existing ~/.claudeN (see claude.sh -u N)
set +f
dirs=("$HOME/.claude" "$HOME"/.claude[0-9]*)
set -f
for dir in "${dirs[@]}"; do
  [ "$dir" = "$HOME/.claude" ] || [ -d "$dir" ] || continue
  linkFile "$dir" "settings.json"
  linkFile "$dir" "CLAUDE.md"
  linkDir "$dir" "hooks"
  linkDir "$dir" "themes"
done

printSuccess "Installed: claude"

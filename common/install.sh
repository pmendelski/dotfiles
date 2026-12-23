#!/usr/bin/env bash
set -euf -o pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && echo "$PWD")" || exit 1
readonly DIR
source "$DIR/../bash/.bash/util/terminal.sh"
source "$DIR/../bash/.bash/plugins/systype.sh"

linkFile() {
  local -r file="$HOME/.dotfiles/common/$1"
  local -r target="$2"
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

linkFile "atuin.toml" "$HOME/.config/atuin/config.toml"
linkFile "bat.conf" "$HOME/.config/bat/config"
linkFile "ranger.conf" "$HOME/.config/ranger/rc.conf"
linkFile "ghostty.conf" "$HOME/.config/ghostty/config"
linkFile "lazygit.yml" "$HOME/.config/lazygit/config.yml"
linkFile "yazi.toml" "$HOME/.config/yazi/yazi.toml"
linkFile "yazi-theme.toml" "$HOME/.config/yazi/theme.toml"

if [ "$SYSTYPE" == "macos" ]; then
  linkFile "lazygit.yml" "$HOME/Library/Application Support/lazygit/config.yml"
fi

printSuccess "Installed: common"

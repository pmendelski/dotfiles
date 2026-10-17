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

# Status line: agy's settings.json also holds machine-specific state (trusted
# workspaces), so set just the statusLine key instead of linking the file
settings="$HOME/.gemini/antigravity-cli/settings.json"
statusline='{"type": "command", "command": "~/.dotfiles/ai/agy/statusline.sh"}'
if ! command -v jq >/dev/null 2>&1; then
  printWarn "jq not found, skipped agy status line config"
elif [ -f "$settings" ] && ! jq -e . "$settings" >/dev/null 2>&1; then
  printWarn "Malformed ${settings//$HOME/\~}, skipped agy status line config"
elif [ -f "$settings" ] && jq -e --argjson sl "$statusline" '.statusLine == $sl' "$settings" >/dev/null; then
  printInfo "Status line already configured: ${settings//$HOME/\~}"
else
  mkdir -p "$(dirname "$settings")"
  [ -f "$settings" ] || echo '{}' > "$settings"
  jq --argjson sl "$statusline" '.statusLine = $sl' "$settings" > "$settings.tmp" &&
    mv "$settings.tmp" "$settings"
  printSuccess "Status line: ${settings//$HOME/\~} → ~/.dotfiles/ai/agy/statusline.sh"
fi

printSuccess "Installed: agy"

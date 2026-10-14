#!/usr/bin/env bash
set -euf -o pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && echo "$PWD")" || exit 1
readonly DIR

echo -e "\n>>> Copy template files"
cp "$DIR/templates/"* "$HOME/Templates/"

echo -e "\n>>> Copy template files"
rm -r "$HOME/.local/share/nautilus/scripts"
ln -fs "$DIR/nautilus" "$HOME/.local/share/nautilus/scripts"

echo -e "\n>>> Set ZSH as default shell"
chsh -s "$(which zsh)"

# Install One Dark and One Light terminal colorscheme
# bash -c "$(curl -fsSL https://raw.githubusercontent.com/denysdovhan/gnome-terminal-one/master/one-dark.sh)"
# bash -c "$(curl -fsSL https://raw.githubusercontent.com/denysdovhan/gnome-terminal-one/master/one-light.sh)"

# Create ssh key
if [ ! -f ~/.ssh/config ]; then
  echo -e "\n >>> Generating initial ssh key"
  eval "$(ssh-agent -s)"
  ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519
  ssh-add ~/.ssh/id_ed25519
  {
    echo "Host *"
    echo "  IgnoreUnknown UseKeychain"
    echo "  AddKeysToAgent yes"
    echo "  UseKeychain yes"
    echo "  IdentityFile ~/.ssh/id_ed25519"
  } >~/.ssh/config

  if command -v xclip &>/dev/null; then
    xclip -selection clipboard <~/.ssh/id_ed25519.pub
    echo "New SSH key is in the clipboard. Register the key on https://github.com/settings/keys"
    echo "Remember to setup commit signing with: ssh-setup-git-signing id_ed25519"
  fi
fi

#!/usr/bin/env bash

# Load SSH keys whose passphrases are stored in macOS Keychain.
# Uses Apple's ssh-add explicitly - Homebrew's openssh has no Keychain support.
# Only when the agent holds no keys: loading takes over a second, listing is instant.
if [[ "$OSTYPE" == darwin* ]] && [ -n "$SSH_AUTH_SOCK" ] && [ -x /usr/bin/ssh-add ] &&
  ! /usr/bin/ssh-add -l &>/dev/null; then
  /usr/bin/ssh-add --apple-load-keychain -q 2>/dev/null
fi

_SSH_DEFAULT_KEY="id_ed25519"

ssh-generate-default-key() {
  local -r email="${1:?Expected email}"
  ssh-keygen -t ed25519 -f "$HOME/.ssh/$_SSH_DEFAULT_KEY" -C "$email"
  eval "$(ssh-agent -s)"
  ssh-add "$HOME/.ssh/$_SSH_DEFAULT_KEY"
  ssh-setup-git-signing "$_SSH_DEFAULT_KEY"
}

# Store key passphrase in macOS Keychain, so shells can load it into the agent
ssh-keychain-add() {
  local -r key="${1:?Expected key name}"
  if [ -x /usr/bin/ssh-add ] && [[ "$OSTYPE" == darwin* ]]; then
    /usr/bin/ssh-add --apple-use-keychain "$HOME/.ssh/$key"
  else
    ssh-add "$HOME/.ssh/$key"
  fi
}

# Use SSH key to sign git commits (gpg.format=ssh in .gitconfig_base)
ssh-setup-git-signing() {
  local -r key="${1:-$_SSH_DEFAULT_KEY}"
  local -r config="${2:-$HOME/.gitconfig}"
  local -r pub="$HOME/.ssh/$key.pub"
  local -r signers="$HOME/.ssh/allowed_signers"
  local email blob
  if [ ! -f "$pub" ]; then
    echo "Missing public key: $pub" >&2
    return 1
  fi
  git config --file "$config" user.signingkey "$pub"
  email="$(git config --file "$config" user.email)"
  blob="$(awk '{print $2}' "$pub")"
  if [ -n "$email" ] && ! grep -qF "$blob" "$signers" 2>/dev/null; then
    echo "$email $(awk '{print $1, $2}' "$pub")" >>"$signers"
  fi
  ssh-keychain-add "$key"
  clipcopy "$pub"
  echo "Signing key set in: $config"
  echo "Public key copied. Register it on: https://github.com/settings/ssh/new"
  echo "  - Key type: Signing Key (NOT Authentication Key - same key must be added separately)"
  echo "  - Use the GitHub account that matches: $email"
}

ssh-show-default-key() {
  ssh-show-key "$_SSH_DEFAULT_KEY"
}

ssh-show-default-key-hex() {
  ssh-show-key-hex "$_SSH_DEFAULT_KEY"
}

ssh-show-key() {
  cat "$HOME/.ssh/${1:?Expected key name}.pub"
}

ssh-show-key-hex() {
  awk '{print $2}' "$HOME/.ssh/${1:?Expected key name}.pub" | base64 -d | md5sum | sed 's/../&:/g; s/: .*$//'
}

ssh-generate-key() {
  local -r email="${1:?Expected email}"
  ssh-keygen -t ed25519 -f "$HOME/.ssh/id_$email"
  ssh-add "$HOME/.ssh/id_$email"
}

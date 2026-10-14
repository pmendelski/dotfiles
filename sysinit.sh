#!/usr/bin/env bash
# shellcheck disable=SC2012
set -euf -o pipefail

if [ "$(bash --version | grep -o -E '[0-9]+' | head -n 1)" -lt 4 ]; then
  echo "Script requires Bash at least v4. Got bash version: $(bash --version)"
  exit 1
fi

# Constant values
INIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && echo "$PWD")/_sysinit" || exit 1
readonly INIT_DIR

# Make sure we're in the init directory
cd "$INIT_DIR"

init() {
  local system="$1"
  if [ -z "$system" ] || [ ! -d "$INIT_DIR/$system" ]; then
    echo "Expected system as a parameter."
    echo "  Example: sysinit.sh ubuntu-server"
    echo "  Available system inits: $(ls "$INIT_DIR" | tr '\n' ' ')"
    exit 1
  fi
  cd "$INIT_DIR/$system"
  echo "Initializing system: $system"
  bash "./init.sh" &&
    echo -e "\n\nSUCCESS: System initalized successfuly" ||
    echo -e "\n\nFAILURE: Initalizion failure"
}

init "${1:-<none>}"

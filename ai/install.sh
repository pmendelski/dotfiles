#!/usr/bin/env bash
set -euf -o pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && echo "$PWD")" || exit 1
readonly DIR

# One install per agent CLI; each links its own config
"$DIR/claude/install.sh"
"$DIR/agy/install.sh"

#!/usr/bin/env bash

function gerrit-init() {
  local host="${1:-$GERRIT_HOST}"
  if [ -z "$host" ]; then
    echo "Expected gerrit host as command argument or env variable GERRIT_HOST" >&2
    return 1
  fi
  local gitdir
  if ! gitdir="$(git rev-parse --git-dir 2>/dev/null)"; then
    echo "Not in a git repository" >&2
    return 1
  fi
  echo "Using gerrit host: $host"
  mkdir -p "$gitdir/hooks"
  if ! curl -fsSLo "$gitdir/hooks/commit-msg" "$host/tools/hooks/commit-msg"; then
    echo "Could not download the commit-msg hook" >&2
    return 1
  fi
  chmod u+x "$gitdir/hooks/commit-msg"
  echo "Gerrit repo initialized"
}

#!/usr/bin/env bash
# Lint the repository. Runs every check, then prints a summary.
# Usage: ./check.sh [shell|aliases|lua|secrets|staged]...   (default: all but staged)
# staged: secrets in staged changes only, for the pre-commit hook (git/hooks/pre-commit)
# A missing linter skips its check locally and fails it in CI ($CI is set by GitHub Actions).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && echo "$PWD")" || exit 1
readonly ROOT
declare -r ALIASES_FILE="git/.gitconfig_aliases"
declare -a RESULTS=()
FAILED=""

# Paths never linted: third party code and generated files
findFiles() {
  find . \
    -path ./.git -prune -o \
    -path ./.install -prune -o \
    -path '*/deps' -prune -o \
    -path '*/plugins' -prune -o \
    -path '*/tmp' -prune -o \
    -path '*/.luarocks' -prune -o \
    -path './_init/*/templates' -prune -o \
    -type f "$@" -print0
}

# *.sh files and extensionless files with a sh/bash shebang (e.g. scripts/git-tree)
shellFiles() {
  local file
  while IFS= read -r -d '' file; do
    case "${file##*/}" in
    *.sh) printf '%s\0' "$file" ;;
    *.*) ;;
    *) head -n 1 "$file" 2>/dev/null | grep -qE '^#!.*[/ ](ba|da)?sh([[:space:]]|$)' &&
      printf '%s\0' "$file" ;;
    esac
  done < <(findFiles)
}

hasCommand() {
  local -r name="$1"
  command -v "$name" &>/dev/null && return 0
  if [ -n "${CI:-}" ]; then
    echo "Missing command: $name"
    record "$2" "FAILED (missing $name)"
  else
    echo "Missing command: $name. Skipping."
    record "$2" "SKIPPED (missing $name)"
  fi
  return 1
}

record() {
  RESULTS+=("$(printf '%-8s %s' "$1" "$2")")
  case "$2" in
  FAILED*) FAILED=1 ;;
  esac
}

runCheck() {
  local -r name="$1"
  shift
  if "$@"; then
    record "$name" "passed"
  else
    record "$name" "FAILED"
  fi
}

checkShell() {
  echo -e "\n>>> ShellCheck: shell scripts"
  hasCommand shellcheck shell || return 0
  local -a files=()
  local file
  while IFS= read -r -d '' file; do
    files+=("$file")
  done < <(shellFiles)
  echo "Files: ${#files[@]}"
  # Empty "${files[@]}" is an unbound variable error in bash 3.2 (macOS)
  [ "${#files[@]}" -gt 0 ] || { record shell "passed (no files)"; return 0; }
  runCheck shell shellcheck "${files[@]}"
}

# Shell aliases (`!...`) hide shell code in a gitconfig string. Lint each one as sh,
# the shell git runs them with. SC2119/SC2120: git appends the arguments to `f`.
lintAliases() {
  local -r dir="$(mktemp -d)"
  local name body status
  while read -r name body; do
    case "$body" in
    '!'*) printf '#!/bin/sh\n%s\n' "${body#!}" >"$dir/$name.sh" ;;
    esac
  done < <(git config --file "$ALIASES_FILE" --get-regexp '^alias\.')
  echo "Aliases: $(find "$dir" -name '*.sh' | wc -l | tr -d ' ')"
  (cd "$dir" && shellcheck --shell=sh --exclude=SC2119,SC2120 ./*.sh)
  status=$?
  rm -rf "$dir"
  return "$status"
}

checkAliases() {
  echo -e "\n>>> ShellCheck: git aliases in $ALIASES_FILE"
  hasCommand shellcheck aliases || return 0
  hasCommand git aliases || return 0
  runCheck aliases lintAliases
}

checkLua() {
  echo -e "\n>>> Luacheck"
  hasCommand luacheck lua || return 0
  local -a files=()
  local file
  while IFS= read -r -d '' file; do
    files+=("$file")
  done < <(findFiles -name '*.lua')
  echo "Files: ${#files[@]}"
  [ "${#files[@]}" -gt 0 ] || { record lua "passed (no files)"; return 0; }
  runCheck lua luacheck "${files[@]}" --globals vim LazyVim Snacks
}

# Secrets in the lines added by a git command (log -p or diff). Reading a diff instead of
# files covers history, and leaves out ignored files. Nothing is sent to validate the secrets.
scanSecrets() {
  git "$@" --no-color --no-ext-diff --no-textconv --src-prefix=a/ --dst-prefix=b/ |
    betterleaks stdin --git-diff --redact --no-banner --log-level=warn --ignore-file=.betterleaksignore
}

scanHistory() {
  local status=0
  scanSecrets log -p -m HEAD || status=1
  scanSecrets diff HEAD || status=1
  return "$status"
}

checkSecrets() {
  echo -e "\n>>> Betterleaks: history and uncommitted changes"
  hasCommand betterleaks secrets || return 0
  runCheck secrets scanHistory
}

checkStaged() {
  echo -e "\n>>> Betterleaks: staged changes"
  hasCommand betterleaks staged || return 0
  runCheck staged scanSecrets diff --cached
}

main() {
  cd "$ROOT" || exit 1
  local -a checks=("$@")
  [ "${#checks[@]}" -gt 0 ] || checks=(shell aliases lua secrets)
  local check
  for check in "${checks[@]}"; do
    case "$check" in
    shell) checkShell ;;
    aliases) checkAliases ;;
    lua) checkLua ;;
    secrets) checkSecrets ;;
    staged) checkStaged ;;
    *)
      echo "Unknown check: $check. Available: shell aliases lua secrets staged" >&2
      exit 2
      ;;
    esac
  done
  echo -e "\n>>> Summary"
  printf '%s\n' "${RESULTS[@]}"
  [ -z "$FAILED" ]
}

main "$@"

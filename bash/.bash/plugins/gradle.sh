#!/usr/bin/env bash

# Usage: gradle-wrapper-update [--force] [version]  (--force: recreate the wrapper files)
function gradle-wrapper-update() {
  local force=""
  if [ "$1" = "--force" ]; then
    force=1
    shift
  fi
  local version="$1"
  if [ -z "$version" ]; then
    version="$(curl -s "https://services.gradle.org/distributions/" | \
      grep -oE "/distributions/gradle-[0-9.]+-bin.zip" | \
      grep -oE "[0-9][0-9.]*" | \
      sort -V | \
      tail -n 1)"
  fi
  if [ -z "$version" ]; then
    echo "Could not find the latest gradle version" >&2
    return 1
  fi
  if ! command -v gradle >/dev/null 2>&1; then
    echo "Missing gradle command" >&2
    return 1
  fi
  if [ -n "$force" ]; then
    echo "Removing previous gradle wrapper files"
    rm -rf gradle/wrapper .gradle gradlew gradlew.bat
  fi
  echo "Updating gradle wrapper to version: $version"
  gradle wrapper --gradle-version "$version" --distribution-type all
}

#!/usr/bin/env bash

function curl-status() {
  curl -s -o /dev/null -w "%{http_code}" "$1"
}

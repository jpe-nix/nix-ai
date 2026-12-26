#!/usr/bin/env bash
set -euo pipefail
script="$1"
herdr() {
  [ "$LABEL" != fail ] || return 0
  # Use jq to safely build JSON with proper escaping
  jq -n --arg label "$LABEL" '{result:{tab:{label:$label}}}'
}
export -f herdr
export REAL_CLAUDE=echo HERDR_TAB_ID=w1:t1 LABEL

expect() {
  local want="$1"
  shift
  local got
  got="$(bash -euo pipefail "$script" "$@")"
  [ "$got" = "$want" ] || { printf 'want: %s\ngot:  %s\n' "$want" "$got" >&2; exit 1; }
}

LABEL="my tab"
expect "--name my tab"
expect "--name my tab --resume abc" --resume abc
expect "--name mine" --name mine
expect "-p hello" -p hello
expect "mcp list" mcp list
LABEL=2 expect "--resume abc" --resume abc
LABEL=fail expect "--resume abc" --resume abc
HERDR_TAB_ID="" expect ""
# Test labels with special characters (quotes, backslashes)
LABEL='my "tab"' expect '--name my "tab"'
LABEL='back\slash' expect '--name back\slash'

#!/usr/bin/env bash
# Verifies the launcher enforces its model policy and supplies approved defaults.
set -eu

agyLauncher="$1"
workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

output="$("$agyLauncher" --print=hi)"
expected="$(printf '%s\n' --model gemini-4-hydrogen-medium --effort medium --print=hi)"
if [ "$output" != "$expected" ]; then
  printf 'default invocation mismatch\nexpected:\n%s\nactual:\n%s\n' "$expected" "$output" >&2
  exit 1
fi

status=0
"$agyLauncher" --model claude-opus-5-5-high >"$workdir/claude.out" 2>"$workdir/claude.err" || status=$?
if [ "$status" -ne 2 ] || [ -s "$workdir/claude.out" ]; then
  printf 'Claude model invocation returned %s or ran the stub\n' "$status" >&2
  exit 1
fi
if [ "$(cat "$workdir/claude.err")" != 'agy: Claude models are not allowed' ]; then
  printf 'Claude model refusal message mismatch\n' >&2
  exit 1
fi

status=0
"$agyLauncher" --model=Claude-Sonnet-5-5-medium >"$workdir/claude-equals.out" 2>"$workdir/claude-equals.err" || status=$?
if [ "$status" -ne 2 ] || [ -s "$workdir/claude-equals.out" ]; then
  printf 'Claude model equals invocation returned %s or ran the stub\n' "$status" >&2
  exit 1
fi

output="$("$agyLauncher" --model gemini-4-hydrogen-high --effort high -p x)"
expected="$(printf '%s\n' --model gemini-4-hydrogen-high --effort high -p x)"
if [ "$output" != "$expected" ]; then
  printf 'explicit model invocation mismatch\nexpected:\n%s\nactual:\n%s\n' "$expected" "$output" >&2
  exit 1
fi

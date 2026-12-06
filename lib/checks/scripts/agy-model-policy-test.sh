#!/usr/bin/env bash
# Verifies the launcher enforces its model policy and supplies approved defaults.
set -eu

agyLauncher="$1"
defaultModel="$2"
defaultEffort="$3"
workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

output="$("$agyLauncher" --print=hi)"
expected="$(printf '%s\n' --model "$defaultModel" --effort "$defaultEffort" --print=hi)"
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

otherModel="${defaultModel}-other"
status=0
"$agyLauncher" --model "$otherModel" >"$workdir/non-default-model.out" 2>"$workdir/non-default-model.err" || status=$?
if [ "$status" -ne 2 ] || [ -s "$workdir/non-default-model.out" ]; then
  printf 'non-default model invocation returned %s or ran the stub\n' "$status" >&2
  exit 1
fi
if [ "$(cat "$workdir/non-default-model.err")" != "agy: only model $defaultModel is allowed" ]; then
  printf 'non-default model refusal message mismatch\n' >&2
  exit 1
fi

otherEffort="${defaultEffort}-other"
status=0
"$agyLauncher" --effort "$otherEffort" >"$workdir/non-default-effort.out" 2>"$workdir/non-default-effort.err" || status=$?
if [ "$status" -ne 2 ] || [ -s "$workdir/non-default-effort.out" ]; then
  printf 'non-default effort invocation returned %s or ran the stub\n' "$status" >&2
  exit 1
fi
if [ "$(cat "$workdir/non-default-effort.err")" != "agy: only effort $defaultEffort is allowed" ]; then
  printf 'non-default effort refusal message mismatch\n' >&2
  exit 1
fi

output="$("$agyLauncher" -- --model claude-opus-5-5-high)"
expected="$(printf '%s\n' --model "$defaultModel" --effort "$defaultEffort" -- --model claude-opus-5-5-high)"
if [ "$output" != "$expected" ]; then
  printf 'model-like prompt invocation mismatch\nexpected:\n%s\nactual:\n%s\n' "$expected" "$output" >&2
  exit 1
fi

output="$("$agyLauncher" --model "$defaultModel" --effort "$defaultEffort" -p x)"
expected="$(printf '%s\n' --model "$defaultModel" --effort "$defaultEffort" -p x)"
if [ "$output" != "$expected" ]; then
  printf 'explicit approved model invocation mismatch\nexpected:\n%s\nactual:\n%s\n' "$expected" "$output" >&2
  exit 1
fi

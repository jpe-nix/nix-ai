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
"$agyLauncher" --model claude-tier-model >"$workdir/claude.out" 2>"$workdir/claude.err" || status=$?
if [ "$status" -ne 2 ] || [ -s "$workdir/claude.out" ]; then
  printf 'Claude model invocation returned %s or ran the stub\n' "$status" >&2
  exit 1
fi
if [ "$(cat "$workdir/claude.err")" != 'agy: Claude models are not allowed' ]; then
  printf 'Claude model refusal message mismatch\n' >&2
  exit 1
fi

status=0
"$agyLauncher" --model=Claude-Tier-Model >"$workdir/claude-equals.out" 2>"$workdir/claude-equals.err" || status=$?
if [ "$status" -ne 2 ] || [ -s "$workdir/claude-equals.out" ]; then
  printf 'Claude model equals invocation returned %s or ran the stub\n' "$status" >&2
  exit 1
fi

output="$("$agyLauncher" --model claude-sonnet-latest -p x)"
expected="$(printf '%s\n' --model claude-sonnet-5-10-high -p x)"
if [ "$output" != "$expected" ]; then
  printf 'Sonnet model invocation mismatch\nexpected:\n%s\nactual:\n%s\n' "$expected" "$output" >&2
  exit 1
fi

output="$("$agyLauncher" --model=claude-sonnet-latest -p x)"
expected="$(printf '%s\n' --model=claude-sonnet-5-10-high -p x)"
if [ "$output" != "$expected" ]; then
  printf 'Sonnet model equals invocation mismatch\nexpected:\n%s\nactual:\n%s\n' "$expected" "$output" >&2
  exit 1
fi

status=0
AGY_STUB_MODELS_STATUS=1 "$agyLauncher" --model claude-sonnet-latest >"$workdir/no-list.out" 2>"$workdir/no-list.err" || status=$?
if [ "$status" -ne 2 ] || [ -s "$workdir/no-list.out" ]; then
  printf 'failed model list returned %s or ran the stub\n' "$status" >&2
  exit 1
fi

output="$("$agyLauncher" -p x --model claude-sonnet-latest)"
expected="$(printf '%s\n' -p x --model claude-sonnet-5-10-high)"
if [ "$output" != "$expected" ]; then
  printf 'model after the prompt mismatch\nexpected:\n%s\nactual:\n%s\n' "$expected" "$output" >&2
  exit 1
fi

for value in x --; do
  status=0
  "$agyLauncher" -p "$value" --effort "$defaultEffort-other" >"$workdir/after-value.out" 2>&1 || status=$?
  if [ "$status" -ne 2 ]; then
    printf 'effort after the value %s returned %s\n' "$value" "$status" >&2
    exit 1
  fi
done

for refusedArgument in -model=claude-opus-5-10-high "-effort=$defaultEffort-other"; do
  status=0
  "$agyLauncher" "$refusedArgument" >"$workdir/refused-argument.out" 2>&1 || status=$?
  if [ "$status" -ne 2 ]; then
    printf '%s returned %s\n' "$refusedArgument" "$status" >&2
    exit 1
  fi
  status=0
  "$agyLauncher" "${refusedArgument%%=*}" "${refusedArgument#*=}" >"$workdir/refused-argument.out" 2>&1 || status=$?
  if [ "$status" -ne 2 ]; then
    printf '%s as two arguments returned %s\n' "$refusedArgument" "$status" >&2
    exit 1
  fi
done

for refusedClaudeModel in claude-opus-5-10-high claude-sonnet-5-10-high; do
  status=0
  "$agyLauncher" --model "$refusedClaudeModel" >"$workdir/refused-claude.out" 2>"$workdir/refused-claude.err" || status=$?
  if [ "$status" -ne 2 ] || [ -s "$workdir/refused-claude.out" ]; then
    printf 'Claude model %s returned %s or ran the stub\n' "$refusedClaudeModel" "$status" >&2
    exit 1
  fi
  if [ "$(cat "$workdir/refused-claude.err")" != 'agy: Claude models are not allowed' ]; then
    printf 'Claude model %s refusal message mismatch\n' "$refusedClaudeModel" >&2
    exit 1
  fi
done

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

output="$("$agyLauncher" --model="$defaultModel" -- --effort=low)"
expected="$(printf '%s\n' --effort "$defaultEffort" --model="$defaultModel" -- --effort=low)"
if [ "$output" != "$expected" ]; then
  printf 'effort-like prompt invocation mismatch\nexpected:\n%s\nactual:\n%s\n' "$expected" "$output" >&2
  exit 1
fi

output="$("$agyLauncher" -- --model other-tier-model)"
expected="$(printf '%s\n' --model "$defaultModel" --effort "$defaultEffort" -- --model other-tier-model)"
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

#!/usr/bin/env bash
# PreToolUse hook (Claude Code and Codex share this contract): denies
# `codex exec` without a prompt file on stdin and a worktree that starts
# from a local base branch.
#
# It guards against a stale base and is not access control: GitHub's branch
# rules decide who may write to a branch.
#
# Contract: stdin is one JSON object with tool_name, tool_input.command
# (string) and cwd. Allow by printing nothing and exiting 0. Deny by
# printing the hookSpecificOutput JSON below and exiting 0 — a nonzero
# exit is a hook error to the harness, not a decision.
set -euo pipefail

deny() {
  local reason="$1"
  jq -n --arg reason "$reason" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$reason}}'
  exit 0
}

input="$(cat)"
tool_name="$(jq -r '.tool_name // empty' <<<"$input" 2>/dev/null)" || {
  echo "worktree-add-guard: unparseable stdin JSON, allowing" >&2
  exit 0
}
[ "$tool_name" = "Bash" ] || exit 0

command="$(jq -r '.tool_input.command // empty' <<<"$input")"
cwd="$(jq -r '.cwd // empty' <<<"$input")"
[ -n "$command" ] || exit 0

# Inspect each command in a chain. The command-position anchor keeps text such
# as `grep "codex exec" file` from looking like a CLI invocation.
codex_exec_regex='^[[:space:]]*(([[:alpha:]_][[:alnum:]_]*=[^[:space:]]+)[[:space:]]+)*(([^[:space:]]*/)?env[[:space:]]+(([[:alpha:]_][[:alnum:]_]*=[^[:space:]]+|-i|--ignore-environment|--)[[:space:]]+)*)?((command|exec)[[:space:]]+)?([^[:space:]]*/)?codex[[:space:]]+exec([[:space:]]|$)'
git_command_prefix='^[[:space:]]*(([[:alpha:]_][[:alnum:]_]*=[^[:space:]]+)[[:space:]]+)*(([^[:space:]]*/)?env[[:space:]]+(([[:alpha:]_][[:alnum:]_]*=[^[:space:]]+|-i|--ignore-environment|--)[[:space:]]+)*)?((command|exec)[[:space:]]+)?([^[:space:]]*/)?git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?'
raw_branch_reason="Start branches with \`git town hack <name>\`, or \`git worktree add <repo>/.worktrees/<name> -b <branch> origin/<default-branch>\`; never from a local base."
stdin_file_regex='(^|[^<])<[[:space:]]*[^<[:space:]]'

resolve_repo_dir() {
  local cwd="$1" git_c_dir="$2"
  if [ -z "$git_c_dir" ]; then
    [ -n "$cwd" ] || return 1
    printf '%s' "$cwd"
    return 0
  fi

  case "$git_c_dir" in
  /*) printf '%s' "$git_c_dir" ;;
  *)
    [ -n "$cwd" ] || return 1
    printf '%s/%s' "${cwd%/}" "$git_c_dir"
    ;;
  esac
}

repository_has_no_remotes() {
  local repository_dir="$1"
  [ -n "$repository_dir" ] || return 1
  # A cd or pushd in the command moves git away from the directory checked here.
  [[ "$command" =~ (^|[^[:alnum:]_-])(cd|pushd)[[:space:]] ]] && return 1
  git -C "$repository_dir" rev-parse --git-dir >/dev/null 2>&1 || return 1
  # A remote counts only when it has a URL: a global remote.<name>.* setting
  # makes `git remote` list that name in every repository.
  ! git -C "$repository_dir" config --get-regexp '^remote\..*\.url$' >/dev/null 2>&1
}

segments="$(printf '%s\n' "$command" | sed -E 's/(&&|\|\||[;|&])/\n/g')"
while IFS= read -r segment; do
  # A prompt-file redirect keeps codex exec from waiting on an open, non-TTY stdin.
  if [[ "$segment" =~ $codex_exec_regex && ! "$segment" =~ $stdin_file_regex ]]; then
    deny "Run codex exec with its prompt on stdin from a file: codex exec [flags] - < <prompt-file> (see model-delegation.md)."
  fi
done <<<"$segments"

# Chained commands: split on &&, ||, ;, | and take the first segment that
# actually invokes `git ... worktree add ...` — later segments are not our
# concern, and a segment before the guard-relevant one may contain any of
# those separators as ordinary text without affecting this scan.
segment="$(printf '%s\n' "$command" | sed -E 's/(&&|\|\||[;|])/\n/g' |
  grep -m1 -E "${git_command_prefix}worktree[[:space:]]+add[[:space:]]" || true)"
[ -n "$segment" ] || exit 0

read -ra tokens <<<"$segment"

# git -C <dir> ... worktree add — resolve relative targets against <dir>
# instead of cwd when present.
git_c_dir=""
for i in "${!tokens[@]}"; do
  if [ "${tokens[$i]}" = "-C" ]; then
    git_c_dir="${tokens[$((i + 1))]:-}"
    break
  fi
  [ "${tokens[$i]}" = "worktree" ] && break
done
repository_dir="$(resolve_repo_dir "$cwd" "$git_c_dir")" || repository_dir=""

# Find "worktree add" and walk forward past flags to the target path and
# optional start-point, skipping the value of -b/-B/--reason.
target=""
startpoint=""
for i in "${!tokens[@]}"; do
  if [ "${tokens[$i]}" = "worktree" ] && [ "${tokens[$((i + 1))]:-}" = "add" ]; then
    j=$((i + 2))
    while [ "$j" -lt "${#tokens[@]}" ]; do
      tok="${tokens[$j]}"
      case "$tok" in
      -b | -B | --branch | --reason)
        j=$((j + 1))
        ;;
      -* | *[\<\>]*) ;;
      *)
        if [ -z "$target" ]; then
          target="$tok"
        else
          startpoint="$tok"
          break 2
        fi
        ;;
      esac
      j=$((j + 1))
    done
    break
  fi
done
[ -n "$target" ] || exit 0
# Without a start-point git uses the local HEAD.
case "$startpoint" in
"" | HEAD | main | master | develop)
  repository_has_no_remotes "$repository_dir" || deny "$raw_branch_reason"
  ;;
esac

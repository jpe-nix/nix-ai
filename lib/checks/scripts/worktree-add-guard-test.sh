#!/usr/bin/env bash
# Test body for the worktree-add-guard check (lib/checks/lint.nix).
# Runs modules/agent-hooks/worktree-add-guard.sh directly against the
# stdin shapes Claude Code and Codex send for PreToolUse, asserting each
# case allows (empty stdout, exit 0) or denies (deny JSON, exit 0).
set -euo pipefail

out="${out:?out not set (expected from the Nix build environment)}"
script="${SRC}/modules/agent-hooks/worktree-add-guard.sh"

# Keep fixture remotes independent of operator-global Git configuration.
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1

fail=0

expect_allow() {
  local label="$1" input="$2"
  local result
  result=$(printf '%s' "$input" | bash "$script")
  if [ -n "$result" ]; then
    echo "FAIL ($label): expected allow (empty stdout), got: $result" >&2
    fail=1
  else
    echo "PASS ($label): allowed"
  fi
}

expect_deny_reason() {
  local label="$1" input="$2" expected="$3"
  local result
  result=$(printf '%s' "$input" | bash "$script")
  if ! printf '%s' "$result" | jq -e --arg expected "$expected" \
    '.hookSpecificOutput.permissionDecision == "deny" and .hookSpecificOutput.permissionDecisionReason == $expected' >/dev/null; then
    echo "FAIL ($label): expected deny reason '$expected', got: $result" >&2
    fail=1
  else
    echo "PASS ($label): denied with requested reason"
  fi
}

expect_deny_contains() {
  local label="$1" input="$2" expected="$3"
  local result
  result=$(printf '%s' "$input" | bash "$script")
  if ! printf '%s' "$result" | jq -e --arg expected "$expected" \
    '.hookSpecificOutput.permissionDecision == "deny" and (.hookSpecificOutput.permissionDecisionReason | contains($expected))' >/dev/null; then
    echo "FAIL ($label): expected deny reason to contain '$expected', got: $result" >&2
    fail=1
  else
    echo "PASS ($label): denied with expected reason text"
  fi
}

hook_input() {
  local command="$1" cwd="$2"
  jq -cn --arg command "$command" --arg cwd "$cwd" \
    '{tool_name:"Bash",tool_input:{command:$command},cwd:$cwd}'
}

setup_test_repo() {
  local repo_dir="$1" template_dir="$2"
  git -C "$repo_dir" init -q --initial-branch=main --template="$template_dir"
}

fixture_root="$(mktemp -d)"
trap 'rm -rf "$fixture_root"' EXIT
no_remote_repo="$fixture_root/no-remote"
origin_repo="$fixture_root/with-origin"
empty_template="$fixture_root/empty-template"
mkdir -p "$no_remote_repo" "$origin_repo" "$empty_template"
setup_test_repo "$no_remote_repo" "$empty_template"
setup_test_repo "$origin_repo" "$empty_template"
git -C "$origin_repo" remote add origin https://example.invalid/repo.git

raw_branch_reason="Start branches with \`git town hack <name>\`, or \`git worktree add <repo>/.worktrees/<name> -b <branch> origin/<default-branch>\`; never from a local base."

expect_allow "worktree local start in repository without remotes" \
  "$(hook_input 'git worktree add .worktrees/x -b x main' "$no_remote_repo")"

# A global remote setting without a URL does not make a repository remote-backed.
global_remote_config="$fixture_root/global-remote-config"
git config --file "$global_remote_config" remote.origin.followRemoteHEAD always
GIT_CONFIG_GLOBAL="$global_remote_config" expect_allow \
  "worktree local start without remotes, global remote.origin setting" \
  "$(hook_input 'git worktree add .worktrees/x -b x main' "$no_remote_repo")"

expect_deny_contains "worktree local start in repository with origin remote" \
  "$(hook_input "git -C $origin_repo worktree add .worktrees/x -b x main" "$fixture_root")" \
  'origin/<default-branch>'

expect_deny_reason "worktree local start in non-repository" \
  '{"tool_name":"Bash","tool_input":{"command":"git worktree add .worktrees/x -b x main"},"cwd":"/repo"}' \
  "$raw_branch_reason"

expect_allow "relative under .worktrees" \
  '{"tool_name":"Bash","tool_input":{"command":"git worktree add .worktrees/x origin/develop"},"cwd":"/repo"}'

expect_allow "-b flag before target" \
  '{"tool_name":"Bash","tool_input":{"command":"git worktree add -b feat .worktrees/x origin/develop"},"cwd":"/repo"}'

expect_allow "chained: earlier command, allowed worktree add" \
  '{"tool_name":"Bash","tool_input":{"command":"git fetch origin && git worktree add .worktrees/y origin/develop"},"cwd":"/repo"}'

expect_deny_reason "worktree start-point defaults to local HEAD" \
  '{"tool_name":"Bash","tool_input":{"command":"git worktree add .worktrees/x"},"cwd":"/repo"}' \
  "$raw_branch_reason"

expect_deny_reason "worktree start-point is a local base" \
  '{"tool_name":"Bash","tool_input":{"command":"git worktree add .worktrees/x develop"},"cwd":"/repo"}' \
  "$raw_branch_reason"

expect_allow "worktree start-point is origin/HEAD" \
  '{"tool_name":"Bash","tool_input":{"command":"git worktree add --no-track -b feat .worktrees/x origin/HEAD"},"cwd":"/repo"}'

expect_allow "worktree start-point is origin/develop" \
  '{"tool_name":"Bash","tool_input":{"command":"git worktree add --no-track -b feat .worktrees/x origin/develop"},"cwd":"/repo"}'

expect_allow "worktree for an existing branch, output redirected" \
  '{"tool_name":"Bash","tool_input":{"command":"git worktree add .worktrees/x fix/existing 2>&1 | tail -1"},"cwd":"/repo"}'

expect_allow "worktree stacked on another branch" \
  '{"tool_name":"Bash","tool_input":{"command":"git worktree add .worktrees/x -b feat/b feat/a"},"cwd":"/repo"}'

expect_allow "worktree path and start-point in variables" \
  "$(hook_input "git -C \$R worktree add \$W -b feat \$BASE" /repo)"

expect_deny_reason "new branch without a start-point, output redirected" \
  '{"tool_name":"Bash","tool_input":{"command":"git worktree add .worktrees/x -b feat 2>&1"},"cwd":"/repo"}' \
  "$raw_branch_reason"

expect_deny_reason "chained: worktree from a local base" \
  '{"tool_name":"Bash","tool_input":{"command":"git status && git -C /repo worktree add .worktrees/x -b feat develop"},"cwd":"/other"}' \
  "$raw_branch_reason"

expect_allow "text that mentions the command" \
  '{"tool_name":"Bash","tool_input":{"command":"echo \"use git worktree add x develop\""},"cwd":"/repo"}'

expect_allow "fast-forward to the remote base" \
  '{"tool_name":"Bash","tool_input":{"command":"git merge --ff-only origin/develop"},"cwd":"/repo"}'

expect_allow "no worktree add in command" \
  '{"tool_name":"Bash","tool_input":{"command":"git status"},"cwd":"/repo"}'

expect_allow "git town hack" \
  '{"tool_name":"Bash","tool_input":{"command":"git town hack x"},"cwd":"/repo"}'

expect_allow "git town sync" \
  '{"tool_name":"Bash","tool_input":{"command":"git town sync"},"cwd":"/repo"}'

expect_allow "git fetch" \
  '{"tool_name":"Bash","tool_input":{"command":"git fetch origin"},"cwd":"/repo"}'

expect_allow "git rebase origin/develop" \
  '{"tool_name":"Bash","tool_input":{"command":"git rebase origin/develop"},"cwd":"/repo"}'

expect_allow "codex version command" \
  '{"tool_name":"Bash","tool_input":{"command":"codex --version"},"cwd":"/repo"}'

expect_allow "quoted grep pattern" \
  '{"tool_name":"Bash","tool_input":{"command":"grep \"codex exec\" file"},"cwd":"/repo"}'

codex_exec_reason='Run codex exec with its prompt on stdin from a file: codex exec [flags] - < <prompt-file> (see model-delegation.md).'
expect_deny_reason "codex exec" \
  '{"tool_name":"Bash","tool_input":{"command":"codex exec -"},"cwd":"/repo"}' \
  "$codex_exec_reason"

expect_deny_reason "codex exec after a chained command" \
  '{"tool_name":"Bash","tool_input":{"command":"echo before && codex exec -"},"cwd":"/repo"}' \
  "$codex_exec_reason"

expect_deny_reason "codex exec after a semicolon" \
  '{"tool_name":"Bash","tool_input":{"command":"echo before; codex exec -"},"cwd":"/repo"}' \
  "$codex_exec_reason"

expect_deny_reason "codex exec in a pipeline" \
  '{"tool_name":"Bash","tool_input":{"command":"printf before | env CODEX_HOME=/tmp/codex codex exec -"},"cwd":"/repo"}' \
  "$codex_exec_reason"

expect_deny_reason "codex exec by full path" \
  '{"tool_name":"Bash","tool_input":{"command":"/nix/store/abc-codex/bin/codex exec -"},"cwd":"/repo"}' \
  "$codex_exec_reason"

expect_deny_reason "codex exec with assignment prefix" \
  '{"tool_name":"Bash","tool_input":{"command":"CODEX_HOME=/tmp/codex codex exec -"},"cwd":"/repo"}' \
  "$codex_exec_reason"

expect_deny_reason "codex exec with env prefix and full path" \
  '{"tool_name":"Bash","tool_input":{"command":"env CODEX_HOME=/tmp/codex /opt/homebrew/bin/codex exec -"},"cwd":"/repo"}' \
  "$codex_exec_reason"

expect_allow "codex exec with a prompt file on stdin" \
  '{"tool_name":"Bash","tool_input":{"command":"GH_TOKEN=x codex exec -s workspace-write --add-dir /repo/.worktrees/a -C /repo/.worktrees/a - < /tmp/prompt.md"},"cwd":"/repo"}'

expect_allow "codex exec with a prompt file after a chained command" \
  '{"tool_name":"Bash","tool_input":{"command":"cd /repo && codex exec -</tmp/prompt.md"},"cwd":"/repo"}'

expect_deny_reason "codex exec with a heredoc prompt" \
  '{"tool_name":"Bash","tool_input":{"command":"codex exec - <<EOF"},"cwd":"/repo"}' \
  "$codex_exec_reason"

expect_allow "non-Bash tool" \
  '{"tool_name":"Read","tool_input":{"file_path":"/x"},"cwd":"/repo"}'

if [ "$fail" -ne 0 ]; then
  exit 1
fi
echo "worktree-add-guard: all cases behave as expected"
touch "$out"

# shellcheck shell=bash
# Sourced by direnv before every .envrc: link the skill groups this repository
# declares in AGENTS.md into .agents/skills and .claude/skills. A plain folder,
# such as one that holds an organization's clones, works the same way. No-op
# without a declaration; never fails the environment.
if command -v agent-skill-groups >/dev/null 2>&1; then
  agent-skill-groups link >&2 || true
fi

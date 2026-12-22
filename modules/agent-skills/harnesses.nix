# Harness registry — single source of truth for the shared-agent fan-out.
#
# Maps harness name -> skills directory and instruction file (relative to $HOME).
# Skill directories are symlinked to the root selected by
# programs.agentSkills.root. Adding a harness here is ONE line: the symlink,
# the legacy-copy cleanup, and the regression check (lib/checks/agent-skills.nix)
# are all generated from this attrset.
#
# Claude Code is intentionally absent: it consumes skills through its
# plugin/marketplace system, not through ~/.agents/skills.
# Codex gets a separate shared AGENTS.md source; Codex and OpenCode discover skills natively.
# Standalone Gemini CLI is retired; Antigravity (CLI and IDE) is the sole .gemini/ consumer.
rec {
  # Skills directory fan-out — each entry is a directory path (relative to
  # $HOME) that gets symlinked to the selected canonical skill root.
  skills = {
    qwen = ".qwen/skills";
    antigravity = ".gemini/antigravity/skills";
    antigravity-cli = ".gemini/antigravity-cli/skills";
    zcode = ".zcode/skills";
  };

  # AGENTS.md fan-out — each entry is a file path (relative to $HOME) wired by
  # modules/agent-instructions.nix. Trusted harnesses receive
  # their file in programs.agentInstructions.trustedAgentsMd; untrusted harnesses link to
  # pure public ~/.agents/AGENTS.md.
  agentsMd = {
    qwen = ".qwen/AGENTS.md";
    antigravity = ".gemini/AGENTS.md";
    antigravity-cli = ".gemini/antigravity-cli/AGENTS.md";
    opencode = ".config/opencode/AGENTS.md";
    zcode = ".zcode/AGENTS.md";
  };
}

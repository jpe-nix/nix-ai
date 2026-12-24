# Agent skill sources: one entry per skill source, keyed by the name
# `marketplaceInputs` exposes. `input` is the flake input the source is read
# from; `skills` selects its skill directories ("all" = every skill discovery
# finds, a list = exactly the named skills, wired by path); `claude` names the
# skills linked into ~/.claude/skills in every session. Adding a skill source
# means adding one entry here — every consumer reads this table.
{
  agentops-marketplace = {
    input = "agentops";
    skills = "all";
    claude = [ ];
  };
  anthropic-agent-skills = {
    input = "anthropic-agent-skills";
    skills = [
      "canvas-design"
      "frontend-design"
      "mcp-builder"
      "skill-creator"
    ];
    claude = [
      "canvas-design"
      "frontend-design"
    ];
  };
  autoresearch = {
    input = "autoresearch";
    skills = "all";
    claude = [ ];
  };
  awesome-claude-skills = {
    input = "awesome-claude-skills";
    skills = [ "file-organizer" ];
    claude = [ ];
  };
  axton-obsidian-visual-skills = {
    input = "axton-obsidian-visual-skills";
    skills = "all";
    claude = [ ];
  };
  bills-claude-skills = {
    input = "bills-claude-skills";
    skills = "all";
    claude = [ ];
  };
  bitwarden-marketplace = {
    input = "bitwarden-marketplace";
    skills = "all";
    claude = [ ];
  };
  browser-use-skills = {
    input = "browser-use-skills";
    skills = "all";
    claude = [ ];
  };
  cc-dev-tools = {
    input = "cc-dev-tools";
    skills = "all";
    claude = [ ];
  };
  cc-marketplace = {
    input = "cc-marketplace";
    skills = "all";
    claude = [ ];
  };
  claude-channel-slack = {
    input = "claude-channel-slack";
    skills = "all";
    claude = [ ];
  };
  claude-code-plugins-plus = {
    input = "claude-code-plugins-plus";
    skills = "all";
    claude = [ ];
  };
  claude-code-workflows = {
    input = "claude-code-workflows";
    skills = "all";
    claude = [ ];
  };
  claude-plugins-official = {
    input = "claude-plugins-official";
    subdir = "plugins/plugin-dev";
    skills = [
      "agent-development"
      "command-development"
      "hook-development"
      "mcp-integration"
      "plugin-settings"
      "plugin-structure"
      "skill-development"
    ];
    claude = [ ];
  };
  claude-skills = {
    input = "claude-skills";
    skills = "all";
    claude = [ ];
  };
  context-engineering-kit = {
    input = "context-engineering-kit";
    skills = "all";
    claude = [ ];
  };
  cribl-app-plugins = {
    input = "cribl-app-plugins";
    subdir = "plugins/app-creation";
    skills = [
      "app-questions"
      "app-brief"
      "app-implement"
      "app-validate"
      "review-pr"
    ];
    claude = [ ];
  };
  cribl-cli-skills = {
    input = "cribl-cli-skills";
    skills = [ "cribl-cli" ];
    claude = [ ];
  };
  cribl-cli-ts-skills = {
    input = "cribl-cli-ts-skills";
    skills = [
      "cribl-admin"
      "cribl-deploy"
      "cribl-destinations"
      "cribl-monitoring"
      "cribl-pipeline-setup"
      "cribl-search"
      "cribl-shared"
      "cribl-sources"
    ];
    claude = [ ];
  };
  dashmotion = {
    input = "dashmotion";
    skills = "all";
    claude = [ ];
  };
  drawio-skill = {
    input = "drawio-skill";
    skills = "all";
    claude = [ ];
  };
  flock-check = {
    input = "flock-check";
    skills = [ "flock-check" ];
    claude = [ ];
  };
  gh-stack = {
    input = "gh-stack";
    skills = "all";
    claude = [ ];
  };
  huggingface-skills = {
    input = "huggingface-skills";
    skills = [ "hf-cli" ];
    claude = [ ];
  };
  jacobpevans-cc-plugins = {
    input = "jacobpevans-cc-plugins";
    skills = "all";
    claude = [ ];
  };
  daymade-skills = {
    input = "daymade-claude-code-skills";
    skills = "all";
    claude = [ ];
  };
  karpathy-skills = {
    input = "karpathy-skills";
    skills = "all";
    claude = [ ];
  };
  langfuse-skills = {
    input = "langfuse-skills";
    skills = "all";
    claude = [
      "langfuse"
      "migrate-to-langfuse"
    ];
  };
  last30days-skill = {
    input = "last30days-skill";
    skills = "all";
    claude = [ ];
  };
  lunar-claude = {
    input = "lunar-claude";
    skills = "all";
    claude = [ ];
  };
  managing-dependencies = {
    input = "managing-dependencies";
    skills = "all";
    claude = [ ];
  };
  mattpocock = {
    input = "mattpocock-skills";
    skills = "all";
    claude = [ ];
  };
  modern-web-guidance = {
    input = "modern-web-guidance";
    skills = [ "modern-web-guidance" ];
    claude = [ ];
  };
  obsidian-skills = {
    input = "obsidian-skills";
    skills = "all";
    claude = [ ];
  };
  openai-codex = {
    input = "openai-codex";
    skills = "all";
    claude = [ ];
  };
  orca-skills = {
    input = "orca-skills";
    skills = [
      "orca-cli"
      "orca-emulator"
      "orchestration"
    ];
    claude = [
      "orca-cli"
      "orca-emulator"
      "orchestration"
    ];
  };
  ponytail = {
    input = "ponytail";
    skills = "all";
    claude = [ ];
  };
  sheprd-skills = {
    input = "sheprd-skills";
    skills = [
      "herdr-automations"
      "herdr-gpui-browser"
      "herdr-mods"
    ];
    claude = [
      "herdr-automations"
      "herdr-gpui-browser"
      "herdr-mods"
    ];
  };
  sre-skills = {
    input = "sre-skills";
    skills = [
      "anomaly-detection"
      "data-ingestion"
      "generic-mitigations"
      "monitoring-graphs"
      "postmortem-aggregator"
      "postmortem-generator"
      "pre-publish-checker"
    ];
    claude = [ ];
  };
  superpowers-marketplace = {
    input = "superpowers-marketplace";
    skills = "all";
    claude = [ ];
  };
  superpowers-skills = rec {
    input = "superpowers-skills";
    skills = [
      "brainstorming"
      "executing-plans"
      "finishing-a-development-branch"
      "receiving-code-review"
      "subagent-driven-development"
      "systematic-debugging"
      "using-git-worktrees"
      "writing-plans"
    ];
    claude = skills;
  };
  trailofbits-skills = {
    input = "trailofbits-skills";
    skills = [ "goal-prompt" ];
    claude = [ ];
  };
  vercel-skills = {
    input = "find-skills-src";
    skills = "all";
    claude = [ "find-skills" ];
  };
  visual-explainer-marketplace = {
    input = "visual-explainer-marketplace";
    skills = "all";
    claude = [ ];
  };
}

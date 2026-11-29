# Specialist subagents. One entry renders one Claude Code agent file and one
# Codex role, registered in Codex config.toml under [agents.<name>].
#
# `owns` names MCP servers reserved for a specialist. Owned servers are removed
# from every shared harness profile and render only into their owner's agent.
# Specialists with no owned servers render without MCP server configuration.
#
# The tracker specialists own no server and hold no tracker credential. `skills`
# preloads their ask-<tracker>-clerk skill and Bash runs its call; the clerk
# writes server-side as its own role bot, which is the access boundary. A
# subagent's Bash is no wider than its parent session's.
#
# `model` is the Claude model alias. Codex roles take no model: the Luna id is
# resolved at runtime from Codex's own model cache, not pinned here.
let
  clerkCaller = clerk: {
    owns = [ ];
    tools = [ "Bash" ];
    skills = [ "ask-${clerk}" ];
  };
in
[
  (
    {
      name = "youtrack-specialist";
      description = "YouTrack specialist: finds, creates, updates and comments on YouTrack issues by calling the clerk through the ask-youtrack-clerk skill, verifying writes by the clerk's readback.";
      model = "haiku";
      prompt = "applications/youtrack-specialist.md";
    }
    // clerkCaller "youtrack-clerk"
  )
  (
    {
      name = "vikunja-specialist";
      description = "Vikunja specialist: finds, files, labels, relates, comments on and completes Vikunja tasks by calling the clerk through the ask-vikunja-clerk skill, verifying writes by the clerk's readback.";
      prompt = "applications/vikunja-specialist.md";
    }
    // clerkCaller "vikunja-clerk"
  )
  {
    name = "github-specialist";
    description = "GitHub specialist, tier 1 only: reads repos/PRs/checks, comments, reruns CI and merges on green via gh with a per-repo write token from openbao-github-creds. Repo creation, settings, rulesets and App installs are out of scope and fail closed.";
    prompt = "auto-ai-agent/github-specialist.md";
    egress = "network";
    owns = [ ];
    tools = [
      "Bash"
      "Read"
      "Grep"
      "Glob"
    ];
  }
]

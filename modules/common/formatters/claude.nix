# Claude Code Formatter
# Format: Bash(cmd *) for shell commands
{ flattenCommands }:

let
  # Claude-specific helper: Get all tool-specific permissions (non-shell)
  getClaudeToolPermissions =
    permissions:
    let
      claudePerms = permissions.toolSpecific.claude or { };
      # WebFetch domains from shared permission data
      webfetchDomains = permissions.webfetchDomains or [ ];
      webfetchPerms = map (d: "WebFetch(domain:${d})") webfetchDomains;
    in
    (claudePerms.builtin or [ ]) ++ webfetchPerms ++ (claudePerms.read or [ ]);

  # Claude-specific helper: Get tool-specific deny permissions.
  #
  # The user-wide skill folders are deployed by Nix, so a skill changes in its
  # source repository. An `Edit()` rule also refuses the Write tool, a redirect
  # and `cp` into the folder, and starts no process.
  #
  # A `Read()` rule refuses the Read tool and the file commands Claude Code
  # recognizes (`cat`, `sed`, `ls`). Each path is anchored at `//` or `~/`,
  # because a bare glob holds only below the folder the session started in. The
  # shared `denyPatterns` are for the other harnesses.
  getClaudeDenyPermissions = _permissions: [
    "Edit(~/.claude/skills/**)"
    "Edit(~/.codex/skills/**)"
    "Edit(~/.gemini/skills/**)"
    "Read(//**/.env)"
    "Read(//**/.env.local)"
    "Read(//**/.env.*.local)"
    "Read(~/.aws/credentials)"
    "Read(~/.gnupg/**)"
    "Read(~/.ssh/id_*)"
  ];

in
rec {
  # Format a single shell command for Claude
  formatShellCommand = cmd: "Bash(${cmd} *)";

  # Format all allowed permissions (tool-specific + MCP).
  #
  # Shell allow rules are deliberately NOT rendered for Claude Code. The
  # rendered settings set `autoMode.classifyAllShell = true` (the
  # nix-claude-code default), which "suspends every Bash and PowerShell
  # allow rule while auto mode is active, so the classifier evaluates every
  # shell command regardless of your allow list"
  # (https://code.claude.com/docs/en/auto-mode-config). A `Bash(...)` allow
  # entry therefore changes nothing at runtime and only adds bytes to every
  # session's settings.json — 324 entries, about 9 KB, before this change.
  # nix-claude-code documents `permissions.allow` as empty by design for the
  # same reason.
  #
  # Every other harness formatter (codex, opencode, qwen)
  # still renders the shared shell allow data; none of them has a classifier.
  formatAllowed =
    permissions:
    let
      mcpPermissions = permissions.mcpAllow or [ ];
    in
    (getClaudeToolPermissions permissions) ++ mcpPermissions;

  # Format all denied commands (shell + tool-specific + MCP)
  # Note: Tool-specific permissions are placed before shell permissions.
  # This ordering matches formatAllowed and ensures consistent evaluation by Claude Code.
  formatDenied =
    permissions:
    let
      allCommands = flattenCommands permissions.deny;
      shellDenied = map formatShellCommand allCommands;
      mcpPermissions = permissions.mcpDeny or [ ];
    in
    (getClaudeDenyPermissions permissions) ++ mcpPermissions ++ shellDenied;

  # Format all ask commands (require user confirmation)
  # These commands will prompt the user for approval before execution
  formatAsk =
    permissions:
    let
      allCommands = flattenCommands permissions.ask;
      shellPermissions = map formatShellCommand allCommands;
      mcpPermissions = permissions.mcpAsk or [ ];
    in
    mcpPermissions ++ shellPermissions;
}

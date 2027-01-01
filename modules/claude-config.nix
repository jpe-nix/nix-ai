# Claude Code Configuration Values
#
# User-facing values for the programs.claude module. The option schema and
# settings.json renderer now live in `nix-claude-code` (imported via
# `nix-claude-code.homeModules.claude` in flake/home-manager-modules.nix);
# this module just assigns user-specific values to the schema.
#
# Marketplaces, generated plugin marketplace derivations, and the marketplace
# catalog are sourced from `nix-claude-code.lib.{marketplaceCatalog,
# marketplaceOverrides}` so the canonical list stays in one repo.
{
  config,
  pkgs,
  lib,
  ai-llm-prompts,
  nix-claude-code,
  marketplaceInputs,
  llm-agents,
  claude-cookbooks,
  fabric-src,
  userConfig ? {
    user.fullName = "JacobPEvans";
  },
  ...
}:

let
  # Permission engine still lives in nix-ai's `modules/common` because it's
  # also consumed by Codex/Gemini formatters. The raw permission data
  # (allow/ask/deny/domains) now comes from `nix-claude-code.lib.permissions`
  # (Checkpoint 3, step 2; data true-up verified in jpe-nix/nix-claude-code#50);
  # only the formatter API stays local.
  aiCommon = import ./common {
    inherit lib config nix-claude-code;
  };
  inherit (aiCommon) permissions;
  inherit (aiCommon) formatters;
  instructions = import ../lib/catalog-instructions.nix { inherit ai-llm-prompts pkgs; };

  # Dynamic discovery helper — finds all .md files in a directory.
  # Non-recursive by design: the `type == "regular"` filter skips subdirectories,
  # so nested tiers like `agentsmd/rules/on-demand/` are NOT discovered. Keep it
  # this way — do not make readDir recurse (see rules.fromFlakeInputs below).
  discoverMarkdownFiles =
    dir:
    let
      files = if builtins.pathExists dir then builtins.readDir dir else { };
      mdFiles = lib.filterAttrs (name: type: type == "regular" && lib.hasSuffix ".md" name) files;
    in
    map (name: lib.removeSuffix ".md" name) (builtins.attrNames mdFiles);

  cbCommands = discoverMarkdownFiles "${claude-cookbooks}/.claude/commands";
  promptCatalog = import ./claude/prompt-catalog.nix {
    inherit
      lib
      pkgs
      ai-llm-prompts
      discoverMarkdownFiles
      mkSourceEntries
      ;
    inherit (claudeMcp) specialistMcpServers;
  };
  # The core files are part of ~/.claude/CLAUDE.md. agent-notifications is
  # read by path before the first post.
  aiRules = lib.subtractLists (
    [ "agent-notifications" ]
    ++ map (file: lib.removeSuffix ".md" (baseNameOf file)) (import ../lib/core-instruction-files.nix)
  ) (discoverMarkdownFiles "${instructions.src}/agentsmd/rules");
  skillOverridesFile = "${instructions.src}/agentsmd/settings/skill-overrides.json";

  # Plugin tier files (per-user enablement) stay in nix-ai. The catalog of
  # marketplaces themselves now lives in nix-claude-code.
  pluginTiers = import ./claude/plugins {
    inherit lib marketplaceInputs;
  };

  inherit (pluginTiers) enabledPlugins;

  # Helper to build command/agent entries from discovered names
  mkSourceEntries =
    sourcePath: names:
    map (name: {
      inherit name;
      source = "${sourcePath}/${name}.md";
    }) names;

  # Also used below for mkClientOptions; the rendering itself lives in
  # claude/mcp-render.nix to keep this file under the org file-size limit.
  mcpClient = import ./mcp/client.nix { inherit lib; };

  claudeMcp = import ./claude/mcp-render.nix { inherit lib config; };

  claudeSession = import ./claude/session.nix;
  inherit (claudeMcp)
    mcpServers
    mcpServerNames
    onDemandMcpFiles
    enabledMcpjsonServers
    ;

in
{
  # excludedMcpServers + mcpServerNames come from the shared MCP client helper,
  # same as every other client. Declared here rather than in nix-claude-code
  # because the shared catalog and its per-client exclude semantics are nix-ai's
  # concern; nix-claude-code owns only the rendering of programs.claude.mcpServers.
  options.programs.claude = mcpClient.mkClientOptions "Claude Code";

  config = {
    programs.claude = {
      enable = true;
      callerId = "claude-code";

      # Used only when programs.claude.install = "nix" (the Linux default);
      # nix-claude-code picks the install method and binaryPath.
      package = lib.mkDefault llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-code;

      # Model: the opus alias, which always resolves to the latest Opus.
      model = "opus";

      # Default for every model without its own entry in modelSettings.
      effortLevel = "xhigh";
      # The key is the alias, which follows the latest model of its family. A model without a
      # window here compacts at the point that Claude Code tunes for it.
      settings.modelSettings = {
        opus.effortLevel = "medium";
        sonnet.autoCompactWindow = 333000;
      };

      # Output style: concise responses by default
      # See: https://code.claude.com/docs/en/output-styles
      outputStyle = "concise";

      # Remote Control refuses to start while ANTHROPIC_BASE_URL points away
      # from api.anthropic.com. settings-env.nix sets it only when litellmLocal
      # routes Claude Code through the proxy (enable && !claudeDirect).
      remoteControlAtStartup = true;

      # Keep `claude remote-control` running in the background (launchd), rooted
      # at the git checkout tree. Hosts that keep that tree on another volume
      # set userConfig.paths.git; nothing here names a host or a path. The
      # service is a launchd agent, so it is enabled on Darwin only, and only
      # while Claude Code itself is enabled.
      remoteControl.service = {
        enable = config.programs.claude.enable && pkgs.stdenv.hostPlatform.isDarwin;
        workingDirectory = config.userConfig.paths.git;
      };

      # Auto-approve CLAUDE.md external imports under the consumer's workspace
      # roots (userConfig.trustedProjectDirs, maintainer profile). Empty default
      # so a fresh consumer is prompted; the maintainer sets their own roots.
      trustedProjectDirs = userConfig.trustedProjectDirs or [ ];

      # Commit trailer per https://docs.kernel.org/process/coding-assistants.html.
      # Only `commit`/`pr` are valid attribution keys in Claude Code's settings
      # schema; a `sessionUrl` toggle does not exist (the session link is just
      # text inside the trailer string, omitted by leaving it out here).
      attribution = {
        commit = "Assisted-by: Claude:{model}";
      };

      plugins = {
        # Marketplace catalog comes from nix-claude-code; we overlay each entry
        # with the resolved flakeInput (synthetic for the four wrapper
        # derivations; raw marketplace input otherwise).
        # Full marketplace registry lives in ./claude/marketplaces.nix (extracted
        # to keep this file under its file-size cap).
        marketplaces = import ./claude/marketplaces.nix {
          inherit
            lib
            pkgs
            marketplaceInputs
            fabric-src
            nix-claude-code
            ;
        };

        enabled =
          enabledPlugins
          // {
            # Host-specific opinion (was nix-darwin hosts/macbook-m4/home.nix):
            # playwright plugin disabled globally — only useful in specific
            # projects. playwright@claude-skills (skills-only, no MCP) stays
            # enabled via 04-community.nix.
            "playwright@claude-plugins-official" = false;
          }
          # Plugins that the claude.ai account syncs into the terminal and that its sessions do not call.
          // lib.genAttrs (map (name: "${name}@synced") [
            "1password"
            "cloudflare"
            "cowork-plugin-management"
            "design"
            "engineering"
            "firecrawl"
            "langfuse"
            "product-management"
            "productivity"
            "project-artifact"
            "qdrant"
          ]) (_: false);
        allowRuntimeInstall = true;
      };

      commands = {
        fromFlakeInputs = mkSourceEntries "${claude-cookbooks}/.claude/commands" cbCommands;
      };

      # The subagent definitions (executor) come from the prompt catalog.
      agents.fromFlakeInputs = promptCatalog.agents;

      # home-manager is the single canonical delivery pipe for agent instructions.
      # Non-recursive discovery delivers only top-level `agentsmd/rules/*.md` flat to
      # `~/.claude/rules/`: the path-scoped tier rules, whose `paths:` frontmatter
      # Claude Code's native loader honors. The opt-in
      # `agentsmd/rules/on-demand/` tier lives in a subdir that discovery skips on
      # purpose — it is read by path, never delivered.
      rules.fromFlakeInputs = mkSourceEntries "${instructions.pkg}/agentsmd/rules" aiRules;

      settings = {
        # advisorModel left unset (null = advisor tool off; it forwards the
        # whole conversation). A model picked with `/advisor` lasts until the
        # next switch, which strips the key.

        # The skills of the claude.ai account stay in the apps; terminal sessions
        # take theirs from the shared skills and plugins.
        syncClaudeAiSkills = false;
        # No built-in desktop banner; the attention-notify plugin raises it.
        preferredNotifChannel = "notifications_disabled";
        # Upstream defaults to `true`, which removes low and medium effort as
        # real options.
        alwaysThinkingEnabled = false;

        cleanupPeriodDays = 36500;
        # Longer output goes to a file; Claude gets its path and a preview.
        bashOutputMaxChars = 8000;
        # Lessons live in the shared, git-tracked agent instructions that every
        # CLI reads, not in Claude's per-machine memory directory.
        autoMemoryEnabled = false;
        # A repository's `.mcp.json` written by `agent-skill-groups link` only
        # ever names catalog servers from the on-demand tier, so approve
        # exactly those without the per-project prompt. Anything else in a
        # `.mcp.json` still prompts, by name.
        inherit enabledMcpjsonServers;
        env = import ./claude/settings-env.nix {
          inherit lib userConfig;
          inherit (config.programs) litellmLocal;
          inherit (config.services) aiStack;
          inherit (config.home) username;
        };

        # allow/ask from the shared formatter, plus the deny overlay that trims
        # redundant hosted-connector and unused built-in tool schemas. Body in
        # ./claude/permissions.nix to keep this file under the file-size limit.
        permissions = import ./claude/permissions.nix { inherit formatters permissions; };

        skillOverrides =
          if builtins.pathExists skillOverridesFile then
            (lib.importJSON skillOverridesFile).skillOverrides or { }
          else
            { };

        additionalDirectories =
          (import ./claude/settings-paths.nix) ++ (userConfig.extraTrustedPaths or [ ]);

        sandbox = {
          enabled = false;
        };
      };

      # Warn-only settings.json schema check (nix-claude-code's own
      # validate-settings.sh; never blocks activation, adds a small
      # network dependency for check-jsonschema + the schema fetch).
      # Off upstream by design; on here so schema drift actually surfaces.
      validateSettings.enable = true;

      # Auto-mode classifier configuration (top-level `autoMode` in settings.json).
      # Prose rules describing trusted infrastructure (environment) plus the
      # classifier allow/soft_deny overrides, so routine internal actions
      # aren't flagged and destructive ones still ask. See ./claude/automode.nix.
      autoMode = import ./claude/automode.nix {
        inherit lib;
        userConfig = userConfig // {
          user = (userConfig.user or { }) // {
            fullName = userConfig.user.fullName or "JacobPEvans";
          };
        };
      };

      # MCP Servers - deployed to ~/.claude.json via home.activation.
      # Shared definitions are owned by modules/mcp and rendered per-client here.
      inherit mcpServers;
      inherit mcpServerNames;

      # Statusline and event hooks live in ./claude/session.nix (extracted to
      # keep this file under its file-size cap).
      inherit (claudeSession) statusline hooks;
    };

    home.file = onDemandMcpFiles;
  };
}

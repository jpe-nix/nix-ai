# nix-ai parameters and shared integrations for the upstream Antigravity CLI module.
{
  config,
  lib,
  pkgs,
  ai-llm-prompts,
  nix-claude-code,
  llm-agents,
  ...
}:

let
  cfg = config.programs.antigravity-cli;
  inherit (import ../vars/ai-stack.nix) agentDefaults;
  homeDir = config.home.homeDirectory;
  gitDir = config.userConfig.paths.git;

  mcpClient = import ./mcp/client.nix { inherit lib; };
  clientOptions = mcpClient.mkClientOptions "Antigravity CLI";
  aiCommon = import ./common {
    inherit config lib nix-claude-code;
  };
  inherit (aiCommon) permissions formatters;

  componentModule = lib.types.submodule {
    options = {
      name = lib.mkOption { type = lib.types.str; };
      source = lib.mkOption { type = lib.types.path; };
    };
  };

  extensionModule = lib.types.submodule {
    options = {
      description = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = "Extension description";
      };
      mcpServers = lib.mkOption {
        type = lib.types.attrsOf lib.types.attrs;
        default = { };
        description = "MCP servers provided by this extension";
      };
      commands = lib.mkOption {
        type = lib.types.attrsOf lib.types.path;
        default = { };
        description = "Commands within this extension (name to TOML file)";
      };
    };
  };

  skillRoot =
    if config.programs.agentSkills.root == "agents" then ".agents/skills" else ".codex/skills";
  fastSubagentSkillDir =
    config.programs.agentSkills.deployedSkillPaths."${skillRoot}/fast-subagent" or null;
  fastSubagentPermissions =
    if fastSubagentSkillDir == null then
      [ ]
    else
      [
        "read_file(${fastSubagentSkillDir}/SKILL.md)"
        "read_file(${fastSubagentSkillDir}/scripts/fast-subagent.sh)"
        "command(${homeDir}/${skillRoot}/fast-subagent/scripts/fast-subagent.sh)"
      ];

  # Antigravity checks the resolved Home Manager store path for instruction files.
  hmStorePath =
    file:
    let
      source = toString file.source;
    in
    if builtins.hasContext source then
      source
    else
      builtins.path {
        path = file.source;
        name = config.lib.strings.storeFileName (baseNameOf source);
      };
  instructionPermissions = lib.mapAttrsToList (_: file: "read_file(${hmStorePath file})") (
    lib.filterAttrs (
      _: file:
      builtins.match "\\.agents/[^/]+\\.md" file.target != null
      || builtins.match "\\.gemini/(antigravity-cli/)?AGENTS\\.md" file.target != null
    ) config.home.file
  );

  # A headless worker reads files under the git workspace root without prompting.
  workspacePermissions = [
    "read_file(${gitDir})"
  ];

  # An enabled A2A agent's bridge tools run without a prompt, as Claude Code allows mcp__<name>__*.
  a2aPermissions = lib.mapAttrsToList (name: _: "mcp(${name}/*)") (
    lib.filterAttrs (_: agent: agent.enable) config.programs.aiMcp.a2aAgents
  );

  commandRules =
    commands: map (command: "command(${command})") (formatters.utils.flattenCommands commands);

  defaultTrustedWorkspaces = [
    "${homeDir}/.config/nix"
    "${homeDir}/.config"
    "${homeDir}/.gemini"
    "${homeDir}/.antigravity"
    "${homeDir}/.claude"
    gitDir
  ];

  mcpServers = mcpClient.renderServers {
    inherit (config.programs.aiMcp)
      enabledServers
      facadeCanary
      facadeCanaryClients
      facadeServer
      ;
    excluded = cfg.excludedMcpServers;
    normalize = server: formatters.utils.normalizeMcpServer (mcpClient.bridgeEnvHeaders pkgs server);
    client = "antigravity-cli";
    inherit (cfg) callerId;
    callerRegistry = config.programs.aiMcp.callerRegistry;
  };

  facadeCanarySelected =
    config.programs.aiMcp.facadeCanary || config.programs.aiMcp.facadeCanaryClients.antigravity-cli;

  instructions = import ../lib/catalog-instructions.nix { inherit ai-llm-prompts pkgs; };
  commandsDir = "${instructions.src}/agentsmd/commands";

  processCommandFile =
    fileName:
    let
      outName = lib.replaceStrings [ ".md" ] [ ".toml" ] fileName;
      commandFile = "${instructions.pkg}/agentsmd/commands/${fileName}";
      generatedCommand =
        pkgs.runCommand "antigravity-command-${outName}"
          {
            nativeBuildInputs = [ pkgs.python3 ];
          }
          ''
            ${pkgs.python3}/bin/python - \
              ${lib.escapeShellArg commandFile} \
              "$out" \
              ${lib.escapeShellArg fileName} <<'PY'
            import sys

            source, destination, file_name = sys.argv[1:]
            with open(source, encoding="utf-8") as command_file:
                file_content = command_file.read()

            lines = file_content.split("\n")
            second_delimiter = next(
                (index for index, line in enumerate(lines[1:], start=1) if line.strip() == "---"),
                None,
            )
            has_frontmatter = len(lines) >= 3 and lines[0].strip() == "---" and second_delimiter is not None
            if has_frontmatter:
                frontmatter = lines[1:second_delimiter]
                content = "\n".join(lines[second_delimiter + 1 :])
            else:
                frontmatter = []
                content = file_content

            description = next(
                (line.strip()[len("description:") :].strip() for line in frontmatter if line.strip().startswith("description:")),
                f"Custom command generated from {file_name}",
            )
            safe_description = description.replace("\\", "\\\\").replace('"', '\\"')
            safe_content = content.strip().replace('"""', '""\\"')
            with open(destination, "w", encoding="utf-8") as output:
                output.write(f'description = "{safe_description}"\nprompt = """\n{safe_content}\n"""\n')
            PY
          '';
    in
    {
      name = "${cfg.settingsDir}/commands/${outName}";
      value = {
        source = generatedCommand;
        force = true;
      };
    };

  commandFiles =
    if builtins.pathExists commandsDir then
      builtins.attrNames (
        lib.filterAttrs (name: kind: kind == "regular" && lib.hasSuffix ".md" name) (
          builtins.readDir commandsDir
        )
      )
    else
      [ ];

  mkExtensionFiles =
    name: extension:
    let
      manifest = builtins.toJSON {
        inherit name;
        inherit (extension) description;
        mcpServers = if facadeCanarySelected then { } else extension.mcpServers;
      };
      commandFiles = lib.mapAttrs' (
        commandName: path:
        lib.nameValuePair "${cfg.settingsDir}/extensions/${name}/commands/${commandName}.toml" {
          source = path;
          force = true;
        }
      ) extension.commands;
    in
    {
      "${cfg.settingsDir}/extensions/${name}/antigravity-extension.json" = {
        text = manifest;
        force = true;
      };
    }
    // commandFiles;

  extensionFiles = lib.concatMapAttrs mkExtensionFiles cfg.extensions;

  trustedWorkspaces = lib.unique (defaultTrustedWorkspaces ++ cfg.trustedFolders);
  allowRules = lib.unique (
    commandRules permissions.allow
    ++ fastSubagentPermissions
    ++ instructionPermissions
    ++ workspacePermissions
    ++ a2aPermissions
  );
  askRules = lib.unique (commandRules permissions.ask);
  denyRules = lib.unique (commandRules permissions.deny);
in
{
  options.programs.antigravity-cli = {
    inherit (clientOptions)
      callerId
      excludedMcpServers
      mcpServerNames
      ;

    commands = {
      fromFlakeInputs = lib.mkOption {
        type = lib.types.listOf componentModule;
        default = [ ];
        description = "Command TOML files sourced from flake inputs";
      };
      local = lib.mkOption {
        type = lib.types.attrsOf lib.types.path;
        default = { };
        description = "Local command TOML files (name to path)";
      };
    };

    extensions = lib.mkOption {
      type = lib.types.attrsOf extensionModule;
      default = { };
      description = "Nix-managed Antigravity extensions";
    };

    trustedFolders = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Additional workspaces trusted by Antigravity CLI";
    };

    defaultModel = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Optional Antigravity CLI model written to settings.model";
    };
  };

  config = {
    programs.antigravity-cli = {
      enable = lib.mkDefault true;
      callerId = "antigravity-cli";
      package = lib.mkDefault llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.antigravity-cli;
      validateSettings.enable = true;
      # No session starts a swarm unless the user asked, or launches a costlier agent.
      guards = {
        allowedModel = agentDefaults.agy.model;
        swarmPolicy = "explicit-command-only";
        preventModelEscalation = true;
        # The allowed model is the only ranked one, so the guard denies every other model as unknown.
        # The guard compares names without their effort suffix.
        modelRanks = [ (lib.removeSuffix "-${agentDefaults.agy.effort}" agentDefaults.agy.model) ];
      };
      mcpServerNames = lib.attrNames mcpServers;
      inherit mcpServers;
      settings = {
        inherit trustedWorkspaces;
        # A headless worker cannot answer a prompt. Its commands start in the sandbox, which gives them
        # the workspace and temp directories, and no network. A command with an allow rule can also
        # run outside the sandbox without a prompt.
        enableTerminalSandbox = true;
        toolPermission = "proceed-in-sandbox";
        permissions = {
          allow = allowRules;
          ask = askRules;
          deny = denyRules;
        };
      }
      // lib.optionalAttrs (cfg.defaultModel != null) {
        model = cfg.defaultModel;
      };
    };

    home.sessionVariables = lib.mkIf (cfg.enable && (config.programs.litellmLocal.enable or false)) {
      GOOGLE_GEMINI_BASE_URL = lib.removeSuffix "/v1" config.services.aiStack.localRouterUrl;
    };

    home.file = lib.mkIf cfg.enable (
      builtins.listToAttrs (
        map (component: {
          name = "${cfg.settingsDir}/commands/${component.name}.toml";
          value = {
            inherit (component) source;
            force = true;
          };
        }) cfg.commands.fromFlakeInputs
      )
      // lib.mapAttrs' (
        name: path:
        lib.nameValuePair "${cfg.settingsDir}/commands/${name}.toml" {
          source = path;
          force = true;
        }
      ) cfg.commands.local
      // builtins.listToAttrs (map processCommandFile commandFiles)
      // extensionFiles
    );
  };
}

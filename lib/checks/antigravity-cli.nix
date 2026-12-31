# Regression checks for the nix-agy option surface and nix-ai parameters.
{
  pkgs,
  hmConfig,
  mkHmConfig,
}:

let
  inherit (pkgs) lib;
  helpers = import ./helpers.nix { inherit pkgs; };
  agyDefaults = (import ../../vars/ai-stack.nix).agentDefaults.agy;
  cfg = hmConfig.config.programs.antigravity-cli;
  settings = cfg.generatedSettings;
  hmConfigMcp = mkHmConfig [
    {
      programs.aiMcp.servers.agy-remote-fixture = {
        type = "http";
        url = "https://mcp.example.invalid/fixture";
      };
    }
  ];
  mcpCfg = hmConfigMcp.config.programs.antigravity-cli;
  hmConfigA2a = mkHmConfig [
    {
      programs.aiMcp.a2aAgents.youtrack-clerk.enable = true;
    }
  ];
  a2aAllow = hmConfigA2a.config.programs.antigravity-cli.generatedSettings.permissions.allow;
  mcpServers = mcpCfg.generatedMcpConfig.mcpServers or { };
  remoteServers = builtins.filter (
    server: builtins.isAttrs server && (server ? serverUrl || server ? httpUrl)
  ) (builtins.attrValues mcpServers);
  obsoleteSettingsKeys = [
    "agents"
    "context"
    "experimental"
    "general"
    "hooks"
    "mcpServers"
    "policyPaths"
    "security"
    "tools"
  ];
  hasHttpUrl =
    value:
    if builtins.isAttrs value then
      value ? httpUrl || builtins.any hasHttpUrl (builtins.attrValues value)
    else if builtins.isList value then
      builtins.any hasHttpUrl value
    else
      false;
  expectedTrustedWorkspaces = lib.unique [
    "${hmConfig.config.home.homeDirectory}/.config/nix"
    "${hmConfig.config.home.homeDirectory}/.config"
    "${hmConfig.config.home.homeDirectory}/.gemini"
    "${hmConfig.config.home.homeDirectory}/.antigravity"
    "${hmConfig.config.home.homeDirectory}/.claude"
    hmConfig.config.userConfig.paths.git
  ];

  hmConfigNativeHooks = mkHmConfig [
    {
      programs.antigravity-cli.nativeHooks.fixture.PreInvocation = [
        { command = "fixture-command"; }
      ];
    }
  ];
  hooksPath = "${hmConfigNativeHooks.config.programs.antigravity-cli.nativeConfigDir}/hooks.json";
  hooksSource = toString hmConfigNativeHooks.config.home.file.${hooksPath}.source;
  hooksExpected = builtins.toJSON hmConfigNativeHooks.config.programs.antigravity-cli.nativeHooks;

  hmConfigIdeOnly = mkHmConfig [
    {
      programs.antigravity-cli.enable = false;
      programs.antigravity-ide.enable = true;
    }
  ];

  agyModelPolicyStub = pkgs.writeShellApplication {
    name = "agy";
    text = builtins.readFile ./scripts/agy-stub.sh;
  };
  hmConfigAgyModelPolicy = mkHmConfig [
    {
      # This check exercises only the agy wrapper. The shared launcher package
      # includes every enabled CLI, so keep unrelated launchers out of its closure.
      programs = {
        claude.enable = lib.mkForce false;
        codex.enable = lib.mkForce false;
        antigravity-cli.package = agyModelPolicyStub;
      };
    }
  ];
  agyLauncherPackage =
    lib.findFirst (package: (package.name or "") == "agent-cli-launchers")
      (throw "agent-cli-launchers package missing from Antigravity fixture")
      hmConfigAgyModelPolicy.config.home.packages;
  agyLauncher = "${agyLauncherPackage}/bin/agy";
in
{
  antigravity-cli-options-regression = helpers.mkOptionsRegression {
    label = "Antigravity CLI";
    checkName = "check-antigravity-cli-options-regression";
    inherit cfg;
    expectedOptions = [
      "agentMode"
      "binaryPath"
      "callerId"
      "commands"
      "defaultModel"
      "enable"
      "excludedMcpServers"
      "extensions"
      "generatedMcpConfig"
      "generatedSettings"
      "guards"
      "keybindings"
      "mcpServerNames"
      "mcpServers"
      "nativeConfigDir"
      "nativeHooks"
      "package"
      "settings"
      "settingsDir"
      "trustedFolders"
      "validateSettings"
    ];
  };

  antigravity-cli-defaults-regression = helpers.mkDefaultsRegression {
    label = "Antigravity CLI";
    checkName = "check-antigravity-cli-defaults-regression";
    checks = [
      {
        name = "antigravity-cli.enable";
        actual = cfg.enable;
        expected = true;
      }
      {
        name = "antigravity-cli.agentMode";
        actual = cfg.agentMode;
        expected = "auto";
      }
      {
        name = "antigravity-cli.callerId is its registered gateway caller";
        actual = cfg.callerId;
        expected = "antigravity-cli";
      }
      {
        name = "antigravity-cli.guards.allowedModel";
        actual = cfg.guards.allowedModel;
        expected = agyDefaults.model;
      }
      {
        name = "antigravity-cli.guards.modelRanks";
        actual = cfg.guards.modelRanks;
        expected = [ (lib.removeSuffix "-${agyDefaults.effort}" agyDefaults.model) ];
      }
      {
        name = "Claude Code exports the Antigravity model from the registry";
        actual = hmConfig.config.programs.claude.settings.env.AGY_MODEL;
        expected = agyDefaults.model;
      }
      {
        name = "Claude Code exports the configured Antigravity Sonnet model";
        actual = hmConfig.config.programs.claude.settings.env.AGY_SONNET_MODEL;
        expected = agyDefaults.sonnetModel;
      }
      {
        name = "antigravity-cli.guards.swarmPolicy";
        actual = cfg.guards.swarmPolicy;
        expected = "explicit-command-only";
      }
      {
        name = "antigravity-cli.guards.preventModelEscalation";
        actual = cfg.guards.preventModelEscalation;
        expected = true;
      }
      {
        name = "antigravity-cli.nativeHooks.agyAgentGuard PreToolUse";
        actual = builtins.length (cfg.nativeHooks.agyAgentGuard.PreToolUse or [ ]) > 0;
        expected = true;
      }
      {
        name = "antigravity-cli.validateSettings.enable";
        actual = cfg.validateSettings.enable;
        expected = true;
      }
      {
        # nix-agy's binaryPath defaults to null; the launcher must fall back to the package.
        name = "agent launcher target for agy is the package binary";
        actual = lib.hasInfix (builtins.unsafeDiscardStringContext "${cfg.package}/bin/agy") (
          builtins.unsafeDiscardStringContext hmConfig.config.home.activation.agentLauncherTargets.data
        );
        expected = true;
      }
      {
        name = "antigravity-cli starts commands in its sandbox and allows no unsandboxed rule";
        actual = {
          inherit (settings) enableTerminalSandbox toolPermission;
          sandboxExits = builtins.filter (
            rule: builtins.match "(read_url|execute_url|unsandboxed)\\(.*" rule != null
          ) settings.permissions.allow;
        };
        expected = {
          enableTerminalSandbox = true;
          toolPermission = "proceed-in-sandbox";
          sandboxExits = [ ];
        };
      }
      {
        name = "antigravity-cli.trustedWorkspaces";
        actual = settings.trustedWorkspaces;
        expected = expectedTrustedWorkspaces;
      }
      {
        name = "antigravity-cli.generatedSettings inline MCP absent";
        actual = builtins.hasAttr "mcpServers" settings;
        expected = false;
      }
      {
        name = "antigravity-cli.generatedSettings has no Gemini CLI-only keys";
        actual = lib.intersectAttrs (lib.genAttrs obsoleteSettingsKeys (_: true)) settings;
        expected = { };
      }
    ];
  };

  antigravity-cli-native-permissions =
    let
      allow = settings.permissions.allow;
      deny = settings.permissions.deny;
      expectedDeny = [
        # agy matches command targets by literal token prefix, so no wildcard.
        "command(diskutil eraseDisk)"
        "command(mkfs)"
      ];
    in
    assert
      builtins.all (path: builtins.elem "read_file(${path})" allow) [
        "/nix/store"
        "/etc/profiles/per-user"
        "/run/current-system"
        "${hmConfig.config.home.homeDirectory}/.gemini/antigravity-cli/skills"
      ]
      || throw "Antigravity's sandbox must be able to read the folders its shell and tools start from";
    assert builtins.any (rule: lib.hasPrefix "command(" rule) allow;
    assert
      builtins.all (rule: builtins.elem rule deny) expectedDeny
      || throw "Antigravity deny rules missing ${builtins.toJSON expectedDeny}; first rendered: ${builtins.toJSON (lib.take 12 deny)}";
    assert builtins.all (rule: lib.hasPrefix "command(" rule) deny;
    helpers.mkMarker "check-antigravity-cli-native-permissions" "Antigravity settings use native permission rules for allowed reads, helper commands, and shared hard denies";

  antigravity-cli-a2a-permissions =
    assert
      builtins.elem "mcp(youtrack-clerk/*)" a2aAllow
      || throw "Antigravity allow rules miss the enabled A2A agent youtrack-clerk";
    assert
      !(builtins.elem "mcp(youtrack-clerk/*)" settings.permissions.allow)
      || throw "Antigravity allows youtrack-clerk while the agent is disabled";
    helpers.mkMarker "check-antigravity-cli-a2a-permissions" "Antigravity allows the tools of each enabled A2A agent and no other";

  antigravity-cli-mcp-config =
    assert
      builtins.hasAttr "agy-remote-fixture" mcpServers
      || throw "Antigravity native MCP config is missing the fixture server: ${builtins.toJSON (builtins.attrNames mcpServers)}";
    assert remoteServers != [ ] || throw "Antigravity MCP fixture must include a remote server";
    assert
      builtins.all (server: server ? serverUrl && !(server ? httpUrl)) remoteServers
      || throw "Antigravity remote MCP servers must use serverUrl";
    assert !(hasHttpUrl mcpCfg.generatedMcpConfig) || throw "Antigravity MCP config contains httpUrl";
    helpers.mkMarker "check-antigravity-cli-mcp-config" "Antigravity MCP servers render to the native config with serverUrl endpoints";

  antigravity-cli-mcp-writer-ownership =
    let
      cliMcpActivation = hmConfigMcp.config.home.activation.mergeAntigravityMcp.data;
      defaultIdeActivation = hmConfigMcp.config.home.activation.mergeAntigravityIdeSettings.data;
      ideOnlyActivation = hmConfigIdeOnly.config.home.activation.mergeAntigravityIdeSettings.data;
    in
    assert lib.hasInfix "mcp_config.json" cliMcpActivation;
    assert !(lib.hasInfix "mcp_config.json" defaultIdeActivation);
    assert lib.hasInfix "mcp_config.json" ideOnlyActivation;
    helpers.mkMarker "check-antigravity-cli-mcp-writer-ownership" "nix-agy owns mcp_config.json when the CLI is enabled, and the IDE owns it by itself otherwise";

  antigravity-cli-native-hooks =
    pkgs.runCommand "check-antigravity-cli-native-hooks"
      {
        nativeBuildInputs = [ pkgs.jq ];
        source = hooksSource;
        expected = hooksExpected;
        passAsFile = [ "expected" ];
      }
      ''
        jq -S . "$source" > actual.json
        jq -S . "$expectedPath" > expected.json
        cmp actual.json expected.json
        touch "$out"
      '';

  # Claude models are unranked, so the guard treats them as unknown and denies them.
  antigravity-cli-guard-denies-claude =
    let
      guardCommand = lib.findFirst (lib.hasInfix "agy-agent-guard") (throw "agyAgentGuard hook missing") (
        lib.concatMap (entry: map (hook: hook.command) entry.hooks) cfg.nativeHooks.agyAgentGuard.PreToolUse
      );
      payload =
        caller: target:
        builtins.toJSON {
          modelName = caller;
          toolCall = {
            id = "fixture";
            name = "invoke_subagent";
            args.model = target;
          };
        };
    in
    pkgs.runCommand "check-antigravity-cli-guard-denies-claude"
      {
        nativeBuildInputs = [ pkgs.jq ];
        upgrade = payload agyDefaults.model "other-tier-model";
        caller = payload "other-tier-model" agyDefaults.model;
        same = payload agyDefaults.model agyDefaults.model;
      }
      ''
        decide() { printf '%s' "$1" | ${guardCommand} | jq -r .decision; }
        test "$(decide "$upgrade")" = deny
        test "$(decide "$caller")" = deny
        test "$(decide "$same")" = allow
        touch "$out"
      '';

  antigravity-cli-settings-json = builtins.seq hmConfig.activationPackage.drvPath (
    helpers.mkMarker "check-antigravity-cli-settings-json" "Antigravity settings activation package evaluates successfully"
  );

  antigravity-cli-model-policy-launcher =
    pkgs.runCommand "check-antigravity-cli-model-policy-launcher" { }
      ''
        ${pkgs.bash}/bin/bash ${./scripts/agy-model-policy-test.sh} ${lib.escapeShellArg agyLauncher} ${lib.escapeShellArg agyDefaults.model} ${lib.escapeShellArg agyDefaults.sonnetModel} ${lib.escapeShellArg agyDefaults.effort}
        touch "$out"
      '';
}

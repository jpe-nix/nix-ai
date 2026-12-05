# Regression checks for the nix-agy option surface and nix-ai parameters.
{
  pkgs,
  hmConfig,
  mkHmConfig,
}:

let
  inherit (pkgs) lib;
  helpers = import ./helpers.nix { inherit pkgs; };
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
    text = ''
      printf '%s\n' "$@"
    '';
  };
  hmConfigAgyModelPolicy = mkHmConfig [
    {
      programs.antigravity-cli.package = agyModelPolicyStub;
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
        name = "antigravity-cli.callerId unset (no gateway-key launcher wrap)";
        actual = cfg.callerId;
        expected = null;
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
        name = "antigravity-cli.guards.modelRanks has no Claude models";
        actual = builtins.filter (lib.hasPrefix "claude") cfg.guards.modelRanks;
        expected = [ ];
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
    assert builtins.any (rule: lib.hasPrefix "read_file(" rule) allow;
    assert builtins.any (rule: lib.hasPrefix "command(" rule) allow;
    assert
      builtins.all (rule: builtins.elem rule deny) expectedDeny
      || throw "Antigravity deny rules missing ${builtins.toJSON expectedDeny}; first rendered: ${builtins.toJSON (lib.take 12 deny)}";
    assert builtins.all (rule: lib.hasPrefix "command(" rule) deny;
    helpers.mkMarker "check-antigravity-cli-native-permissions" "Antigravity settings use native permission rules for allowed reads, helper commands, and shared hard denies";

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
        upgrade = payload "gemini-4-hydrogen-medium" "claude-sonnet-4.6";
        caller = payload "claude-opus-4.6" "gemini-3.6-flash-medium";
        same = payload "gemini-4-hydrogen-medium" "gemini-4-hydrogen-medium";
      }
      ''
        decide() { printf '%s' "$1" | ${guardCommand} | jq -r .decision; }
        test "$(decide "$upgrade")" = deny
        test "$(decide "$caller")" = deny
        test "$(decide "$same")" = allow
        touch "$out"
      '';

  antigravity-cli-settings-json = builtins.seq hmConfig.activationPackage (
    helpers.mkMarker "check-antigravity-cli-settings-json" "Antigravity settings activation package evaluates successfully"
  );

  antigravity-cli-model-policy-launcher =
    pkgs.runCommand "check-antigravity-cli-model-policy-launcher"
      {
        inherit agyLauncher;
      }
      ''
        set -eu
        workdir="$(mktemp -d)"
        trap 'rm -rf "$workdir"' EXIT

        output="$($agyLauncher --print=hi)"
        expected="$(printf '%s\n' --model gemini-4-hydrogen-medium --effort medium --print=hi)"
        if [ "$output" != "$expected" ]; then
          printf 'default invocation mismatch\nexpected:\n%s\nactual:\n%s\n' "$expected" "$output" >&2
          exit 1
        fi

        status=0
        "$agyLauncher" --model claude-opus-5-5-high >"$workdir/claude.out" 2>"$workdir/claude.err" || status=$?
        if [ "$status" -ne 2 ] || [ -s "$workdir/claude.out" ]; then
          printf 'Claude model invocation returned %s or ran the stub\n' "$status" >&2
          exit 1
        fi
        if [ "$(cat "$workdir/claude.err")" != 'agy: Claude models are not allowed' ]; then
          printf 'Claude model refusal message mismatch\n' >&2
          exit 1
        fi

        status=0
        "$agyLauncher" --model=Claude-Sonnet-5-5-medium >"$workdir/claude-equals.out" 2>"$workdir/claude-equals.err" || status=$?
        if [ "$status" -ne 2 ] || [ -s "$workdir/claude-equals.out" ]; then
          printf 'Claude model equals invocation returned %s or ran the stub\n' "$status" >&2
          exit 1
        fi

        output="$($agyLauncher --model gemini-4-hydrogen-high --effort high -p x)"
        expected="$(printf '%s\n' --model gemini-4-hydrogen-high --effort high -p x)"
        if [ "$output" != "$expected" ]; then
          printf 'explicit model invocation mismatch\nexpected:\n%s\nactual:\n%s\n' "$expected" "$output" >&2
          exit 1
        fi

        touch "$out"
      '';
}

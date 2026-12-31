{
  config,
  lib,
  pkgs,
  nix-claude-code-launcher-src,
  nix-codex-launcher-src,
  nix-agy,
  agentNofile,
  ...
}:
let
  mcpClient = import ./mcp/client.nix { inherit lib; };
  inherit (import ../vars/ai-stack.nix) agentDefaults;
  tools = {
    claude = {
      renderer = import "${nix-claude-code-launcher-src}/lib/mk-launcher.nix";
      cfg = config.programs.claude or { };
    };
    codex = {
      renderer = import "${nix-codex-launcher-src}/lib/mk-launcher.nix";
      cfg = config.programs.codex or { };
    };
    agy = {
      renderer = nix-agy.lib.mkLauncher;
      cfg = config.programs.antigravity-cli or { };
    };
  };
  enabled = lib.filterAttrs (_: tool: tool.cfg.enable or false) tools;
  gatewayFor =
    tool:
    let
      callerId = tool.cfg.callerId or null;
      hook = config.programs.aiMcp.gatewayKeyLaunchPrefixFor;
    in
    if hook == null || callerId == null then
      null
    else
      let
        env = mcpClient.callerKeyEnvFor {
          inherit callerId;
          inherit (config.programs.aiMcp) callerRegistry;
        };
      in
      {
        inherit callerId env;
        prefix = hook { inherit callerId env; };
      };
  # A binaryPath option that is declared but left null counts as unset.
  realExecutableFor =
    name: tool:
    if (tool.cfg.binaryPath or null) != null then
      tool.cfg.binaryPath
    else if (tool.cfg.package or null) != null then
      "${tool.cfg.package}/bin/${name}"
    else
      throw "agent-launchers: ${name} has neither binaryPath nor package";
  agyModelPolicyWrapperFor =
    target:
    pkgs.writeShellApplication {
      name = "agy-model-policy";
      runtimeEnv = {
        REAL_AGY = target;
        AGY_DEFAULT_MODEL = agentDefaults.agy.model;
        AGY_SONNET_MODEL = agentDefaults.agy.sonnetModel;
        AGY_DEFAULT_EFFORT = agentDefaults.agy.effort;
      };
      text = builtins.readFile ./scripts/agy-model-policy.sh;
    };
  claudeSessionNameWrapperFor =
    target:
    pkgs.writeShellApplication {
      name = "claude-session-name";
      runtimeInputs = [ pkgs.jq ];
      runtimeEnv.REAL_CLAUDE = target;
      text = builtins.readFile ./scripts/claude-session-name.sh;
    };
  executableFor =
    name: tool:
    let
      target = realExecutableFor name tool;
    in
    if name == "agy" then
      "${agyModelPolicyWrapperFor target}/bin/agy-model-policy"
    else if name == "claude" then
      "${claudeSessionNameWrapperFor target}/bin/claude-session-name"
    else
      target;
  gatewayWrapperFor =
    name: target: gateway:
    pkgs.writeShellScript "${name}-gateway-launcher" ''
      if [ -n "''${${gateway.env}:-}" ]; then
        exec ${lib.escapeShellArg target} "$@"
      fi
      exec ${lib.escapeShellArgs gateway.prefix} ${lib.escapeShellArg target} "$@"
    '';
  rendered = lib.mapAttrs (
    name: tool:
    let
      target = executableFor name tool;
      gateway = gatewayFor tool;
      wrapper = if gateway == null then null else gatewayWrapperFor name target gateway;
    in
    {
      package = tool.renderer {
        inherit pkgs;
        nofile = agentNofile;
        executable = if wrapper == null then target else "${wrapper}";
      };
      inherit wrapper;
    }
  ) enabled;
  packages = lib.mapAttrsToList (_: value: value.package) rendered;
  gatewayWrappers = lib.filterAttrs (_: wrapper: wrapper != null) (
    lib.mapAttrs (_: value: value.wrapper) rendered
  );
  checkTargets = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (
      name: tool:
      let
        target = realExecutableFor name tool;
        message = "WARNING: agent launcher '${name}' target is missing or not executable: ${target}";
      in
      ''
        if [ ! -x ${lib.escapeShellArg target} ]; then
          # Warn rather than abort: a failed activation mid-switch leaves a half-applied generation.
          printf '%s\n' ${lib.escapeShellArg message} >&2
        fi
      ''
    ) enabled
  );
  launchers = pkgs.symlinkJoin {
    name = "agent-cli-launchers";
    paths = packages;
    passthru = {
      launchers = packages;
      inherit gatewayWrappers;
    };
  };
in
{
  config = lib.mkIf (packages != [ ]) {
    home = {
      packages = [ (lib.hiPrio launchers) ];
      sessionPath = [ "${launchers}/bin" ];
      activation.agentLauncherTargets = lib.hm.dag.entryAfter [ "writeBoundary" ] checkTargets;
    };

    programs.zsh.initContent = lib.mkAfter ''
      export PATH=${lib.escapeShellArg "${launchers}/bin"}:"$PATH"
    '';
  };
}

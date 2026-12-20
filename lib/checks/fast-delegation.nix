# Rendered fast-subagent access for Codex and Antigravity CLI.
{ pkgs, mkHmConfig }:
let
  sandboxDefaults = import ../../modules/codex/sandbox-defaults.nix;
  hmConfig = mkHmConfig [
    {
      programs = {
        agentSkills.root = "agents";
        codex.networkProxyDomains = [ "api.example.test" ];
        litellmLocal.enable = true;
      };
      services.aiStack = {
        llmEndpoint = "router";
        llmRouterEndpoint = "http://127.0.0.1/v1";
        llmEndpointTokenFile = "/tmp/test-router-token";
      };
    }
  ];
  skillRoot =
    if hmConfig.config.programs.agentSkills.root == "agents" then ".agents/skills" else ".codex/skills";
  skillDir = hmConfig.config.programs.agentSkills.deployedSkillPaths."${skillRoot}/fast-subagent";
  helperPath = "${hmConfig.config.home.homeDirectory}/${skillRoot}/fast-subagent/scripts/fast-subagent.sh";
  antigravityAllow = hmConfig.config.programs.antigravity-cli.generatedSettings.permissions.allow;
  agentsMd = toString hmConfig.config.home.file.".agents/AGENTS.md".source;
  antigravityPermissions = [
    "read_file(${skillDir}/SKILL.md)"
    "read_file(${skillDir}/scripts/fast-subagent.sh)"
    "command(${helperPath})"
    "read_file(${agentsMd})"
  ];
  proxyAuthority = builtins.head (
    pkgs.lib.strings.splitString "/" (
      pkgs.lib.strings.removePrefix "http://" hmConfig.config.services.aiStack.localRouterUrl
    )
  );
  proxyHost = builtins.head (pkgs.lib.strings.splitString ":" proxyAuthority);
in
{
  codex-fast-subagent-network =
    pkgs.runCommand "check-codex-fast-subagent-network"
      {
        nativeBuildInputs = [
          pkgs.gnugrep
          pkgs.jq
          pkgs.yj
        ];
        activation = hmConfig.config.home.activation.codexConfigMerge.data;
        allowedDomains = builtins.toJSON (
          pkgs.lib.genAttrs ([ proxyHost ] ++ sandboxDefaults.networkProxyDomains) (_: "allow")
          // pkgs.lib.genAttrs hmConfig.config.programs.codex.networkProxyDomains (_: "allow")
        );
        allowedUnixSockets = builtins.toJSON (
          pkgs.lib.genAttrs sandboxDefaults.networkProxyUnixSockets (_: "allow")
        );
        passAsFile = [ "activation" ];
      }
      ''
        toml=$(grep -m1 -oE '/nix/store/[^"[:space:]]*codex-config\.toml' "$activationPath")
        yj -tj < "$toml" > config.json
        jq -e --argjson allowedDomains "$allowedDomains" --argjson allowedUnixSockets "$allowedUnixSockets" '
          .sandbox_workspace_write.network_access == true
          and .features.network_proxy.enabled == true
          and .features.network_proxy.allow_local_binding == true
          and ([.features.network_proxy.domains | keys[] | select(contains("*"))] | length == 0)
          and .features.network_proxy.domains == $allowedDomains
          and .features.network_proxy.unix_sockets == $allowedUnixSockets
        ' config.json >/dev/null
        touch $out
      '';

  antigravity-cli-fast-subagent-permissions =
    assert
      builtins.all (permission: builtins.elem permission antigravityAllow) antigravityPermissions
      || throw "Antigravity native allow rules must include the fast-subagent files, helper command, and shared AGENTS.md";
    assert
      !(builtins.elem "command(doppler)" antigravityAllow)
      || throw "Antigravity native allow rules must not approve Doppler";
    pkgs.runCommand "check-antigravity-cli-fast-subagent-permissions" { } ''
      touch "$out"
    '';
}

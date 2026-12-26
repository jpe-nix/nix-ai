{ pkgs, hmConfig }:
let
  inherit (pkgs) lib;
in
{
  # Inspect the owner-generated JSON at build time, avoiding import-from-derivation.
  herdr-claude-rendered-hooks =
    let
      composed = hmConfig.extendModules {
        modules = [
          {
            programs.claude.hooks = {
              sessionStart = lib.mkForce "printf typed-start";
              refreshMarketplaces = lib.mkForce true;
            };
          }
          {
            programs.claude.hooks.events.SessionStart = [
              {
                hooks = [
                  {
                    type = "command";
                    command = "fixture-caller-one";
                  }
                ];
              }
            ];
          }
          {
            programs.claude.hooks.events.SessionStart = [
              {
                hooks = [
                  {
                    type = "command";
                    command = "fixture-caller-two";
                  }
                ];
              }
            ];
          }
        ];
      };
      legacy = composed.extendModules {
        modules = [
          {
            programs.claude.settings.hooks.SessionStart = [
              {
                hooks = [
                  {
                    type = "command";
                    command = "fixture-legacy";
                  }
                ];
              }
            ];
          }
        ];
      };
      langfuse = hmConfig.extendModules {
        modules = [
          {
            programs.claude.langfuseHook = {
              enable = true;
              baseUrl = "https://fixture-base-url";
            };
          }
        ];
      };
      composedActivation = pkgs.writeText "claude-composed-activation" composed.config.home.activation.claudeSettingsMerge.data;
      legacyActivation = pkgs.writeText "claude-legacy-activation" legacy.config.home.activation.claudeSettingsMerge.data;
      langfuseActivation = pkgs.writeText "claude-langfuse-activation" langfuse.config.home.activation.claudeSettingsMerge.data;
    in
    pkgs.runCommand "check-herdr-claude-rendered-hooks" { nativeBuildInputs = [ pkgs.jq ]; } ''
      set -euo pipefail
      settings_json=$(grep -o '/nix/store/[a-z0-9]*-claude-settings\.json' ${composedActivation} | head -1)
      jq -e '
        [.hooks.SessionStart[]?.hooks[]?.command | select(type == "string")] as $commands |
        ($commands | map(select(contains("herdr-agent-state.sh"))) | length) == 1 and
        ($commands | map(select(contains("session-start.sh"))) | length) == 1 and
        ($commands | map(select(. == "fixture-caller-one")) | length) == 1 and
        ($commands | map(select(. == "fixture-caller-two")) | length) == 1 and
        ($commands | map(select(contains("TOO MANY CLAUDE SESSIONS"))) | length) == 1 and
        any(.hooks.SessionStart[]?.hooks[]?; (.command // "" | contains("session-start.sh")) and .async == true and .timeout == 300)
      ' "$settings_json" >/dev/null
      legacy_json=$(grep -o '/nix/store/[a-z0-9]*-claude-settings\.json' ${legacyActivation} | head -1)
      jq -e '
        [.hooks.SessionStart[]?.hooks[]?.command | select(type == "string")] as $commands |
        ($commands | map(select(. == "fixture-legacy")) | length) == 1 and
        ($commands | map(select(contains("session-start.sh"))) | length) == 0 and
        ($commands | map(select(contains("herdr-agent-state.sh"))) | length) == 1 and
        ($commands | map(select(. == "fixture-caller-one")) | length) == 1 and
        ($commands | map(select(. == "fixture-caller-two")) | length) == 1
      ' "$legacy_json" >/dev/null
      langfuse_json=$(grep -o '/nix/store/[a-z0-9]*-claude-settings\.json' ${langfuseActivation} | head -1)
      jq -e '
        [.hooks.Stop[]?.hooks[]? | select((.command // "") | contains("langfuse_hook.py"))] as $hooks |
        ($hooks | length) == 1 and
        $hooks[0].async == true and
        ($hooks[0].command | contains("LANGFUSE_BASE_URL=https://fixture-base-url")) and
        ($hooks[0].command | contains("LANGFUSE_OTEL_TRACES_EXPORT_PATH=v1/traces")) and
        ($hooks[0].command | contains("CC_LANGFUSE_CAPTURE_IMAGES=false"))
      ' "$langfuse_json" >/dev/null
      touch "$out"
    '';
}

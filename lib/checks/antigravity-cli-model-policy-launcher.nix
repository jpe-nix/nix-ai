{ pkgs, hmConfig }:
let
  cfg = hmConfig.config.programs.antigravity-cli;
  agyDefaults = hmConfig.config.programs.ai.agents.antigravity-cli;
  agyLauncher = cfg.package + "/bin/${agyDefaults.packageName}";
in
{
  antigravity-cli-model-policy-launcher =
    pkgs.runCommand "check-antigravity-cli-model-policy-launcher" { } ''
      ${pkgs.bash}/bin/bash ${./scripts/agy-model-policy-test.sh} ${pkgs.lib.escapeShellArg agyLauncher} ${pkgs.lib.escapeShellArg agyDefaults.model} ${pkgs.lib.escapeShellArg agyDefaults.sonnetModel} ${pkgs.lib.escapeShellArg agyDefaults.effort}
      touch "$out"
    '';
}
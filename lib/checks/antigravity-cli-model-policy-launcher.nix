{
  pkgs,
  hmConfig,
  mkHmConfig,
}:
let
  inherit (pkgs) lib;
  cfg = hmConfig.config.programs.antigravity-cli;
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
  agyDefaults = hmConfigAgyModelPolicy.config.programs.ai.agents.antigravity-cli;
in
{
  antigravity-cli-model-policy-launcher =
    pkgs.runCommand "check-antigravity-cli-model-policy-launcher" { } ''
      ${pkgs.bash}/bin/bash ${./scripts/agy-model-policy-test.sh} ${pkgs.lib.escapeShellArg agyLauncher} ${pkgs.lib.escapeShellArg agyDefaults.model} ${pkgs.lib.escapeShellArg agyDefaults.sonnetModel} ${pkgs.lib.escapeShellArg agyDefaults.effort}
      touch "$out"
    '';
}

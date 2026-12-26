{ pkgs, hmConfig }:
let
  cliHub = builtins.head (
    builtins.filter (
      package: (package.meta.mainProgram or null) == "cli-hub"
    ) hmConfig.config.home.packages
  );
in
{
  cli-hub = pkgs.runCommand "check-cli-hub" { } ''
    ${cliHub}/bin/cli-hub --help >/dev/null
    grep -F 'CLI_HUB_NO_ANALYTICS' ${cliHub}/bin/cli-hub | grep -F '1' >/dev/null
    touch $out
  '';
}

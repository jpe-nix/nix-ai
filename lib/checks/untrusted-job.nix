{ pkgs, hmConfigDarwin }:
let
  cfg = hmConfigDarwin.config;
  installed = builtins.any (package: pkgs.lib.getName package == "untrusted-job") cfg.home.packages;
in
{
  untrusted-job-darwin-package =
    assert installed;
    assert cfg.programs.untrusted-job.disabled;
    assert !(builtins.hasAttr "untrusted-job/config.json" cfg.xdg.configFile);
    pkgs.writeText "untrusted-job-darwin-package" "package installed; connection config remains disabled";
}

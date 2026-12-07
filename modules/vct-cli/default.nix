{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.vctCli;
  cli = import ./packages.nix { inherit pkgs; };
  packages = lib.mapAttrs (_: source: cli.mkCli source) (
    lib.filterAttrs (_: source: source != null) cfg.sources
  );
in
{
  options.programs.vctCli = {
    enable = lib.mkEnableOption "operator CLIs for Cribl and Splunk";

    sources = {
      cribl = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = "Source tree of the Cribl operator CLI";
      };

      splunk = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = "Source tree of the Splunk operator CLI";
      };
    };

    packages = lib.mkOption {
      type = lib.types.attrsOf lib.types.package;
      readOnly = true;
      description = "Operator CLI packages built from the configured source trees";
    };
  };

  config = {
    programs.vctCli.packages = packages;

    warnings = lib.optional (
      cfg.enable && cfg.sources.cribl == null && cfg.sources.splunk == null
    ) "programs.vctCli.enable is true, but no CLI sources are configured";

    home.packages = lib.mkIf cfg.enable (lib.attrValues packages);
  };
}

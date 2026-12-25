# Prefetch missing pinned swap-class model snapshots into HF_HOME on activation.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.mlx;
  catalogData = import ./catalog-data.nix;
  versions = import ../../lib/versions.nix;
  swaps = lib.filterAttrs (_: sel: sel.enable && sel.class == "swap") cfg.catalog;
  swapSpecs = lib.concatMap (
    name:
    let
      entry = catalogData.${name};
    in
    lib.optional (entry ? revision) "${entry.model}@${entry.revision}"
  ) (lib.attrNames swaps);
  prefetchScript = pkgs.writeShellApplication {
    name = "mlx-swap-model-prefetch";
    runtimeInputs = [ pkgs.findutils ];
    text = builtins.readFile ./scripts/swap-model-prefetch.sh;
  };
in
{
  config = lib.mkIf (cfg.enable && swapSpecs != [ ]) {
    home.activation.mlxSwapModelPrefetch = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${lib.getExe prefetchScript} \
        ${pkgs.uv}/bin/uvx \
        ${lib.escapeShellArg versions.huggingfaceHub} \
        ${lib.escapeShellArg cfg.huggingFaceHome} \
        ${lib.concatMapStringsSep " " lib.escapeShellArg swapSpecs} || true
    '';
  };
}

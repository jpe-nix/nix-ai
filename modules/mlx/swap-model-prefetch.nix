# Download the pinned snapshot of each swap-class model on activation. `hf download` skips files that are on disk.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.mlx;
  versions = import ../../lib/versions.nix;
  swapNames = lib.attrNames (lib.filterAttrs (_: sel: sel.enable && sel.class == "swap") cfg.catalog);
  pinned = lib.filter (entry: entry ? revision) (
    map (name: (import ./catalog-data.nix).${name}) swapNames
  );
in
{
  config = lib.mkIf (cfg.enable && pinned != [ ]) {
    home.activation.mlxSwapModelPrefetch = lib.hm.dag.entryAfter [ "writeBoundary" ] (
      lib.concatMapStrings (entry: ''
        run env HF_HOME=${lib.escapeShellArg cfg.huggingFaceHome} HF_HUB_DISABLE_IMPLICIT_TOKEN=1 \
          ${pkgs.uv}/bin/uvx --from huggingface-hub==${versions.huggingfaceHub} \
          hf download ${entry.model} --revision ${entry.revision} --max-workers 1 || true
      '') pinned
    );
  };
}

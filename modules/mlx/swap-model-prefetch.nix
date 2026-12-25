# Download the pinned snapshot of each on-demand model this host serves. `hf download` skips files that are on disk.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.mlx;
  versions = import ../../lib/versions.nix;
  onDemand = lib.filter (contract: contract.onDemand) (lib.attrValues cfg.staticResidentContracts);
  pinned = lib.filter (entry: entry ? revision) (
    map (contract: (import ./catalog-data.nix).${contract.catalogKey}) onDemand
  );
in
{
  config = lib.mkIf (cfg.enable && pinned != [ ]) {
    home.activation.mlxSwapModelPrefetch = lib.hm.dag.entryAfter [ "writeBoundary" ] (
      lib.concatMapStrings (entry: ''
        run env HF_HOME=${lib.escapeShellArg cfg.huggingFaceHome} HF_HUB_DISABLE_IMPLICIT_TOKEN=1 \
          ${pkgs.uv}/bin/uvx --from huggingface-hub==${versions.huggingfaceHub} \
          hf download ${lib.escapeShellArg entry.model} --revision ${lib.escapeShellArg entry.revision} --max-workers 1 || true
      '') pinned
    );
  };
}

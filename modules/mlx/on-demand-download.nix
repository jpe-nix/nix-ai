# Fetch the on-demand (swap-class) models oMLX serves beside the resident.
# A model downloads only while its HF snapshot folder is missing, so a
# populated cache never touches the network.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.mlx;
  versions = import ../../lib/versions.nix;
  # Use the exact TTL set written as oMLX ttl_seconds so the cache matches the
  # server. The default resident (which may itself be an oMLX model) is excluded
  # by omlx-server.nix before it reaches omlxOnDemandTtls.
  onDemandTtls = cfg.omlxOnDemandTtls;
  onDemandModels = lib.attrNames onDemandTtls;
  downloads = map (modelId: {
    inherit modelId;
    revision = cfg.modelRevisions.${modelId} or null;
    snapshotDir = "${cfg.huggingFaceHome}/hub/models--${
      lib.replaceStrings [ "/" ] [ "--" ] modelId
    }/snapshots";
  }) onDemandModels;
  downloadScript = pkgs.writeShellApplication {
    name = "mlx-on-demand-model-download";
    runtimeInputs = [
      pkgs.uv
      pkgs.coreutils
    ];
    text = ''
      export HF_HOME=${lib.escapeShellArg cfg.huggingFaceHome}
      export HF_HUB_DISABLE_IMPLICIT_TOKEN=1
    ''
    + lib.concatMapStringsSep "\n" (
      d:
      let
        revisionFlag = lib.optionalString (d.revision != null) "--revision ${d.revision}";
      in
      ''
        if [ ! -d ${lib.escapeShellArg d.snapshotDir} ]; then
          if ! uvx --from "huggingface-hub==${versions.huggingfaceHub}" hf download ${d.modelId} ${revisionFlag} --max-workers 1; then
            echo "warning: on-demand model ${d.modelId} is not cached and could not be downloaded; the next activation retries" >&2
          fi
        fi
      ''
    ) downloads;
  };
in
{
  config = lib.mkIf (cfg.enable && downloads != [ ]) {
    home.activation.mlxOnDemandModelDownload = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${lib.getExe downloadScript}
    '';
  };
}

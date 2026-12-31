{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.mlx;

  pins = lib.attrValues (import ../../lib/uv-caches.nix);
  limit = cfg.uvCacheLimitGb * 1024 * 1024 * 1024;
  pruneScript = pkgs.writeShellApplication {
    name = "mlx-uv-cache-prune";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.flock
    ];
    text = builtins.readFile ./scripts/uv-cache-prune.sh;
  };
in
{
  options.programs.mlx.uvCacheLimitGb = lib.mkOption {
    type = lib.types.ints.positive;
    default = 32;
    description = "Combined uv cache size in GiB above which activation prunes idle caches.";
  };

  config = lib.mkIf cfg.enable {
    home.activation.mlxUvCachePrune = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${lib.getExe pruneScript} ${pkgs.uv}/bin/uv ${toString limit} ${lib.escapeShellArgs pins} || true
    '';
  };
}

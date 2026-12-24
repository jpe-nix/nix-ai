{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.mlx;

  # writeShellApplication rather than a bare `bash script.sh` in the activation
  # snippet: activation runs with a minimal PATH, and the script calls tail.
  pruneScript = pkgs.writeShellApplication {
    name = "mlx-uv-cache-prune";
    runtimeInputs = [ pkgs.coreutils ];
    text = builtins.readFile ./scripts/uv-cache-prune.sh;
  };
in
{
  # Reclaim stranded uv venvs on every `darwin-rebuild switch`. The rationale
  # lives in the script itself.
  config = lib.mkIf cfg.enable {
    home.activation.mlxUvCachePrune = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${lib.getExe pruneScript} ${pkgs.uv}/bin/uv || true
    '';
  };
}

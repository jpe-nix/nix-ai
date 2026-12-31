# Official mlx_lm.server wrapper carrying the in-process L2 memory limit.
# Split from default.nix for the 12 KB file-size gate. The wrapper body lives
# in scripts/mlx-lm-server.sh; this file only supplies its build-time values.
#
# The whole stack now resolves from the Nix store (python-overlay.nix) instead
# of `uv run --with`. uv minted a COMPLETE ~1.4 GB venv per distinct
# resolution, shared nothing between them (hardlink count 1), and never
# evicted one: 328 GB of cache on the laptop against a 62 GB Nix store for the
# entire system. Every live uv process also held a shared lock on that cache,
# so `uv cache prune` could never take the exclusive lock and exited 0 having
# freed nothing — which is how it grew unnoticed.
{
  pkgs,
  cfg,
  versions,
  uvPythonVersion ? (import ../../lib/python.nix { inherit pkgs; }).pythonVersion,
}:
let
  inherit (pkgs) lib;

  gib = 1024 * 1024 * 1024;

  # mlx (Metal wheel) + mlx-lm + transformers, one atomic set.
  pythonEnv = (import ./python-overlay.nix { inherit pkgs versions; }).withPackages (ps: [
    ps.mlx-lm
    # Required by the remote code of models whose tokenizer is not a plain
    # transformers one — `kimi_linear` imports tiktoken at load time, so without
    # it the server starts, answers /v1/models with 200, and then throws
    # ImportError on the first generation. A model that lists but cannot
    # generate is the failure this line prevents.
    ps.tiktoken
  ]);

  launcher = ./scripts/mlx-lm-launch.py;

  # Substitution is done in pure Nix, NOT with pkgs.replaceVars.
  #
  # replaceVars returns a DERIVATION, so `builtins.readFile` on its result is
  # import-from-derivation: evaluating this attribute has to build
  # mlx-lm-server.sh first. `nix flake check --no-build` refuses to build during
  # evaluation, so every run of the relock workflow died with
  #   error: path '...-mlx-lm-server.sh.drv' is not valid
  # while evaluating MLX_LM_SERVER_EXE in
  # lib/checks/mlx-worker-reap.nix. That broke the only path by which an
  # catalog instructions package release reaches a machine, silently, because
  # dispatch job that triggers the relock still reports success.
  #
  # `builtins.readFile` on the SOURCE PATH is pure and needs no build.
  # replaceStrings propagates string context, so the store references to
  # pythonEnv and launcher survive and the runtime dependency edges are
  # unchanged.
  substitutions = {
    "@memoryLimitBytes@" = toString (cfg.memoryHardLimitGb * gib);
    # Empty string when unset; the script leaves the variable unexported
    # rather than passing an empty limit through to mlx.
    "@cacheLimitBytes@" =
      if cfg.bufferCacheLimitGb == null then "" else toString (cfg.bufferCacheLimitGb * gib);
    "@suppressWiredLimit@" = if cfg.suppressWiredLimit then "1" else "";
    "@pythonEnv@" = "${pythonEnv}";
    "@launcher@" = "${launcher}";
    "@launcherDirectory@" = "${./scripts}";
  };

  rawScript = builtins.readFile ./scripts/mlx-lm-server.sh;
in
{
  prPkg = pkgs.writeShellScriptBin "mlx-lm-pr-server" ''
    export UV_CACHE_DIR="$HOME/${(import ../../lib/uv-caches.nix).mlx-lm-pr}"
    exec ${pkgs.uv}/bin/uvx --python ${uvPythonVersion} --from "${versions.mlxLmPrInstallSpec}" python -m mlx_lm.server "$@"
  '';

  pkg = pkgs.writeShellApplication {
    name = "mlx-lm-server";
    # replaceVars failed loudly when a placeholder went missing. Keep that:
    # a renamed placeholder in the .sh would otherwise reach the shell as a
    # literal @name@ and only surface at runtime.
    text =
      assert lib.all (ph: lib.hasInfix ph rawScript) (builtins.attrNames substitutions);
      builtins.replaceStrings (builtins.attrNames substitutions) (builtins.attrValues substitutions)
        rawScript;
  };
}

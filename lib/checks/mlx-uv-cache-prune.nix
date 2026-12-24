# A running uv program holds the shared cache lock. Activation must then keep
# its environment, and reclaim it once the lock is free.
{
  pkgs,
  src,
}:
{
  mlx-uv-cache-prune =
    pkgs.runCommand "check-mlx-uv-cache-prune"
      {
        nativeBuildInputs = [
          pkgs.python3
          pkgs.uv
        ];
      }
      ''
        export UV_CACHE_DIR="$TMPDIR/cache"
        environment="$UV_CACHE_DIR/environments-v2/live"
        mkdir -p "$environment"
        prune() { bash ${src}/modules/mlx/scripts/uv-cache-prune.sh uv; }

        python3 -c 'import fcntl, sys, time; f = open(sys.argv[1], "a"); fcntl.flock(f, fcntl.LOCK_SH); print("held", flush=True); time.sleep(600)' \
          "$UV_CACHE_DIR/.lock" > held &
        holder=$!
        until grep -q held held; do sleep 0.1; done
        prune
        test -d "$environment"

        kill "$holder"
        wait "$holder" || true
        prune
        test ! -e "$environment"
        touch $out
      '';
}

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
          pkgs.flock
          pkgs.python3
          pkgs.uv
        ];
      }
      ''
        export UV_CACHE_DIR="$TMPDIR/cache"
        export HOME="$TMPDIR"
        python3 - ${src}/modules/mlx/scripts/uv-cache-prune.sh <<'PY'
        import fcntl, os, subprocess, sys
        from pathlib import Path
        pin = "${(import ../uv-caches.nix).litellm}"
        shared, service = Path(os.environ["UV_CACHE_DIR"]), Path.home() / pin
        def prune(limit):
            return subprocess.check_output(["bash", "-x", sys.argv[1], "uv", str(limit), pin], stderr=subprocess.STDOUT, text=True)
        for busy, idle in [(service, shared), (shared, service)]:
            live, stale = [root / "environments-v2/live" for root in (busy, idle)]
            for env in (live, stale):
                env.mkdir(parents=True)
                (env / "data").write_bytes(b"x" * 4096)
            prune(1024 * 1024)
            assert all((env / "data").read_bytes() == b"x" * 4096 for env in (live, stale))
            with (busy / ".lock").open("a") as lock:
                fcntl.flock(lock, fcntl.LOCK_SH)
                measured = [line for line in prune(2048).splitlines() if " du " in line or " cache size " in line]
                assert len(measured) == 1 and str(idle) in measured[0] and str(busy) not in measured[0], measured
                assert live.is_dir() and (live / "data").read_bytes() == b"x" * 4096
                assert not stale.exists()
            prune(1)
            assert not live.exists()
        PY
        touch $out
      '';
}

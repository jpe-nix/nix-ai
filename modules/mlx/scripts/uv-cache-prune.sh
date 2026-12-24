#!/usr/bin/env bash
# Reclaim unused objects from the uv cache, at activation time.
#
# Every distinct `uv run --with` / `uvx` resolution materializes a complete venv
# in the cache (torch + mlx ~= 1.4 GB, nothing shared), and uv never evicts one.
#
# Why activation and not a launchd agent: a rebuild is an operator-initiated
# change with someone watching it. A timer firing on its own is not.
#
# Why no --force: prune removes every cached environment and then every archive
# only those environments used. Each running uv or uvx program holds a shared
# lock on the cache, and prune needs the exclusive one, so that lock is what
# keeps a running program's files in place. --force skips it.
#
# A held lock is normal on a busy host. Wait briefly, then skip: a missed prune
# costs disk that a later rebuild reclaims.
set -euo pipefail

UV="${1:?uv binary path required}"

# uv's own message is the only thing that says why, so it reaches the
# activation log either way.
if prune_output=$(UV_LOCK_TIMEOUT=10 "$UV" cache prune 2>&1); then
  echo "mlx: uv cache pruned: $(tail -n 1 <<<"$prune_output")"
else
  echo "mlx: uv cache prune skipped, cache left as-is:" >&2
  tail -n 3 <<<"$prune_output" >&2
fi

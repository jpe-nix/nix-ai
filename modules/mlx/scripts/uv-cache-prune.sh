#!/usr/bin/env bash
# Activation prunes idle uv caches when their combined size exceeds the limit.
# Running programs hold uv's shared lock, so we never use --force, which skips that lock.
set -euo pipefail

UV="${1:?uv binary path required}"
limit="${2:?cache limit in bytes required}"
shift 2
shared=$("$UV" cache dir)
caches=()
total=0
for dir in "$shared" "$HOME"/.cache/nix-ai-uv/*; do
  [[ -d "$dir" && ($dir == "$shared" || (! -L "$dir" && $dir =~ -[0-9a-f]{64}$)) ]] || continue
  if [[ -f "$dir/.lock" ]] && ! flock -n 9 9<"$dir/.lock"; then
    echo "mlx: skipped busy uv cache $dir"
    continue
  fi
  caches+=("$dir")
  ((total > limit)) && continue
  bytes=$(du -sHB1 -- "$dir" | cut -f1)
  [[ $bytes =~ ^[0-9]+$ ]] || exit 1
  total=$((total + bytes))
done
if ((total <= limit)); then
  ((${#caches[@]} == 0)) || echo "mlx: idle uv caches at or below limit ($total of $limit bytes)"
  exit 0
fi

# Only retired pins discard downloaded wheels. uv takes each exclusive lock
# itself, so a busy cache stays intact and does not block the others.
for dir in "${caches[@]}"; do
  flags=()
  [[ $dir == "$shared" || " $* " == *" ${dir#"$HOME"/} "* ]] || flags=(--ci)
  UV_LOCK_TIMEOUT=0 "$UV" cache prune --quiet --cache-dir "$dir" "${flags[@]}" || continue
  echo "mlx: pruned uv cache $dir"
done

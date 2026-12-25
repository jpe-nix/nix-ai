#!/usr/bin/env bash
# Prefetch pinned swap-class Hugging Face model snapshots when missing.
set -euo pipefail

UVX="${1:?uvx binary path required}"
HF_HUB_VERSION="${2:?huggingface-hub version required}"
HF_HOME_DIR="${3:?HF_HOME directory required}"
shift 3

if [ ! -d "$HF_HOME_DIR" ]; then
  echo "mlx: huggingFaceHome ($HF_HOME_DIR) is not mounted; skipping swap model prefetch" >&2
  exit 0
fi

for spec in "$@"; do
  model_id="${spec%%@*}"
  revision="${spec#*@}"
  repo_dir="$HF_HOME_DIR/hub/models--${model_id//\//--}"
  if [ -d "$repo_dir/snapshots/$revision" ] && [ -z "$(find "$repo_dir/blobs" -name '*.incomplete' -print -quit)" ]; then
    continue
  fi
  if ! HF_HOME="$HF_HOME_DIR" HF_HUB_DISABLE_IMPLICIT_TOKEN=1 \
    "$UVX" --from "huggingface-hub==$HF_HUB_VERSION" hf download \
    "$model_id" --revision "$revision" --max-workers 1; then
    echo "mlx: warning: failed to prefetch swap model $model_id ($revision)" >&2
  fi
done

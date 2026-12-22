#!/usr/bin/env bash
# Usage: instruction-layers.sh "<core files>" "<local context files>" "<tool files>"
# Fails when a layer passes its size limit or a line of 40+ characters stands in two files.
set -euo pipefail

read -ra core <<<"$1"
read -ra context <<<"$2"
read -ra tools <<<"$3"
status=0

limit() {
  local max=$1 name=$2 size
  shift 2
  size=$(cat "$@" | wc -c)
  if ((size > max)); then
    echo "$name has $size bytes (limit $max)" >&2
    status=1
  fi
}

limit 14000 "the shared core" "${core[@]}"
((${#context[@]} == 0)) || limit 6500 "the local context" "${context[@]}"
for file in "${tools[@]}"; do
  limit 2500 "$file" "$file"
done

repeats=$(
  for file in "${core[@]}" "${context[@]}" "${tools[@]}"; do
    sed 's/^[[:space:]]*//; s/[[:space:]]*$//' "$file" | grep -E '.{40,}' | sort -u || true
  done | sort | uniq -d
)
if [[ -n $repeats ]]; then
  printf 'lines in more than one layer:\n%s\n' "$repeats" >&2
  status=1
fi
exit "$status"

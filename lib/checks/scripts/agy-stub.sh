#!/usr/bin/env bash
if [ "${1:-}" = models ]; then
  printf '%s\tname\n' claude-sonnet-5-9-high claude-sonnet-5-10-low claude-sonnet-5-10-high claude-opus-5-10-high claude-sonnet-5-11-high-preview
  exit "${AGY_STUB_MODELS_STATUS:-0}"
else
  printf '%s\n' "$@"
fi

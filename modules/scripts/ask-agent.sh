#!/usr/bin/env bash
# ask-agent NAME REQUEST... — send one plain request to an agent and
# print its reply. The agent is the router model `agent-NAME`.
# A NAME ending in -clerk must answer with one clerk envelope (the prompt
# pack's schema). Any other reply prints an error envelope and exits 2, so a
# caller never acts on a malformed reply.
# Through the local proxy a call runs as the proxy's own router caller. To call
# as another caller, set ASK_AGENT_URL to the shared router (with or without
# /v1) and ASK_AGENT_TOKEN to that caller's router key, injected at call time
# by your secret-store run wrapper.
set -euo pipefail

usage="usage: ${0##*/} NAME REQUEST..."
name="${1:?$usage}"
shift
request="${*:?$usage}"

base="${ASK_AGENT_URL:-${LITELLM_LOCAL_URL:?ask-agent: set ASK_AGENT_URL or LITELLM_LOCAL_URL}}"
base="${base%/}"
base="${base%/v1}"
token="${ASK_AGENT_TOKEN:-${LITELLM_LOCAL_TOKEN:-local}}"
caller="${ASK_AGENT_CALLER:-unknown}"
timeout="${ASK_AGENT_TIMEOUT:-600}"

# The agent keys its session on the first user message, so a unique first line
# gives every call a fresh session. The line is a label for the agent's logs.
header="[caller: ${caller}; request: $(date +%s)-$$-${RANDOM}]"
body="$(jq -n --arg model "agent-${name}" --arg content "${header}
${request}" '{model: $model, messages: [{role: "user", content: $content}]}')"

out="$(mktemp)"
trap 'rm -f "$out" "$out.json"' EXIT
code="$(curl -sS -m "$timeout" -o "$out" -w '%{http_code}' \
  "${base%/}/v1/chat/completions" \
  -H @<(printf 'Authorization: Bearer %s\n' "$token") \
  -H 'Content-Type: application/json' \
  -d "$body")"

if [ "$code" != 200 ]; then
  detail="$(jq -r '.error.message // .detail // .' "$out" 2>/dev/null | head -c 400 || true)"
  echo "ask-agent: agent-${name} returned HTTP ${code}: ${detail}" >&2
  exit 1
fi
reply="$(jq -r '.choices[0].message.content' "$out")"
finish="$(jq -r '.choices[0].finish_reason // "unknown"' "$out")"
if [[ "$name" == *-clerk ]]; then
  printf '%s' "$reply" >"$out.json"
  schema="${ASK_AGENT_CLERK_SCHEMA:?ask-agent: set ASK_AGENT_CLERK_SCHEMA}"
  if ! errors="$(check-jsonschema --schemafile "$schema" "$out.json" 2>&1)"; then
    echo "ask-agent: agent-${name} reply is not a clerk envelope (finish_reason $finish):" >&2
    printf '%s\n' "$errors" >&2
    echo "ask-agent: the reply begins: ${reply:0:2000}" >&2
    message="The reply did not match the clerk envelope schema."
    # The agent runtime reports finish_reason "length" when it runs out of turns or output tokens.
    if [ "$finish" = length ]; then
      message="The agent stopped at its turn or output limit before it wrote an envelope; send a smaller request."
    fi
    jq -cn --arg message "$message" '{status: "error", outcome: "The agent reply was not a valid clerk envelope.",
      ids: [], items: [], readback: null,
      error: {code: "malformed_envelope", message: $message}}'
    exit 2
  fi
fi
printf '%s\n' "$reply"

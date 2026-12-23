#!/usr/bin/env bash
# ask-agent NAME REQUEST... — send one plain request to an agent and
# print its reply. The agent is the router model `agent-NAME`.
# A NAME ending in -clerk must answer with one clerk envelope (the prompt
# pack's schema). Any other reply prints an error envelope and exits 2, so a
# caller never acts on a malformed reply.
# Self-wiring uses ASK_AGENT_TOKEN_REF and ASK_AGENT_URL_REF from the caller's
# environment when ASK_AGENT_CALLER and BAO_ADDR are set, ASK_AGENT_TOKEN is
# not, and flow-lock and openbao-run are installed.
# Explicit ASK_AGENT_URL and ASK_AGENT_TOKEN values continue to work directly.
# Without caller wiring or explicit overrides, calls use the local proxy as itself.
set -euo pipefail

usage="usage: ${0##*/} NAME REQUEST..."
args=("$@")
name="${1:?$usage}"
shift
request="${*:?$usage}"

if [[ -n "${ASK_AGENT_CALLER:-}" && -n "${BAO_ADDR:-}" && \
  -n "${ASK_AGENT_TOKEN_REF:-}" && -n "${ASK_AGENT_URL_REF:-}" && \
  -z "${ASK_AGENT_TOKEN+x}" && -z "${_ASK_AGENT_SELF_WIRED:-}" ]] && \
  command -v flow-lock >/dev/null 2>&1 && \
  command -v openbao-run >/dev/null 2>&1; then
  # The caller name and references become openbao-run secret specs, so only plain ids and paths pass.
  caller_pattern='^[a-z0-9][a-z0-9-]*$'
  ref_pattern='^[A-Za-z0-9_./:#{}-]+$'
  if [[ ! "$ASK_AGENT_CALLER" =~ $caller_pattern || ! "$ASK_AGENT_TOKEN_REF" =~ $ref_pattern || \
    ! "$ASK_AGENT_URL_REF" =~ $ref_pattern ]]; then
    echo "ask-agent: ASK_AGENT_CALLER, ASK_AGENT_TOKEN_REF or ASK_AGENT_URL_REF has unsupported characters" >&2
    exit 2
  fi
  token="$(flow-lock approle-token openbao-reconcile)"
  caller_underscored="${ASK_AGENT_CALLER//-/_}"
  token_ref="${ASK_AGENT_TOKEN_REF//\{caller\}/$ASK_AGENT_CALLER}"
  token_ref="${token_ref//\{caller_\}/$caller_underscored}"
  exec env \
    _ASK_AGENT_SELF_WIRED=1 \
    BAO_TOKEN="$token" \
    openbao-run \
      --secret "ASK_AGENT_TOKEN=${token_ref}" \
      --secret "config:ASK_AGENT_URL=${ASK_AGENT_URL_REF}" \
      -- "$0" "${args[@]}"
fi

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
  # check-jsonschema prints its verdict on success too, so the exit code alone decides; on success the readback type check replaces its output.
  if errors="$(check-jsonschema --schemafile "$schema" "$out.json" 2>&1)"; then
    # The envelope schema types readback as any object or null, so the shapes of its values are checked here.
    errors="$(jq -r '
      if (.readback | type) == "object" then
        (if (.readback | has("done")) and ((.readback.done | type) != "boolean") then
          "readback.done must be a boolean"
        else empty end),
        (.readback | to_entries[]
          | select(.key | endswith("_id"))
          | select((.value | type) == "string" and (.value | test("^[0-9]+$")))
          | "readback.\(.key) must be a number, not text")
      else empty end' "$out.json" 2>&1 || true)"
  fi
  if [ -n "$errors" ]; then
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

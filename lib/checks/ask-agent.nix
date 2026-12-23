# Behavioural and routing checks for the packaged ask-agent command.
{
  pkgs,
  src,
  hmConfig,
  hmConfigLitellmLocal,
}:
let
  inherit (pkgs) lib;
  enabled = hmConfigLitellmLocal.config;
  askAgent = lib.findFirst (package: (package.name or "") == "ask-agent") null enabled.home.packages;
  routedConfig = enabled.programs.litellmLocal.renderedConfig;
  localConfig = hmConfig.config.programs.litellmLocal.renderedConfig;
  agentRoute = lib.findFirst (
    deployment: deployment.model_name == "agent-*"
  ) null routedConfig.model_list;
  hasAgentRoute =
    rendered: lib.any (deployment: deployment.model_name == "agent-*") rendered.model_list;
  fallbackMappings =
    (routedConfig.litellm_settings.fallbacks or [ ])
    ++ (routedConfig.router_settings.context_window_fallbacks or [ ]);
  fallbackNames = lib.concatMap (
    mapping: (builtins.attrNames mapping) ++ lib.concatLists (builtins.attrValues mapping)
  ) fallbackMappings;
  routeIsCorrect =
    agentRoute != null
    &&
      agentRoute.litellm_params == {
        model = "custom_openai/agent-*";
        api_base = "os.environ/LLM_ROUTER_URL";
        api_key = "os.environ/OPENAI_API_KEY";
        num_retries = 0;
        timeout = 1800;
      }
    && !(agentRoute ? fallbacks)
    && !(lib.elem "agent-*" fallbackNames);
in
assert askAgent != null || throw "litellm-local must install the ask-agent package when enabled";
assert
  routeIsCorrect
  || throw "the agent wildcard must forward to the shared router with no retries or fallbacks";
assert
  hasAgentRoute routedConfig
  || throw "the agent wildcard must render when the shared router is configured";
assert
  !(hasAgentRoute localConfig) || throw "the agent wildcard must be absent without the shared router";
{
  # Expose the command derivation as a buildable check output as well as
  # building it through the behavioural test below.
  ask-agent-package = askAgent;

  ask-agent-command =
    pkgs.runCommand "check-ask-agent-command"
      {
        nativeBuildInputs = [
          pkgs.bash
          pkgs.coreutils
          pkgs.curl
          pkgs.gnugrep
          pkgs.jq
          pkgs.python3
          pkgs.shellcheck
        ];
      }
      ''
            set -euo pipefail
            shellcheck ${src}/modules/scripts/ask-agent.sh

            work="$(mktemp -d)"
            stub_pid=""
            cleanup() {
              if [ -n "$stub_pid" ]; then
                kill "$stub_pid" 2>/dev/null || true
              fi
              rm -rf "$work"
            }
            trap cleanup EXIT

            cp ${./fixtures/ask-agent-stub.py} "$work/stub.py"

            python3 "$work/stub.py" "$work" >"$work/stub.log" 2>&1 &
            stub_pid=$!
            for _ in $(seq 1 50); do
              [ -s "$work/port" ] && break
              sleep 0.1
            done
            [ -s "$work/port" ] || {
              echo "mock server did not bind a port" >&2
              cat "$work/stub.log" >&2
              exit 1
            }

            base="http://$(cat "$work/address"):$(cat "$work/port")"
            output="$(LITELLM_LOCAL_URL="$base" ASK_AGENT_CALLER="test" \
              bash "${src}/modules/scripts/ask-agent.sh" demo hello world)"
            [ "$output" = "mock reply" ] || {
              echo "ask-agent returned '$output', expected 'mock reply'" >&2
              exit 1
            }

            # An explicit caller token keeps the existing direct URL path and does not mint another token.
            mkdir -p "$work/token-stub-bin"
            cat > "$work/token-stub-bin/flow-lock" <<'SH'
        #!/bin/sh
        : > "$FLOW_LOCK_CALLED"
        exit 99
        SH
            chmod +x "$work/token-stub-bin/flow-lock"
            output="$(ASK_AGENT_URL="$base" ASK_AGENT_CALLER="test-caller" \
              ASK_AGENT_TOKEN="local" BAO_ADDR="http://127.0.0.1:9" \
              FLOW_LOCK_CALLED="$work/flow-lock.called" \
              PATH="$work/token-stub-bin:$PATH" \
              ${askAgent}/bin/ask-agent demo hello world)"
            [ "$output" = "mock reply" ] || {
              echo "ask-agent returned '$output' with an explicit token, expected 'mock reply'" >&2
              exit 1
            }
            [ ! -e "$work/flow-lock.called" ] || {
              echo "ask-agent called flow-lock despite ASK_AGENT_TOKEN being set" >&2
              exit 1
            }

            if ASK_AGENT_URL="$base" ${askAgent}/bin/ask-agent demo rate-limit >"$work/429.out" 2>"$work/429.err"; then
              echo "ask-agent unexpectedly accepted a 429 response" >&2
              exit 1
            fi
            grep -qF "HTTP 429" "$work/429.err" || {
              echo "ask-agent stderr did not report HTTP 429" >&2
              cat "$work/429.err" >&2
              exit 1
            }

            # A clerk's reply must be one clerk envelope; prose is replaced by an error envelope.
            envelope="$(ASK_AGENT_URL="$base" ${askAgent}/bin/ask-agent demo-clerk envelope)"
            [ "$(jq -r '.status + " " + .ids[0]' <<<"$envelope")" = "ok 12" ] || {
              echo "ask-agent changed a valid clerk envelope: $envelope" >&2
              exit 1
            }

            status=0
            ASK_AGENT_URL="$base" ${askAgent}/bin/ask-agent demo-clerk prose >"$work/prose.out" 2>"$work/prose.err" || status=$?
            [ "$status" = 2 ] || {
              echo "ask-agent exited $status for a malformed clerk reply, expected 2" >&2
              cat "$work/prose.err" >&2
              exit 1
            }
            [ "$(jq -r '.status + " " + .error.code' "$work/prose.out")" = "error malformed_envelope" ] || {
              echo "ask-agent did not print the malformed_envelope error envelope" >&2
              cat "$work/prose.out" >&2
              exit 1
            }
            grep -qF "JSONDecodeError" "$work/prose.err" || {
              echo "ask-agent did not print the schema validation error for prose" >&2
              cat "$work/prose.err" >&2
              exit 1
            }
            grep -qF "the reply begins: Done." "$work/prose.err" || {
              echo "ask-agent did not print the clerk reply excerpt" >&2
              cat "$work/prose.err" >&2
              exit 1
            }

            status=0
            ASK_AGENT_URL="$base" ${askAgent}/bin/ask-agent demo-clerk missing-readback \
              >"$work/missing-readback.out" 2>"$work/missing-readback.err" || status=$?
            [ "$status" = 2 ] || {
              echo "ask-agent exited $status for a clerk reply missing readback, expected 2" >&2
              cat "$work/missing-readback.err" >&2
              exit 1
            }
            [ "$(jq -r '.status + " " + .error.code' "$work/missing-readback.out")" = "error malformed_envelope" ] || {
              echo "ask-agent did not print the malformed_envelope error envelope for a missing readback" >&2
              cat "$work/missing-readback.out" >&2
              exit 1
            }
            grep -qF "readback" "$work/missing-readback.err" || {
              echo "ask-agent did not report the missing readback property" >&2
              cat "$work/missing-readback.err" >&2
              exit 1
            }

            # A clerk readback with a digits-only text comment_id and a string done is refused.
            status=0
            ASK_AGENT_URL="$base" ${askAgent}/bin/ask-agent demo-clerk readback-bad \
              >"$work/readback-bad.out" 2>"$work/readback-bad.err" || status=$?
            [ "$status" = 2 ] || {
              echo "ask-agent exited $status for a clerk readback with string comment_id and done, expected 2" >&2
              cat "$work/readback-bad.err" >&2
              exit 1
            }
            [ "$(jq -r '.status + " " + .error.code' "$work/readback-bad.out")" = "error malformed_envelope" ] || {
              echo "ask-agent did not print the malformed_envelope error envelope for bad readback types" >&2
              cat "$work/readback-bad.out" >&2
              exit 1
            }
            grep -qF "readback.comment_id must be a number, not text" "$work/readback-bad.err" || {
              echo "ask-agent did not report the string comment_id in the readback" >&2
              cat "$work/readback-bad.err" >&2
              exit 1
            }
            grep -qF "readback.done" "$work/readback-bad.err" || {
              echo "ask-agent did not report the string done in the readback" >&2
              cat "$work/readback-bad.err" >&2
              exit 1
            }

            # A clerk readback with an integer comment_id and a boolean done passes through unchanged.
            readback_envelope="$(ASK_AGENT_URL="$base" ${askAgent}/bin/ask-agent demo-clerk readback-good)"
            [ "$(jq -r '.status + " " + (.readback.comment_id | tostring) + " " + (.readback.done | tostring)' <<<"$readback_envelope")" = "ok 13507 false" ] || {
              echo "ask-agent changed a clerk envelope with valid readback types: $readback_envelope" >&2
              exit 1
            }

            # A clerk readback with a text issue_id and a boolean done passes through unchanged.
            text_id_envelope="$(ASK_AGENT_URL="$base" ${askAgent}/bin/ask-agent demo-clerk readback-text-id)"
            [ "$(jq -r '.status + " " + .readback.issue_id + " " + (.readback.done | tostring)' <<<"$text_id_envelope")" = "ok VIZZY-12 false" ] || {
              echo "ask-agent changed a clerk envelope with a text issue_id: $text_id_envelope" >&2
              exit 1
            }

            # A clerk cut off at its turn or output limit gets an error envelope that says so.
            status=0
            ASK_AGENT_URL="$base" ${askAgent}/bin/ask-agent demo-clerk limit >"$work/limit.out" 2>"$work/limit.err" || status=$?
            [ "$status" = 2 ] || {
              echo "ask-agent exited $status for a clerk reply cut off at its limit, expected 2" >&2
              cat "$work/limit.err" >&2
              exit 1
            }
            jq -e '.error.code == "malformed_envelope" and (.error.message | contains("turn or output limit"))' \
              "$work/limit.out" >/dev/null || {
              echo "ask-agent did not name the limit in the error envelope" >&2
              cat "$work/limit.out" >&2
              exit 1
            }
            grep -qF "finish_reason length" "$work/limit.err" || {
              echo "ask-agent did not log the finish_reason" >&2
              cat "$work/limit.err" >&2
              exit 1
            }

            # Prose from an agent that is not a clerk passes through unchanged.
            [ "$(ASK_AGENT_URL="$base" ${askAgent}/bin/ask-agent demo prose)" = "Done." ]

            # A router address given with its /v1 suffix (as the shared config stores it) still works.
            [ "$(ASK_AGENT_URL="$base/v1/" ${askAgent}/bin/ask-agent demo prose)" = "Done." ]

            touch "$out"
      '';
}

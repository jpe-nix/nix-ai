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

            cat > "$work/stub.py" <<'PY'
        import http.server, json, pathlib, re, socket, socketserver, sys

        work = pathlib.Path(sys.argv[1])
        envelope = json.dumps({
            "status": "ok", "outcome": "Found one task.", "ids": ["12"],
            "items": [{"id": 12, "title": "Sample"}], "readback": None, "error": None,
        })
        missing_readback = json.dumps({
            "status": "ok", "outcome": "Found one task.", "ids": ["12"],
            "items": [{"id": 12, "title": "Sample"}], "error": None,
        })
        replies = {
            "hello world": "mock reply", "envelope": envelope,
            "missing-readback": missing_readback, "prose": "Done.",
            "limit": "I read 20 of the 21 tasks so far.",
        }
        loopback = socket.inet_ntoa(socket.INADDR_LOOPBACK.to_bytes(4, "big"))

        class Server(http.server.HTTPServer):
            def server_bind(self):
                socketserver.TCPServer.server_bind(self)
                self.server_name, self.server_port = self.server_address[:2]

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_POST(self):
                raw = self.rfile.read(int(self.headers["content-length"]))
                request = json.loads(raw)
                with (work / "requests.jsonl").open("a") as log:
                    log.write(json.dumps(request) + "\n")
                content = request["messages"][0]["content"].splitlines()
                if self.path != "/v1/chat/completions":
                    status = 400
                    payload = {"error": {"message": "unexpected request path"}}
                elif self.headers.get("authorization") != "Bearer local":
                    status = 401
                    payload = {"error": {"message": "missing or unexpected bearer token"}}
                elif (
                    request["model"] not in ("agent-demo", "agent-demo-clerk")
                    or len(content) != 2
                    or re.fullmatch(
                        r"\[caller: [^;]+; request: [0-9]+-[0-9]+-[0-9]+\]",
                        content[0],
                    ) is None
                    or content[1] not in (*replies, "rate-limit")
                ):
                    status = 400
                    payload = {"error": {"message": "unexpected request body"}}
                elif content[-1] == "rate-limit":
                    status = 429
                    payload = {"error": {"message": "rate limited"}}
                else:
                    status = 200
                    finish = "length" if content[1] == "limit" else "stop"
                    payload = {"choices": [{"message": {"content": replies[content[1]]}, "finish_reason": finish}]}
                body = json.dumps(payload).encode()
                self.send_response(status)
                self.send_header("content-type", "application/json")
                self.send_header("content-length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *args):
                pass

        server = Server((loopback, 0), Handler)
        (work / "address").write_text(loopback)
        (work / "port").write_text(str(server.server_port))
        server.serve_forever()
        PY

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

            # A named caller mints one token, asks openbao-run for its router key, and runs the same request.
            mkdir -p "$work/self-wire-bin"
            cat > "$work/self-wire-bin/flow-lock" <<'SH'
        #!/bin/sh
        printf '%s\n' "$@" > "$FLOW_LOCK_ARGS"
        printf 'test-token'
        SH
            cat > "$work/self-wire-bin/openbao-run" <<'SH'
        #!/bin/sh
        printf '%s\n' "$@" > "$OPENBAO_RUN_ARGS"
        while [ "$#" -gt 0 ]; do
          case "$1" in
            --secret) shift 2 ;;
            --) shift; break ;;
            *) echo "unexpected openbao-run argument" >&2; exit 1 ;;
          esac
        done
        exec env ASK_AGENT_TOKEN=x ASK_AGENT_URL=http://127.0.0.1:9 "$@"
        SH
            chmod +x "$work/self-wire-bin/flow-lock" "$work/self-wire-bin/openbao-run"
            status=0
            ASK_AGENT_CALLER="test-caller" BAO_ADDR="http://127.0.0.1:9" \
              ASK_AGENT_TOKEN_REF='kv/example/{caller}#{caller_}_key' \
              ASK_AGENT_URL_REF='kv/example/shared#URL' \
              FLOW_LOCK_ARGS="$work/flow-lock.args" OPENBAO_RUN_ARGS="$work/openbao-run.args" \
              PATH="$work/self-wire-bin:$PATH" \
              ${askAgent}/bin/ask-agent demo "hello world" >"$work/self-wire.out" 2>"$work/self-wire.err" || status=$?
            [ "$status" != 0 ] || {
              echo "ask-agent unexpectedly reached the router at 127.0.0.1:9" >&2
              exit 1
            }
            grep -Fx "approle-token" "$work/flow-lock.args" >/dev/null && \
              grep -Fx "openbao-reconcile" "$work/flow-lock.args" >/dev/null || {
              echo "ask-agent called flow-lock with unexpected arguments" >&2
              cat "$work/flow-lock.args" >&2
              exit 1
            }
            grep -Fx "ASK_AGENT_TOKEN=kv/example/test-caller#test_caller_key" \
              "$work/openbao-run.args" >/dev/null || {
              echo "ask-agent did not request the named caller router key" >&2
              cat "$work/openbao-run.args" >&2
              exit 1
            }
            grep -Fx "config:ASK_AGENT_URL=kv/example/shared#URL" \
              "$work/openbao-run.args" >/dev/null || {
              echo "ask-agent did not request the shared router URL" >&2
              cat "$work/openbao-run.args" >&2
              exit 1
            }
            grep -Fx "demo" "$work/openbao-run.args" >/dev/null && \
              grep -Fx "hello world" "$work/openbao-run.args" >/dev/null || {
              echo "ask-agent did not re-exec the same command arguments" >&2
              cat "$work/openbao-run.args" >&2
              exit 1
            }

            # Missing references leave the caller on the local proxy, even when both tools are installed.
            output="$(env -u ASK_AGENT_TOKEN -u ASK_AGENT_TOKEN_REF -u ASK_AGENT_URL_REF \
              ASK_AGENT_CALLER="test-caller" BAO_ADDR="http://127.0.0.1:9" \
              LITELLM_LOCAL_URL="$base" FLOW_LOCK_ARGS="$work/missing-ref-flow-lock.args" \
              OPENBAO_RUN_ARGS="$work/missing-ref-openbao-run.args" PATH="$work/self-wire-bin:$PATH" \
              bash "${src}/modules/scripts/ask-agent.sh" demo "hello world")"
            [ "$output" = "mock reply" ] || {
              echo "ask-agent returned '$output' without caller references, expected 'mock reply'" >&2
              exit 1
            }
            [ ! -e "$work/missing-ref-flow-lock.args" ] || {
              echo "ask-agent called flow-lock without caller references" >&2
              exit 1
            }

            # A named caller without the self-wiring tools falls back to the local proxy.
            output="$(env -u ASK_AGENT_TOKEN ASK_AGENT_CALLER="test-caller" \
              BAO_ADDR="http://127.0.0.1:9" LITELLM_LOCAL_URL="$base" PATH="$PATH" \
              bash "${src}/modules/scripts/ask-agent.sh" demo "hello world")"
            [ "$output" = "mock reply" ] || {
              echo "ask-agent returned '$output' without caller credential tools, expected 'mock reply'" >&2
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

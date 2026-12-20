# Self-wiring checks for the packaged ask-agent command.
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
in
{
  ask-agent-self-wiring =
    pkgs.runCommand "check-ask-agent-self-wiring"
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

        # A caller name or reference with characters outside plain ids and paths stops before any token is minted.
        status=0
        ASK_AGENT_CALLER="test caller" BAO_ADDR="http://127.0.0.1:9" \
          ASK_AGENT_TOKEN_REF='kv/example/{caller}#key' ASK_AGENT_URL_REF='kv/example/shared#URL' \
          FLOW_LOCK_ARGS="$work/bad-caller-flow-lock.args" OPENBAO_RUN_ARGS="$work/bad-caller-openbao-run.args" \
          PATH="$work/self-wire-bin:$PATH" \
          ${askAgent}/bin/ask-agent demo "hello world" >/dev/null 2>"$work/bad-caller.err" || status=$?
        [ "$status" = 2 ] && [ ! -e "$work/bad-caller-flow-lock.args" ] || {
          echo "ask-agent accepted a caller name with a space (exit $status)" >&2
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

        touch "$out"
      '';
}

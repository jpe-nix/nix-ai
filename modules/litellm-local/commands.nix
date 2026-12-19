# Executables the local proxy ships: the launchd entry point and its operator
# commands.
#
# Split out of ./default.nix to stay under the .file-size.yml ceiling. Grouped
# by responsibility rather than by size — everything here produces something
# runnable, while ./proxy-config.nix decides what the proxy serves and
# default.nix wires the module.
#
# Common thread worth keeping in view: none of these may take a credential
# through the Nix store or through a launchd `EnvironmentVariables` entry. The
# start script reads the token file at exec time when configured, or requires
# `OPENAI_API_KEY` from the launch prefix when the consumer provisions it.
{
  ai-llm-prompts,
  aliases,
  pkgs,
  lib,
  aiStack,
  cfg,
  versions,
  configYaml,
  fallbackTier,
  telemetryTracesEndpoint,
  otelPackages,
}:
let
  # The proxy runs from a uvx environment pinned to the Renovate-tracked release
  # in lib/versions.nix, the same way the MLX stack does, rather than from
  # nixpkgs' litellm: nixpkgs lags the upstream release train by months, and
  # building it from source drags a large Python test closure (the rq test
  # suite among it) into every CI and workstation rebuild.
  uvPythonVersion = (import ../../lib/python.nix { inherit pkgs; }).pythonVersion;

  # Liveness probe for the fallback chain. The chain's members are named here
  # so the command needs no arguments in the common case — running it bare
  # checks exactly what this host is configured to fall back through.
  fallbackProbe = pkgs.writeShellApplication {
    name = "litellm-fallback-probe";
    runtimeInputs = [
      pkgs.curl
      pkgs.python3
    ];
    # The chain is passed as an environment variable, not as default
    # arguments: `"''${@:-a b c}"` collapses the default into ONE argument, so
    # the probe asked for a model literally named "a b c" and got a 404 that
    # looked like a dead chain. Word-splitting the default belongs in the
    # script, which is also where the no-inline-shell rule wants it.
    text = ''
      LITELLM_LOCAL_URL=${lib.escapeShellArg (lib.removeSuffix "/v1" aiStack.localRouterUrl)} \
      LITELLM_FALLBACK_CHAIN=${lib.escapeShellArg (lib.concatStringsSep " " fallbackTier.names)} \
        exec ${./../scripts/litellm-fallback-probe.sh} "$@"
    '';
  };

  askAgent = pkgs.writeShellApplication {
    name = "ask-agent";
    runtimeInputs = [
      pkgs.bash
      pkgs.check-jsonschema
      pkgs.coreutils
      pkgs.curl
      pkgs.jq
    ];
    text = ''
      # A caller's dev shell may export its own Python path, which breaks check-jsonschema's imports.
      unset PYTHONPATH PYTHONHOME
      ASK_AGENT_CLERK_SCHEMA=${
        let
          schema = ai-llm-prompts + "/agents/schemas/clerk-envelope.schema.json";
        in
        assert
          builtins.pathExists schema || throw "ask-agent: the prompt pack input has no clerk envelope schema";
        schema
      } \
      LITELLM_LOCAL_URL=${lib.escapeShellArg (lib.removeSuffix "/v1" aiStack.localRouterUrl)} \
        exec bash ${./../scripts/ask-agent.sh} "$@"
    '';
  };

  # CI-time / operator tool: proves the shared router actually serves every
  # alias in programs.litellmLocal.aliases. Not
  # gated on litellmLocal.enable — it tests the upstream router directly, and
  # a host with the local proxy disabled still wants to be able to run it.
  aliasSubsetCheck = pkgs.writeShellApplication {
    name = "litellm-alias-subset-check";
    runtimeInputs = [
      pkgs.curl
      pkgs.python3
      pkgs.gnugrep
    ];
    text = ''
      LITELLM_ALIASES=${lib.escapeShellArg (lib.concatStringsSep " " aliases)} \
        exec ${./../scripts/litellm-alias-subset-check.sh} "$@"
    '';
  };

  # The exclude-newer exemptions in the script below use `PACKAGE=false`, a
  # form the pinned uv parses as "disable the cutoff for this package".
  # LiteLLM security upgrades take no release-age hold: the proxy must be
  # able to install a release on the day it ships, so a host-level global
  # cutoff (e.g. UV_EXCLUDE_NEWER="7 days") must not apply to litellm or to
  # the litellm[proxy] extra's exact pins (litellm-proxy,
  # litellm-proxy-extras, litellm-enterprise), whose release dates are
  # independent of litellm's: a day-window cutoff would exclude a same-day
  # pin and break resolution of the exact `==` version. Every other package
  # keeps the host's cutoff.
  proxyScript = pkgs.writeShellScript "litellm-local-start" ''
    set -euo pipefail
    ${
      if aiStack.llmEndpointTokenFile != null then
        ''OPENAI_API_KEY="$(cat ${lib.escapeShellArg (toString aiStack.llmEndpointTokenFile)})"''
      else
        # llmEndpointBearerFromEnv: the host's process wrapper resolves the
        # bearer and execs this script with it.
        ''OPENAI_API_KEY="''${OPENAI_API_KEY:?litellm-local: OPENAI_API_KEY unset; launchPrefix must provide the router bearer}"''
    }
    export OPENAI_API_KEY
    exec ${pkgs.uv}/bin/uvx --python ${uvPythonVersion} \
      --exclude-newer-package 'litellm=false' \
      --exclude-newer-package 'litellm-proxy=false' \
      --exclude-newer-package 'litellm-proxy-extras=false' \
      --exclude-newer-package 'litellm-enterprise=false' \
      --from "litellm[proxy]==${versions.litellm}" \
      ${
        lib.concatMapStringsSep " " (p: "--with ${lib.escapeShellArg p}") (
          lib.optionals (telemetryTracesEndpoint != null) otelPackages
        )
      } litellm \
      --config ${configYaml} \
      --host 127.0.0.1 \
      --port ${toString cfg.port}
  '';
in
{
  inherit
    aliasSubsetCheck
    proxyScript
    ;
  # Installed whenever the local proxy is enabled.
  enabledPackages = [
    fallbackProbe
    askAgent
  ];
}

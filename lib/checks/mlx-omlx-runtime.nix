{
  pkgs,
  hmConfigStaticServing,
}:
let
  inherit (pkgs) lib;
  cfg = hmConfigStaticServing.config.programs.mlx;
  contracts = cfg.staticResidentContracts;
  qwen = contracts."mlx-community/Qwen4-35B-A3B-oQ6e-mtp";
  residentAgents = builtins.filter (agent: lib.hasPrefix "dev.mlx-model-server" agent.config.Label) (
    builtins.attrValues hmConfigStaticServing.config.launchd.agents
  );
  qwenAgent = lib.findFirst (agent: agent.config.Label == "dev.mlx-model-server") null residentAgents;
  qwenLauncher = builtins.elemAt qwenAgent.config.ProgramArguments 1;
  omlxSettingsHomeKey = ".config/mlx/omlx/model_settings.json";
  qwenLocalRoute = lib.findFirst (
    route: route.model_name == "medium-local"
  ) null hmConfigStaticServing.config.programs.litellmLocal.renderedConfig.model_list;
  modelServerNameFor =
    backend:
    import ../model-server-name.nix {
      inherit lib backend;
      modelId = "mlx-community/example-model";
    };
  otherBackendNamesUnchanged =
    lib.all (backend: modelServerNameFor backend == "mlx-community/example-model")
      [
        "mlx-lm"
        "mlx-vlm"
        "mlx-audio"
      ];
  limits =
    builtins.fromJSON
      hmConfigStaticServing.config.home.file.".config/mlx/resident-model-limits.json".text;
  small9bAgent = lib.findFirst (
    agent: lib.hasSuffix ".qwen35-9b" agent.config.Label
  ) null residentAgents;
  preflightServer = builtins.head small9bAgent.config.ProgramArguments;
  allAgentsUsePreflight = lib.all (
    agent:
    let
      args = agent.config.ProgramArguments;
    in
    builtins.length args >= 3
    && builtins.head args == preflightServer
    && builtins.elem (builtins.elemAt args 2) [
      "--model"
      "--preflight-model-id"
    ]
    && agent.config.EnvironmentVariables.HF_HUB_OFFLINE == "1"
    && agent.config.EnvironmentVariables.HF_HOME != ""
  ) residentAgents;
  cachePreflightTest = pkgs.runCommand "check-mlx-resident-model-cache" { } ''
    cat > model-server-stub <<'EOF'
    #!/bin/sh
    : > "$MODEL_CACHE_TEST_LISTENER"
    printf '%s\n' "$@" > "$MODEL_CACHE_TEST_ARGS"
    EOF
    chmod +x model-server-stub
    export MODEL_CACHE_TEST_LISTENER="$PWD/listener-opened"
    export MODEL_CACHE_TEST_ARGS="$PWD/model-args"
    export HF_HUB_OFFLINE=1
    export HF_HOME="$TMPDIR/hf-home"
    unset HF_HUB_CACHE
    model="modelcache-fixture/missing-model"
    snapshot_dir="$HF_HOME/hub/models--modelcache-fixture--missing-model/snapshots"
    if HOME="$PWD/fake-home" ${preflightServer} "$PWD/model-server-stub" --model "$model" 2>missing.log; then
      echo "old behavior: resident server reached its listener with an absent cache" >&2
      exit 1
    fi
    [ ! -e "$MODEL_CACHE_TEST_LISTENER" ] || {
      echo "resident server reached its listener with an absent cache" >&2
      exit 1
    }
    printf 'mlx-model-server-preflight: allow model=%s link-state=missing armed=missing cluster=not-clustered\n' "$model" > expected.log
    printf 'mlx-model-server-preflight: model %s is missing from HF cache; expected a snapshot at %s/*\n' "$model" "$snapshot_dir" >> expected.log
    diff -u expected.log missing.log
    mkdir -p "$snapshot_dir/revision-fixture"
    ${preflightServer} "$PWD/model-server-stub" --model "$model"
    [ -e "$MODEL_CACHE_TEST_LISTENER" ]
    qwen4_model="mlx-community/Qwen4-35B-A3B-oQ6e-mtp"
    qwen4_snapshots="$HF_HOME/hub/models--''${qwen4_model//\//--}/snapshots"
    mkdir -p "$qwen4_snapshots/revision-fixture"
    rm -f "$MODEL_CACHE_TEST_LISTENER"
    ${preflightServer} "$PWD/model-server-stub" --preflight-model-id "$qwen4_model" \
      --port 11427 --host 127.0.0.1 --max-concurrent-requests 4
    [ -e "$MODEL_CACHE_TEST_LISTENER" ]
    cat > expected-args <<'EOF'
    --port
    11427
    --host
    127.0.0.1
    --max-concurrent-requests
    4
    EOF
    diff -u expected-args "$MODEL_CACHE_TEST_ARGS"
    touch "$out"
  '';
  omlxRuntimeTest = pkgs.runCommand "check-mlx-omlx-runtime" { } ''
    launcher=${lib.escapeShellArg qwenLauncher}
    grep -Fq -- '--python 3.13' "$launcher"
    grep -Fq -- 'mkdir -p' "$launcher"
    grep -Fq -- 'install -m 0644' "$launcher"
    grep -Fq -- ${lib.escapeShellArg "${hmConfigStaticServing.config.home.homeDirectory}/${omlxSettingsHomeKey}"} "$launcher"
    settings_file="$(${pkgs.gnused}/bin/sed -n 's/^settings_file=//p' "$launcher")"
    case "$settings_file" in /nix/store/*) ;; *) exit 1 ;; esac
    ${pkgs.jq}/bin/jq -e '.version == 3 and .models["mlx-community--Qwen4-35B-A3B-oQ6e-mtp"].trust_remote_code == true' "$settings_file" >/dev/null
    touch "$out"
  '';
in
{
  mlx-static-resident-cache = cachePreflightTest;
  mlx-omlx-runtime =
    if
      qwen.backend == "omlx"
      && qwen.serverModelName == "mlx-community--Qwen4-35B-A3B-oQ6e-mtp"
      && qwenLocalRoute.litellm_params.model == "custom_openai/mlx-community--Qwen4-35B-A3B-oQ6e-mtp"
      && otherBackendNamesUnchanged
      && !(builtins.hasAttr omlxSettingsHomeKey hmConfigStaticServing.config.home.file)
      && limits.clients.ghGuard.model == qwen.serverModelName
      && limits.models.${qwen.model}.model == qwen.serverModelName
      && cfg.modelBackends.${qwen.model} == "omlx"
      && builtins.elemAt qwenAgent.config.ProgramArguments 2 == "--preflight-model-id"
      && builtins.elemAt small9bAgent.config.ProgramArguments 2 == "--model"
      && allAgentsUsePreflight
    then
      omlxRuntimeTest
    else
      throw "the workstation default must launch oMLX without a Home Manager model_settings.json file";
}

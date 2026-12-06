# Shared residents: five always-resident servers evaluate under the resident
# cap, their serve commands carry the caps the catalog declares, and their
# LiteLLM alias routes carry the audio mode.
{
  pkgs,
  mkHmConfig,
}:
let
  inherit (pkgs) lib;
  hm = mkHmConfig [
    {
      programs.mlx = {
        enable = true;
        catalog = {
          inkling-2-mini = {
            class = "resident";
            roles = [ "inkling-2-mini" ];
          };
          gemma-4-12b = {
            class = "resident";
            roles = [ "gemma-4-12b" ];
          };
          qwen3-asr-1-7b = {
            class = "resident";
            roles = [ "qwen3-asr-1.7b" ];
          };
          ming-3-0-tts = {
            class = "resident";
            roles = [ "ming-3.0-tts" ];
          };
          stream-1-mini = {
            class = "resident";
            roles = [ "stream-1-mini" ];
          };
        };
      };
      programs.litellmLocal.enable = true;
      services.aiStack = {
        llmEndpoint = "router";
        llmRouterEndpoint = "https://router.example.invalid/v1";
        llmEndpointTokenFile = "/tmp/test-router-token";
      };
    }
  ];
  cfg = hm.config.programs.mlx;
  contracts = cfg.staticResidentContracts;
  commands = import ../../modules/mlx/model-server-cmd.nix {
    inherit lib cfg;
    mlxModelServerPkg = pkgs.writeShellScriptBin "mlx-model-server" "";
    mlxModelServerPkgs = {
      mlx-audio = pkgs.writeShellScriptBin "stub-mlx-audio-server" "";
      mlx-lm-pr = pkgs.writeShellScriptBin "stub-mlx-lm-pr-server" "";
      llama-cpp = pkgs.writeShellScriptBin "stub-llama-server" "";
    };
  };
  cleanup = "whisperstream/stream-1-mini";
  cleanupAgent = hm.config.launchd.agents.mlx-static-resident-stream-1-mini.config.ProgramArguments;
  inkling = "mlx-community/Inkling-2-Mini-4bit";
  gemma = "mlx-community/gemma-4-12B-it-4bit";
  asr = "mlx-community/Qwen3-ASR-1.7B-8bit";
  tts = "mlx-community/Ming-3.0-tts-0.5B-8bit";
  models = [
    inkling
    gemma
    asr
    tts
    cleanup
  ];
  routeFor =
    (import ./helpers.nix { inherit pkgs; }).routeFor
      hm.config.programs.litellmLocal.renderedConfig;
  allAssertionsHold = lib.all (a: a.assertion) hm.config.assertions;
in
{
  mlx-shared-residents =
    assert
      allAssertionsHold
      || throw "mlx shared residents: a module assertion failed under the five-resident cap";
    assert
      builtins.length (builtins.attrNames contracts) == 5
      || throw "mlx shared residents: expected five static resident contracts";
    assert
      builtins.match ".*stub-llama-server .*/snapshots/[0-9a-f]+/stream-1-mini-vocabulary-q4_k_m[.]gguf .*--parallel 2 --ctx-size 8192 --no-kv-unified.*" (
        commands.mkModelCmd cleanup
      ) != null
      || throw "mlx shared residents: llama.cpp must load the pinned file with one 4096-token slot per request";
    assert
      builtins.elem "--preflight-model-id" cleanupAgent && builtins.elem "--cache-ram" cleanupAgent
      || throw "mlx shared residents: the llama.cpp agent must name its model to the preflight and cap its prompt cache";
    assert
      (routeFor "stream-1-mini-homelab").litellm_params.model == "custom_openai/small"
      || throw "mlx shared residents: the cleanup model must fall back to the router's small role";
    assert
      lib.all (m: contracts ? ${m}) models
      || throw "mlx shared residents: a shared resident has no static contract";
    assert
      builtins.match ".*stub-mlx-lm-pr-server --model .*" (commands.mkModelCmd inkling) != null
      || throw "mlx shared residents: Inkling must use the mlx-lm PR backend with its pinned model path";
    assert
      builtins.match ".*--prompt-cache-bytes 2684354560.*" (commands.mkModelCmd gemma) != null
      || throw "mlx shared residents: Gemma must pin its prompt cache at 2560 MB";
    assert
      builtins.match ".*--model.*" (commands.mkModelCmd asr) == null
      && builtins.match ".*--model.*" (commands.mkModelCmd tts) == null
      || throw "mlx shared residents: mlx-audio commands must not pass --model";
    assert
      contracts.${asr}.timeoutSeconds == 300 && contracts.${asr}.pipeTimeoutSeconds == 600
      || throw "mlx shared residents: ASR must use the fixed 300 s request and 600 s pipe timeouts";
    assert
      contracts.${tts}.timeoutSeconds == 300 && contracts.${tts}.pipeTimeoutSeconds == 600
      || throw "mlx shared residents: TTS must use the fixed 300 s request and 600 s pipe timeouts";
    assert
      lib.all (agent: (agent.config.WorkingDirectory or null) != null) (
        lib.attrValues (
          lib.filterAttrs (
            _: agent: lib.hasPrefix "dev.mlx-model-server" (agent.config.Label or "")
          ) hm.config.launchd.agents
        )
      )
      || throw "mlx shared residents: every resident agent needs a writable WorkingDirectory";
    assert
      (routeFor "qwen3-asr-1.7b").model_info.mode == "audio_transcription"
      || throw "mlx shared residents: the ASR alias route must carry mode audio_transcription";
    assert
      (routeFor "ming-3.0-tts").model_info.mode == "audio_speech"
      || throw "mlx shared residents: the TTS alias route must carry mode audio_speech";
    assert
      lib.all
        (
          role:
          let
            params = (routeFor role).litellm_params;
          in
          lib.hasPrefix "openai/" params.model && !(params ? use_chat_completions_api)
        )
        [
          "qwen3-asr-1.7b"
          "ming-3.0-tts"
        ]
      || throw "mlx shared residents: audio routes must use the openai provider, which serves transcription and speech";
    assert
      lib.hasPrefix "custom_openai/" (routeFor "gemma-4-12b").litellm_params.model
      || throw "mlx shared residents: chat routes must stay on the custom_openai provider";
    pkgs.runCommand "check-mlx-shared-residents" { } "touch $out";
}

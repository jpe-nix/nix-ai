# openwhispr — AI scopes and speech-to-text follow the local router.
#
# nix-ai is not a consumer of nix-openwhispr, so a stub declares the two
# options the module sets. Without the stub the module must set nothing.
{
  pkgs,
  mkHmConfig,
}:
let
  helpers = import ./helpers.nix { inherit pkgs; };
  stub =
    { lib, ... }:
    {
      options.programs.openwhispr = {
        inference = lib.mkOption {
          type = lib.types.attrsOf (lib.types.nullOr lib.types.attrs);
          default = { };
        };
        transcription = lib.mkOption {
          type = lib.types.nullOr lib.types.attrs;
          default = null;
        };
        settings = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
        };
      };
    };
  router = {
    programs.litellmLocal.enable = true;
    services.aiStack = {
      llmEndpoint = "router";
      llmRouterEndpoint = "https://llm.example.invalid/v1";
      llmEndpointBearerFromEnv = true;
    };
  };
  cfg =
    (mkHmConfig [
      stub
      router
    ]).config;
  ow = cfg.programs.openwhispr;
  url = cfg.programs.litellmLocal.baseUrl;
  withCleanupModel =
    (mkHmConfig [
      stub
      router
      { services.aiStack.roleOverrides.stream-1-mini = "whisperstream/stream-1-mini"; }
    ]).config.programs.openwhispr;
  overridden =
    (mkHmConfig [
      stub
      router
      {
        programs.openwhispr.inference.noteFormatting = {
          url = "http://other.invalid/v1";
          model = "x";
        };
      }
    ]).config.programs.openwhispr.inference.noteFormatting;
in
{
  openwhispr-router =
    assert
      ow.inference.dictationCleanup == {
        inherit url;
        model = "fast";
      }
      || throw "openwhispr: cleanup must use the router's fast role";
    assert
      !(ow.settings ? "customPrompt.cleanup")
      || throw "openwhispr: without the cleanup model the app must keep its own prompt";
    assert
      withCleanupModel.inference.dictationCleanup == {
        inherit url;
        model = "stream-1-mini";
      }
      || throw "openwhispr: cleanup must use the stream-1-mini model when the host serves it";
    # The publisher's prompt_sha256.chat for the pinned revision.
    assert
      builtins.hashString "sha256" withCleanupModel.settings."customPrompt.cleanup"
      == "3555c01ea0594a448603b61d6b08c5bb425e99fb0b5ac43f2a13a2c08bdd1f90"
      || throw "openwhispr: the cleanup prompt must be the publisher's, byte for byte";
    assert
      ow.inference.noteFormatting == {
        inherit url;
        model = "default";
      }
      || throw "openwhispr: note formatting must use the router's default role";
    assert
      ow.transcription == {
        inherit url;
        model = "qwen3-asr-1-7b";
      }
      || throw "openwhispr: transcription must use the router's speech-to-text model";
    assert
      ow.settings.cloudTranscriptionProvider or null == "custom"
      || throw "openwhispr: recordings must be re-encoded to WAV before upload";
    assert overridden.model == "x" || throw "openwhispr: a host value must win over the default";
    assert
      !((mkHmConfig [ ]).options.programs ? openwhispr)
      || throw "openwhispr: without nix-openwhispr the module must declare nothing";
    helpers.mkMarker "check-openwhispr-router" "openwhispr: AI scopes and transcription follow the local router";
}

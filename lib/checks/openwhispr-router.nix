# openwhispr — AI scopes and speech-to-text follow the local router.
#
# Stubs cover the legacy and current nix-openwhispr option schemas. Without
# either schema, nix-ai must set nothing.
{
  pkgs,
  mkHmConfig,
}:
let
  helpers = import ./helpers.nix { inherit pkgs; };
  stub =
    modern:
    { lib, ... }:
    let
      settings = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = { };
      };
      transcription = lib.mkOption {
        type = lib.types.nullOr lib.types.attrs;
        default = null;
      };
    in
    {
      options.programs.openwhispr = {
        inference = lib.mkOption {
          type = lib.types.attrsOf (lib.types.nullOr lib.types.attrs);
          default = { };
        };
        inherit settings;
      }
      // (
        if modern then
          {
            transcription.endpoint = transcription;
            rendererSettings = settings;
          }
        else
          { inherit transcription; }
      );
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
      (stub false)
      router
    ]).config;
  ow = cfg.programs.openwhispr;
  url = cfg.programs.litellmLocal.baseUrl;
  withCleanupModel =
    modern:
    (mkHmConfig [
      (stub modern)
      router
      { services.aiStack.roleOverrides.stream-1-mini = "whisperstream/stream-1-mini"; }
    ]).config.programs.openwhispr;
  modern =
    (mkHmConfig [
      (stub true)
      router
    ]).config.programs.openwhispr;
  localOnly =
    (mkHmConfig [
      ({ lib, ... }: { options.programs.openwhispr.enable = lib.mkEnableOption "OpenWhispr"; })
      router
      { programs.openwhispr.enable = true; }
    ]).config.programs.openwhispr;
  modernOverride =
    (mkHmConfig [
      (stub true)
      router
      {
        programs.openwhispr = {
          transcription.endpoint = {
            url = "http://other.invalid/v1";
            model = "other";
          };
          rendererSettings.cloudTranscriptionProvider = "host-provider";
        };
      }
    ]).config.programs.openwhispr;
  overridden =
    (mkHmConfig [
      (stub false)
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
      (withCleanupModel false).inference.dictationCleanup == {
        inherit url;
        model = "stream-1-mini";
      }
      || throw "openwhispr: cleanup must use the stream-1-mini model when the host serves it";
    # The publisher's prompt_sha256.chat for the pinned revision.
    assert
      builtins.hashString "sha256" (withCleanupModel false).settings."customPrompt.cleanup"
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
    assert
      modern.inference == ow.inference
      || throw "openwhispr: the current schema must keep every inference role";
    assert
      modern.transcription.endpoint == ow.transcription
      || throw "openwhispr: the current endpoint must follow the router";
    assert
      localOnly == {
        enable = true;
      }
      || throw "openwhispr: local-only schemas must keep their declared settings";
    assert
      modern.settings == { } || throw "openwhispr: renderer keys must stay out of environment settings";
    assert
      modern.rendererSettings == ow.settings
      || throw "openwhispr: the current schema must keep the renderer defaults";
    assert
      (withCleanupModel true).rendererSettings."customPrompt.cleanup" == (withCleanupModel false)
      .settings."customPrompt.cleanup"
      || throw "openwhispr: the current schema must keep the publisher's cleanup prompt";
    assert
      modernOverride.transcription.endpoint.model == "other"
      && modernOverride.transcription.endpoint.url == "http://other.invalid/v1"
      && modernOverride.rendererSettings.cloudTranscriptionProvider == "host-provider"
      || throw "openwhispr: host settings must override the current-schema defaults";
    assert overridden.model == "x" || throw "openwhispr: a host value must win over the default";
    assert
      !((mkHmConfig [ ]).options.programs ? openwhispr)
      || throw "openwhispr: without nix-openwhispr the module must declare nothing";
    helpers.mkMarker "check-openwhispr-router" "openwhispr: AI scopes and transcription follow the local router";
}

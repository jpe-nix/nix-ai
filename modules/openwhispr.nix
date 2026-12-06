# Points OpenWhispr's AI scopes and speech-to-text at the local router.
#
# Applies only when the nix-openwhispr Home Manager module is imported and the
# local router is enabled. The URL comes from programs.litellmLocal.baseUrl and
# the models are router role names, so a role or port change reaches OpenWhispr
# with no edit here. Every value is a default a host can override.
#
# A host that serves the `stream-1-mini` cleanup resident uses it for cleanup,
# with its publisher's prompt unchanged: "Stream-1 Mini" by "Whisperstream",
# Stream-1 Mini License 1.0, https://huggingface.co/whisperstream/stream-1-mini
{
  config,
  lib,
  options,
  ...
}:
let
  router = config.programs.litellmLocal;
  endpoint =
    model:
    lib.mkDefault {
      url = router.baseUrl;
      inherit model;
    };
  hasCleanupModel = config.services.aiStack.models ? stream-1-mini;
  # The publisher's own prompt file, at the revision the catalog serves.
  cleanupPrompts = builtins.fetchurl {
    url = "https://huggingface.co/whisperstream/stream-1-mini/resolve/${(import ./mlx/catalog-data.nix).stream-1-mini.revision}/prompts.json";
    sha256 = "sha256-3fBgGZGbRLTEyrLZoawkDFrIVh3YMTTxwaaPxYqSQyI=";
  };
in
{
  config = lib.optionalAttrs (options.programs ? openwhispr) (
    lib.mkIf router.enable {
      programs.openwhispr = {
        inference = {
          dictationCleanup = endpoint (if hasCleanupModel then "stream-1-mini" else "fast");
          dictationTranslation = endpoint "fast";
          noteFormatting = endpoint "default";
          dictationAgent = endpoint "default";
          chatIntelligence = endpoint "default";
        };
        # The router serves speech-to-text under its catalog name; no role maps to it.
        transcription = endpoint "qwen3-asr-1-7b";
        # OpenWhispr re-encodes recordings to WAV only for its `custom` provider,
        # and not every speech backend behind the router decodes WebM/Opus.
        settings.cloudTranscriptionProvider = lib.mkDefault "custom";
        # The cleanup model is trained on this prompt, not on the app's own.
        settings."customPrompt.cleanup" = lib.mkIf hasCleanupModel (
          lib.mkDefault (builtins.fromJSON (builtins.readFile cleanupPrompts)).chat
        );
      };
    }
  );
}

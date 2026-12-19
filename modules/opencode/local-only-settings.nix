# OpenCode local-only policy for the rendered native config.
{
  config,
  cfg,
  lib,
  otelPlugins,
  pkgs,
  settings,
}:
let
  localOnlyProvider = {
    npm = "@ai-sdk/openai-compatible";
    name = "Local AI stack";
    options = {
      baseURL = config.services.aiStack.localRouterUrl;
      apiKey = "{env:${cfg.localOnly.apiKeyEnv}}";
    };
    models = lib.genAttrs [ cfg.localOnly.model ] (name: {
      inherit name;
    });
  };
  # Replace the configured provider map with the on-host router, then pin the
  # selected models and disable remote-facing features.
  localOnlySettings =
    if cfg.localOnly.enable then
      lib.removeAttrs settings [ "enabled_providers" ]
      // {
        provider = {
          "local-router" = localOnlyProvider;
        };
        model = "local-router/${cfg.localOnly.model}";
        small_model = "local-router/${cfg.localOnly.model}";
        agent = { };
        autoupdate = false;
        share = "disabled";
        plugin = [ ];
        experimental = (settings.experimental or { }) // {
          openTelemetry = false;
        };
      }
    else
      settings;
  settingsJson =
    pkgs.runCommand "opencode.json"
      {
        nativeBuildInputs = [ pkgs.jq ];
        json = builtins.toJSON localOnlySettings;
        passAsFile = [ "json" ];
      }
      ''
        jq '.' "$jsonPath" > $out
      '';
  localRouterKeyEnv =
    lib.optionalAttrs (config.programs.litellmLocal.enable && !cfg.localOnly.enable)
      {
        LITELLM_LOCAL_KEY = config.programs.litellmLocal.clientToken;
      };
  routerEnv =
    lib.optionalAttrs (config.services.aiStack.llmRouterEndpoint != "" && !cfg.localOnly.enable)
      {
        LLM_ROUTER_URL = config.services.aiStack.llmRouterEndpoint;
      };
in
{
  settings = localOnlySettings;
  inherit settingsJson;
  inherit localRouterKeyEnv routerEnv;
  otelPluginEntries = if cfg.localOnly.enable then [ ] else otelPlugins;
  assertions = lib.optional cfg.localOnly.enable {
    assertion = !config.programs.ai.untrustedClis.enable;
    message = "programs.opencode.localOnly.enable cannot be combined with programs.ai.untrustedClis.enable.";
  };
}

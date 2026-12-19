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
  # Confirmed in the upstream OpenCode config schema (https://opencode.ai/config.json)
  # and the installed 1.19.6 bundled schema: enabled_providers is an allowlist;
  # model, small_model, autoupdate, share, provider.options.baseURL/apiKey and
  # experimental.openTelemetry are native keys.
  localOnlySettings =
    if cfg.localOnly.enable then
      settings
      // {
        provider = {
          "local-router" = localOnlyProvider;
        };
        enabled_providers = [ "local-router" ];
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

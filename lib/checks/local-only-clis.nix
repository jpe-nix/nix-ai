# Local-only Qwen Code and OpenCode routing regression check.
{
  pkgs,
  mkHmConfig,
}:
let
  inherit (pkgs) lib;
  helpers = import ./helpers.nix { inherit pkgs; };
  localOnlyApiKeyEnv = (import ../../vars/ai-stack.nix).router.localOnlyApiKeyEnv;
  localOnly = mkHmConfig [
    {
      programs = {
        ai.untrustedClis.enable = false;
        # A resident Qwen model server listens on its own loopback port.
        mlx.catalog.qwen4-35b-a3b-mlx.class = "resident";
        qwen-code = {
          localOnly.enable = true;
          extraSettings = {
            modelProviders = [
              {
                name = "remote-test";
                protocol = "openai";
                baseUrl = "https://remote.example.invalid/v1";
                envKey = "REMOTE_TEST_KEY";
                models = [
                  { name = "remote-model"; }
                ];
              }
            ];
            general.enableAutoUpdate = true;
            privacy.usageStatisticsEnabled = true;
            telemetry = {
              enabled = true;
              otlpEndpoint = "https://telemetry.example.invalid";
            };
            tools.sandbox = false;
          };
        };
        opencode = {
          localOnly.enable = true;
          extraSettings = {
            provider.remote-test = {
              npm = "@ai-sdk/openai-compatible";
              options = {
                baseURL = "https://remote.example.invalid/v1";
                apiKey = "{env:REMOTE_TEST_KEY}";
              };
              models.remote-model.name = "remote-model";
            };
            enabled_providers = [ "remote-test" ];
            model = "remote-test/remote-model";
            autoupdate = true;
            share = "auto";
            experimental.openTelemetry = true;
            plugin = [ "remote-telemetry" ];
          };
        };
      };
      # A remote endpoint may be configured globally, but localOnly clients
      # must keep using the on-host endpoint.
      services.aiStack = {
        llmEndpoint = "router";
        llmRouterEndpoint = "https://remote.example.invalid/v1";
        llmEndpointBearerFromEnv = true;
      };
    }
  ];
  qwenConflict = mkHmConfig [
    {
      programs.ai.untrustedClis.enable = true;
      programs.qwen-code.localOnly.enable = true;
    }
  ];
  opencodeConflict = mkHmConfig [
    {
      programs.ai.untrustedClis.enable = true;
      programs.opencode.localOnly.enable = true;
    }
  ];

  qwen = localOnly.config.programs.qwen-code;
  qwenSettings = qwen.generatedSettings;
  opencode = localOnly.config.programs.opencode;
  opencodeSettings =
    builtins.fromJSON
      localOnly.config.home.file."${opencode.configDir}/opencode.json".source.json;
  localEndpoint = localOnly.config.services.aiStack.localRouterUrl;
  qwenExpectedProvider = [
    {
      id = "coding";
      name = "coding";
      baseUrl = localEndpoint;
      envKey = localOnlyApiKeyEnv;
    }
  ];
  opencodeExpectedProvider = {
    npm = "@ai-sdk/openai-compatible";
    name = "Local AI stack";
    options = {
      baseURL = localEndpoint;
      apiKey = "{env:${localOnlyApiKeyEnv}}";
    };
    models.coding.name = "coding";
  };
  qwenConflictEvaluation = builtins.tryEval (builtins.deepSeq qwenConflict.config.assertions true);
  opencodeConflictEvaluation = builtins.tryEval (
    builtins.deepSeq opencodeConflict.config.assertions true
  );
  packageNames = map lib.getName localOnly.config.home.packages;
in
{
  local-only-clis-routing =
    assert !localOnly.config.programs.ai.untrustedClis.enable;
    assert qwen.enable && opencode.enable;
    assert builtins.hasAttr ".qwen/settings.json" localOnly.config.home.file;
    assert !(builtins.hasAttr "qwenCodeSettingsMerge" localOnly.config.home.activation);
    assert builtins.elem "qwen-code" packageNames;
    assert builtins.elem "opencode" packageNames;
    assert builtins.attrNames qwenSettings.modelProviders == [ "openai" ];
    assert qwenSettings.modelProviders.openai == qwenExpectedProvider;
    # The sandbox opens only the port the client is pinned to, even with MLX residents on the host.
    assert lib.length qwen.sandboxLocalPorts == 1;
    assert lib.hasInfix ":${toString (lib.head qwen.sandboxLocalPorts)}/" localEndpoint;
    assert qwenSettings.model.name == "coding";
    assert qwenSettings.env == { };
    assert qwenSettings.security.auth.selectedType == "openai";
    assert qwenSettings.security.auth.enforcedType == "openai";
    assert qwenSettings.security.auth.useExternal == false;
    assert qwenSettings.general.enableAutoUpdate == false;
    assert qwenSettings.privacy.usageStatisticsEnabled == false;
    # This proves the unconditional local-only telemetry pin wins.
    assert qwenSettings.telemetry == { enabled = false; };
    assert qwenSettings.tools.sandbox == pkgs.stdenv.hostPlatform.isDarwin;
    assert
      (localOnly.config.home.sessionVariables.QWEN_SANDBOX or null)
      == (if pkgs.stdenv.hostPlatform.isDarwin then "sandbox-exec" else null);
    assert
      (localOnly.config.home.sessionVariables.SEATBELT_PROFILE or null)
      == (if pkgs.stdenv.hostPlatform.isDarwin then "restrictive-open" else null);
    assert opencodeSettings.provider == { "local-router" = opencodeExpectedProvider; };
    assert !(opencodeSettings ? enabled_providers);
    assert opencodeSettings.model == "local-router/coding";
    assert opencodeSettings.small_model == "local-router/coding";
    assert opencodeSettings.autoupdate == false;
    assert opencodeSettings.share == "disabled";
    assert opencodeSettings.experimental.openTelemetry == false;
    assert opencodeSettings.plugin == [ ];
    assert opencodeSettings.permission.bash."*" == "allow";
    assert opencodeSettings.permission.bash."sudo rm*" == "deny";
    helpers.mkMarker "check-local-only-clis-routing" "local-only endpoints verified";

  local-only-clis-conflict-assertions =
    assert !qwenConflictEvaluation.success;
    assert !opencodeConflictEvaluation.success;
    helpers.mkMarker "check-local-only-clis-conflicts" "untrusted/local-only conflicts rejected";
}

{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.claude.langfuseHook;
  hookSource = pkgs.fetchFromGitHub {
    owner = "langfuse";
    repo = "claude-observability-plugin";
    rev = "b1619f994240ad49de4a97caa01d7d7853944fc0";
    hash = "sha256-Sre9VdShLbnr5NUsYemrYSbBlwFtxZSqd6dDTADq+Kk=";
  };
  hookCommand = lib.escapeShellArgs [
    "${pkgs.coreutils}/bin/env"
    # Placeholders: the SDK does not start without a key pair.
    "LANGFUSE_PUBLIC_KEY=claude"
    "LANGFUSE_SECRET_KEY=unused"
    "LANGFUSE_BASE_URL=${cfg.baseUrl}"
    "LANGFUSE_OTEL_TRACES_EXPORT_PATH=v1/traces"
    "CC_LANGFUSE_MAX_CHARS=40000"
    "CC_LANGFUSE_CAPTURE_IMAGES=false"
    (lib.getExe pkgs.uv)
    "run"
    "--quiet"
    "--script"
    "${hookSource}/hooks/langfuse_hook.py"
  ];
in
{
  options.programs.claude.langfuseHook = {
    enable = lib.mkEnableOption "the asynchronous Langfuse Claude Code Stop hook";

    baseUrl = lib.mkOption {
      type = lib.types.str;
      default = "";
      description = "HTTPS base URL of the OTLP collector; required when enabled, with no default endpoint.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = lib.hasPrefix "https://" cfg.baseUrl;
        message = "programs.claude.langfuseHook.baseUrl must be an https URL when enabled.";
      }
    ];

    programs.claude.hooks.events.Stop = [
      {
        hooks = [
          {
            type = "command";
            command = hookCommand;
            async = true;
          }
        ];
      }
    ];
  };
}

{
  pkgs,
  hmConfigMcpLaunchPrefix,
  mkHmConfig,
}:
let
  helpers = import ./helpers.nix { inherit pkgs; };
  codexOnDemandNames = hmConfigMcpLaunchPrefix.config.programs.codex.mcpServerNames;
  claudeHttpTest =
    builtins.fromJSON
      hmConfigMcpLaunchPrefix.config.home.file.".claude/mcp-available/http-test.json".text;
  hmConfigSplunk = mkHmConfig [
    { programs.aiMcp.gatewayBaseUrl = "https://example.invalid/gateway"; }
  ];
  claudeSplunk =
    builtins.fromJSON
      hmConfigSplunk.config.home.file.".claude/mcp-available/splunk.json".text;
  hmConfigSplunkLaunchPrefix = mkHmConfig [
    {
      programs.aiMcp = {
        gatewayBaseUrl = "https://example.invalid/gateway";
        launchPrefixFor =
          vars:
          if vars == [ "SPLUNK_MCP_TOKEN" ] then
            [
              "/test/openbao-run"
              "--secret"
              "SPLUNK_MCP_TOKEN=ai/mcp/splunk#SPLUNK_MCP_TOKEN"
              "--"
            ]
          else
            [ "/test/injector" ] ++ vars ++ [ "--" ];
      };
    }
  ];
  claudeSplunkLaunchPrefix =
    builtins.fromJSON
      hmConfigSplunkLaunchPrefix.config.home.file.".claude/mcp-available/splunk.json".text;
in
{
  mcp-on-demand-codex-auth =
    assert
      builtins.elem "http-test" codexOnDemandNames
      || throw "Codex did not render its selected on-demand MCP server: ${builtins.toJSON codexOnDemandNames}";
    assert
      claudeHttpTest.mcpServers.http-test.headersHelper == pkgs.lib.escapeShellArgs [
        "/test/injector"
        "TEST_TOKEN"
        "--"
        "sh"
        "-c"
        "printf '{\"Authorization\":\"Bearer %s\"}\\\\n' \"$TEST_TOKEN\""
      ]
      || throw "Claude did not render the on-demand bearer env var as a prefixed per-connection header helper: ${builtins.toJSON claudeHttpTest}";
    helpers.mkMarker "check-mcp-on-demand-codex-auth" "Claude and Codex render selected on-demand bearer-authenticated MCP servers";

  splunk-mcp-gateway-route =
    assert
      hmConfigSplunk.config.programs.aiMcp.servers.splunk.type == "http"
      && hmConfigSplunk.config.programs.aiMcp.servers.splunk.bearer_token_env_var == "SPLUNK_MCP_TOKEN"
      || throw "Splunk MCP must be an http gateway route authenticated by SPLUNK_MCP_TOKEN";
    assert
      claudeSplunk.mcpServers.splunk.headers.Authorization == "Bearer \${SPLUNK_MCP_TOKEN}"
      || throw "Claude's no-prefix Splunk route must retain its environment-backed Authorization header: ${builtins.toJSON claudeSplunk}";
    assert
      claudeSplunkLaunchPrefix.mcpServers.splunk.headersHelper == pkgs.lib.escapeShellArgs [
        "/test/openbao-run"
        "--secret"
        "SPLUNK_MCP_TOKEN=ai/mcp/splunk#SPLUNK_MCP_TOKEN"
        "--"
        "sh"
        "-c"
        "printf '{\"Authorization\":\"Bearer %s\"}\\\\n' \"$SPLUNK_MCP_TOKEN\""
      ]
      && !((claudeSplunkLaunchPrefix.mcpServers.splunk.headers or { }) ? Authorization)
      || throw "Claude's Splunk route did not render its bearer helper through the configured launch prefix: ${builtins.toJSON claudeSplunkLaunchPrefix}";
    helpers.mkMarker "check-splunk-mcp-gateway-route" "Splunk MCP is a gateway route, not a local stdio launcher";
}

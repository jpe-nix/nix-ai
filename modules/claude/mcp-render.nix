# Claude Code MCP rendering
#
# Split out of claude-config.nix: every client renders the shared catalog
# through its own key allowlist, and Claude additionally renders the on-demand
# tier to one attachable file per server. Kept here so claude-config.nix stays
# under the org file-size limit — the repo's convention is to split a file that
# drifts past the threshold, never to raise the threshold.
{
  lib,
  config,
}:
let
  mcpClient = import ../mcp/client.nix { inherit lib; };
  facadeCanarySelected =
    config.programs.aiMcp.facadeCanary || config.programs.aiMcp.facadeCanaryClients.claude;
  callerFacadeServer =
    let
      server = config.programs.aiMcp.facadeServer;
      keyEnv = mcpClient.callerKeyEnvFor {
        inherit (config.programs.claude) callerId;
        inherit (config.programs.aiMcp) callerRegistry;
      };
    in
    server
    // {
      env_http_headers = (server.env_http_headers or { }) // {
        "X-Agent-Key" = keyEnv;
      };
    };

  # Claude Code's own key allowlist. Every client keeps its own normalizer
  # because the target schemas genuinely differ (Codex takes env_vars and
  # timeouts, opencode fuses command+args, qwen splits url/httpUrl); only the
  # filter/exclude step is shared, via mcpClient.renderServers below.
  normalizeClaudeMcpServer =
    original:
    let
      bearerTokenEnvVar = original.bearer_token_env_var;
      bearerTokenLaunchPrefix =
        if bearerTokenEnvVar == null then
          [ ]
        else if original.launchPrefix != [ ] then
          original.launchPrefix
        else if config.programs.aiMcp.launchPrefixFor != null then
          config.programs.aiMcp.launchPrefixFor [ bearerTokenEnvVar ]
        else
          [ ];
      bearerTokenUsesLaunchPrefix = bearerTokenLaunchPrefix != [ ];
      # Claude reads credential variables in remote headers as empty in some
      # cases. A headersHelper reads this consumer's current environment on
      # every connection, avoiding OAuth discovery and stale session headers.
      envHeaders =
        lib.optional
          (bearerTokenEnvVar != null && (bearerTokenUsesLaunchPrefix || !(original.headers ? Authorization)))
          {
            name = "Authorization";
            prefix = "Bearer ";
            var = bearerTokenEnvVar;
          }
        ++ lib.mapAttrsToList (name: var: {
          inherit name var;
          prefix = "";
        }) original.env_http_headers;
      headerFormat = "{${
        lib.concatMapStringsSep "," (
          header: "${builtins.toJSON header.name}:${builtins.toJSON "${header.prefix}%s"}"
        ) envHeaders
      }}\\n";
      headersHelperScript = "printf ${lib.escapeShellArg headerFormat} ${
        lib.concatMapStringsSep " " (header: "\"$" + header.var + "\"") envHeaders
      }";
      unprefixedHeadersHelper = "printf ${lib.escapeShellArg "{${lib.concatMapStringsSep "," (header: "${builtins.toJSON header.name}:${builtins.toJSON "${header.prefix}%s"}") envHeaders}}\\n"} ${
        lib.concatMapStringsSep " " (header: "\"\${${header.var}}\"") envHeaders
      }";
      server =
        if envHeaders != [ ] then
          original
          // {
            headersHelper =
              if bearerTokenUsesLaunchPrefix then
                lib.escapeShellArgs (
                  bearerTokenLaunchPrefix
                  ++ [
                    "sh"
                    "-c"
                    headersHelperScript
                  ]
                )
              else
                unprefixedHeadersHelper;
            headers = builtins.removeAttrs original.headers (map (header: header.name) envHeaders);
          }
        else
          original;
    in
    lib.filterAttrs (
      name: value:
      lib.elem name [
        "type"
        "command"
        "args"
        "env"
        "url"
        "headers"
        "headersHelper"
        "disabled"
      ]
      && value != null
      && value != [ ]
      && value != { }
      && !(name == "disabled" && !value)
    ) server;

  mcpServers = mcpClient.renderServers {
    inherit (config.programs.aiMcp) enabledServers;
    inherit (config.programs.aiMcp) facadeCanary facadeCanaryClients;
    facadeServer = callerFacadeServer;
    excluded = config.programs.claude.excludedMcpServers;
    normalize = normalizeClaudeMcpServer;
    client = "claude";
    callerId = config.programs.claude.callerId;
    callerRegistry = config.programs.aiMcp.callerRegistry;
  };
  mcpServerNames = lib.attrNames mcpServers;

  # Specialist-owned servers render into their specialist agent's frontmatter only.
  specialistMcpServers = mcpClient.renderServers {
    enabledServers = config.programs.aiMcp.specialistServers;
    excluded = config.programs.claude.excludedMcpServers;
    normalize = normalizeClaudeMcpServer;
    client = "claude";
    callerId = config.programs.claude.callerId;
    callerRegistry = config.programs.aiMcp.callerRegistry;
  };

  # Servers held out of the always-on profile (programs.aiMcp.onDemandServers)
  # are still rendered, one ready-to-attach file each, so nothing a session
  # might need becomes unreachable:
  #   claude --mcp-config ~/.claude/mcp-available/zammad.json
  onDemandMcpServers = mcpClient.renderServers {
    enabledServers = config.programs.aiMcp.onDemandEnabledServers;
    inherit (config.programs.aiMcp) facadeCanary facadeCanaryClients;
    facadeServer = callerFacadeServer;
    excluded = config.programs.claude.excludedMcpServers;
    normalize = normalizeClaudeMcpServer;
    client = "claude";
    onDemand = true;
    callerId = config.programs.claude.callerId;
    callerRegistry = config.programs.aiMcp.callerRegistry;
  };

  onDemandMcpFiles = lib.mapAttrs' (name: server: {
    name = ".claude/mcp-available/${name}.json";
    value.text = builtins.toJSON { mcpServers.${name} = server; };
  }) onDemandMcpServers;
  onDemandMcpServerNames = lib.attrNames onDemandMcpServers;
in
{
  # A selected facade owns Claude's final attrsOf map even if downstream
  # modules define programs.claude.mcpServers entries.
  mcpServers = if facadeCanarySelected then lib.mkForce mcpServers else mcpServers;
  inherit
    mcpServerNames
    onDemandMcpFiles
    onDemandMcpServerNames
    specialistMcpServers
    ;
  enabledMcpjsonServers =
    if facadeCanarySelected then
      onDemandMcpServerNames
    else
      builtins.attrNames config.programs.aiMcp.onDemandEnabledServers;
}

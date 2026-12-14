# Shared MCP client helpers
#
# Every AI client module renders the same shared catalog into its own config
# format: filter out the per-tool excludes, then run a tool-specific
# normalizer. This centralizes that filter/render step and the two duplicated
# option definitions (excludedMcpServers + mcpServerNames) so each client only
# supplies its normalizer.
{ lib }:
rec {
  callerKeyEnvFor =
    { callerId, callerRegistry }:
    let
      callerIdValid = callerId != null && builtins.match "[a-z0-9]+(-[a-z0-9]+)*" callerId != null;
      hasCallers =
        callerRegistry != null
        && builtins.isAttrs callerRegistry
        && callerRegistry ? callers
        && builtins.isAttrs callerRegistry.callers;
      registered = callerIdValid && hasCallers && callerRegistry.callers ? ${callerId};
      callerRecord = if registered then callerRegistry.callers.${callerId} else null;
      hasTiers =
        callerRegistry != null
        && builtins.isAttrs callerRegistry
        && callerRegistry ? tiers
        && builtins.isList callerRegistry.tiers;
    in
    assert callerIdValid || throw "MCP caller ID must be a lowercase hyphenated identifier";
    assert
      registered
      || throw "MCP caller ID `${callerId}` is not registered in homelab-contracts callers.json";
    assert
      builtins.isAttrs callerRecord
      || throw "MCP caller `${callerId}` record in homelab-contracts callers.json must be an object";
    assert
      callerRecord ? trust_tier
      || throw "MCP caller `${callerId}` record in homelab-contracts callers.json is missing required field `trust_tier`";
    # Additive contract fields (e.g. consumer_class) are tolerated; only trust_tier is read.
    assert
      builtins.isString callerRecord.trust_tier
      && builtins.match "[a-z][a-z0-9_-]*" callerRecord.trust_tier != null
      || throw "MCP caller `${callerId}` trust_tier must match the schema-1 lowercase tier-name pattern";
    assert hasTiers || throw "homelab-contracts callers.json must declare its schema-1 `tiers` list";
    assert
      lib.elem callerRecord.trust_tier callerRegistry.tiers
      || throw "MCP caller `${callerId}` trust_tier `${callerRecord.trust_tier}` is not declared in homelab-contracts callers.json tiers";
    "GATEWAY_KEY_" + lib.toUpper (builtins.replaceStrings [ "-" ] [ "_" ] callerId);

  bridgeEnvHeaders =
    pkgs: server:
    if server.url == null || server.env_http_headers == { } then
      server
    else
      server
      // {
        command = lib.getExe (import ./mcp-remote.nix { inherit pkgs; });
        args = [
          server.url
        ]
        ++ lib.concatLists (
          lib.mapAttrsToList (name: value: [
            "--header"
            "${name}:${value}"
          ]) (builtins.removeAttrs server.headers (builtins.attrNames server.env_http_headers))
        )
        ++ lib.concatLists (
          lib.mapAttrsToList (name: var: [
            "--header"
            "${name}:\${${var}}"
          ]) server.env_http_headers
        );
        url = null;
      };

  # programs.aiMcp.enabledServers is already filtered for disabled/global-exclude
  # (modules/mcp/default.nix). Unselected clients apply the per-tool excludes;
  # a selected facade client instead receives only the canonical route, while
  # its on-demand invocation is empty.
  #
  # `client` is this renderer's own name, used to resolve a server's
  # clientNameEnv. The key itself needs no stripping: every normalizer is a key
  # allowlist and none of them list it.
  renderServers =
    {
      enabledServers,
      excluded ? [ ],
      normalize,
      client ? null,
      facadeCanary ? false,
      facadeCanaryClients ? { },
      facadeServer ? null,
      onDemand ? false,
      callerId ? null,
      callerRegistry ? null,
    }:
    let
      selected = facadeCanary || (client != null && (facadeCanaryClients.${client} or false));
      clientServers =
        if selected then
          if onDemand then { } else { agent-facade = facadeServer; }
        else
          # A client with no registered caller id has no gateway key, so it gets no A2A servers.
          lib.filterAttrs (
            name: server:
            !lib.elem name excluded && (callerId != null || (server.clientGatewayKeyEnv or null) == null)
          ) enabledServers;
      withClientName =
        server:
        if client == null || server.clientNameEnv == null then
          server
        else
          server
          // {
            env = server.env // {
              ${server.clientNameEnv} = client;
            };
          };
      withCallerGatewayKey =
        server:
        if server.clientGatewayKeyEnv == null then
          server
        else
          let
            urlEnv =
              if server.clientUrlEnv == null then
                throw "MCP server `${server.command}` requires clientUrlEnv when clientGatewayKeyEnv is set"
              else
                server.clientUrlEnv;
            keyEnv = callerKeyEnvFor {
              inherit callerId callerRegistry;
            };
            script = ''
              unset mcp_a2a_peer_url mcp_a2a_caller_token
              mcp_a2a_peer_url="''$${urlEnv}"
              mcp_a2a_caller_token="''$${keyEnv}"
              unset ${lib.escapeShellArg urlEnv} ${lib.escapeShellArg keyEnv}
              export A2A_PEERS="$mcp_a2a_peer_url"
              export ${server.clientGatewayKeyEnv}="$mcp_a2a_caller_token"
              exec "$@"
            '';
          in
          (lib.removeAttrs server [
            "clientUrlEnv"
            "clientGatewayKeyEnv"
          ])
          // {
            command = "sh";
            args = [
              "-c"
              (lib.strings.trim script)
              "a2a-mcp"
              server.command
            ]
            ++ server.args;
          };
    in
    lib.mapAttrs (_: server: normalize (withCallerGatewayKey (withClientName server))) clientServers;

  mkClientOptions = tool: {
    callerId = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      internal = true;
      description = "Registered caller ID used for authenticated agentgateway MCP routes from ${tool}.";
    };

    excludedMcpServers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Additional MCP servers to exclude from the shared cross-agent profile for ${tool} only.";
    };

    mcpServerNames = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      readOnly = true;
      internal = true;
      description = "Names of MCP servers emitted to ${tool}'s config; read-only.";
    };
  };
}

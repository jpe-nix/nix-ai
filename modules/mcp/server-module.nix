# Submodule type for one programs.aiMcp server entry. Extracted from
# default.nix to stay under the 12KB file-size gate.
{ lib }:
lib.types.submodule {
  options = {
    type = lib.mkOption {
      type = lib.types.enum [
        "stdio"
        "sse"
        "http"
      ];
      default = "stdio";
    };
    command = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
    };
    args = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
    };
    env = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
    };
    env_vars = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
    };
    # argv prepended to `command` at render time, e.g. a wrapper that
    # supplies `env_vars`. Where the values come from is the consumer's
    # concern; this module only splices the list in.
    launchPrefix = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
    };
    # Servers that report which agent runtime invoked them need a different
    # value per client, which `env` (one attrset shared by every renderer)
    # cannot express. Naming the variable here lets modules/mcp/client.nix
    # fill in each client's own name as it renders.
    clientNameEnv = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
    };
    # These fields keep only source variable names in the shared catalog. The
    # client renderer maps the selected caller's key into the bridge child.
    clientUrlEnv = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "[A-Za-z_][A-Za-z0-9_]*");
      default = null;
      description = "Runtime URL environment variable forwarded to this stdio server by each shared client.";
    };
    clientGatewayKeyEnv = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Child environment variable populated from the calling client's registered gateway key.";
    };
    cwd = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
    };
    url = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
    };
    headers = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
    };
    timeout = lib.mkOption {
      type = lib.types.nullOr lib.types.int;
      default = null;
    };
    startup_timeout_sec = lib.mkOption {
      type = lib.types.nullOr lib.types.int;
      default = null;
    };
    tool_timeout_sec = lib.mkOption {
      type = lib.types.nullOr lib.types.int;
      default = null;
    };
    disabled = lib.mkOption {
      type = lib.types.bool;
      default = false;
    };
    required = lib.mkOption {
      type = lib.types.nullOr lib.types.bool;
      default = null;
    };
    enabled_tools = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
    };
    disabled_tools = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
    };
    bearer_token_env_var = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
    };
    env_http_headers = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
    };
    http_headers = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
    };
    oauth_resource = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
    };
    scopes = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
    };
  };
}

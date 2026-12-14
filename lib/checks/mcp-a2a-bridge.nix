# The A2A bridge wrapper hands the peer URL and the caller's gateway key to the
# bridge under its own names: running the rendered command must expose both
# values as A2A_PEERS and A2A_TOKEN and leave neither source variable behind.
{ pkgs, ... }:
let
  inherit (pkgs) lib;
  client = import ../../modules/mcp/client.nix { inherit lib; };
  probe = pkgs.writeShellScript "a2a-env-probe" ''
    printf '%s|%s|%s|%s' "$A2A_PEERS" "$A2A_TOKEN" "''${PEER_A2A_URL-unset}" "''${GATEWAY_KEY_CLAUDE_CODE-unset}"
  '';
  registry = {
    callers.claude-code.trust_tier = "trusted";
    tiers = [ "trusted" ];
  };
  rendered =
    (client.renderServers {
      enabledServers.peer = {
        command = "${probe}";
        args = [ ];
        env = { };
        clientNameEnv = null;
        clientUrlEnv = "PEER_A2A_URL";
        clientGatewayKeyEnv = "A2A_TOKEN";
      };
      normalize = server: server;
      callerId = "claude-code";
      callerRegistry = registry;
    }).peer;
  script = builtins.elemAt rendered.args 1;
in
{
  mcp-a2a-bridge-env =
    assert rendered.command == "sh" || throw "A2A bridge server must render through the sh wrapper";
    assert
      lib.strings.trim script == script
      || throw "A2A bridge script args[1] must have no leading or trailing whitespace";
    assert
      !(lib.hasInfix "\${" script)
      || throw "A2A bridge script args[1] must not contain braced shell variable references";
    assert
      lib.hasInfix ("\"$" + "PEER_A2A_URL") script
      || throw "A2A bridge script args[1] must read the URL from its configured environment variable";
    pkgs.runCommand "check-mcp-a2a-bridge-env" { } ''
      got=$(PEER_A2A_URL=https://peer.example.invalid GATEWAY_KEY_CLAUDE_CODE=caller-key \
        ${pkgs.dash}/bin/dash -c ${lib.escapeShellArg script} \
        ${lib.escapeShellArgs (lib.drop 2 rendered.args)})
      want='https://peer.example.invalid|caller-key|unset|unset'
      if [ "$got" != "$want" ]; then
        echo "A2A bridge wrapper env: got '$got', want '$want'" >&2
        exit 1
      fi
      touch $out
    '';
}

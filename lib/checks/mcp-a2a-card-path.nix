# Proves mcp-a2a keeps the trailing slash on the peer base when resolving the agent card.
{ pkgs, ... }:
let
  mcpA2a = (import ../../modules/mcp/packages-node.nix { inherit pkgs; }).mcp-a2a;
in
{
  mcp-a2a-card-path = pkgs.runCommand "check-mcp-a2a-card-path" { } ''
    grep -rqF 'resolver.resolve(`''${base}/`)' ${mcpA2a}/lib/mcp-a2a/dist || {
      echo "mcp-a2a resolves the agent card without the trailing slash" >&2
      exit 1
    }
    touch $out
  '';
}

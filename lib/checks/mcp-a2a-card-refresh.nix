# Proves the stdio bridge refreshes known Agent Cards before accepting MCP requests, and follows a peer that moved.
{ pkgs, ... }:
let
  mcpA2a = (import ../../modules/mcp/packages-node.nix { inherit pkgs; }).mcp-a2a;
in
{
  mcp-a2a-card-refresh =
    pkgs.runCommand "check-mcp-a2a-card-refresh" { __darwinAllowLocalNetworking = true; }
      ''
        dist=${mcpA2a}/lib/mcp-a2a/dist
        grep -rqF 'peers.refreshKnownPeers()' "$dist" || {
          echo "mcp-a2a does not refresh known Agent Cards before connecting" >&2
          exit 1
        }
        grep -rqF 'await this.startupRefresh' "$dist" || {
          echo "mcp-a2a does not wait for startup refresh before using cached cards" >&2
          exit 1
        }
        grep -rqF 'refreshed Agent Card from' "$dist" || {
          echo "mcp-a2a does not report freshly fetched Agent Cards" >&2
          exit 1
        }
        grep -rqF 'using cached Agent Card for' "$dist" || {
          echo "mcp-a2a does not report cached Agent Card fallback" >&2
          exit 1
        }
        grep -rqF 'normalizeAgentCard(cached.card)' "$dist" || {
          echo "mcp-a2a does not validate cached Agent Cards before fallback" >&2
          exit 1
        }
        grep -rqF 'this.refreshedCards.get(base)' "$dist" || {
          echo "mcp-a2a does not keep the refreshed Agent Card for peer routing" >&2
          exit 1
        }
        ${pkgs.lib.getExe pkgs.nodejs_24} ${./mcp-a2a-card-moved.mjs} $dist/index.js
        touch $out
      '';
}

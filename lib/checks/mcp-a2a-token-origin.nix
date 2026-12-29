# Proves mcp-a2a sends its bearer token to declared peer origins only.
{ pkgs, ... }:
let
  mcpA2a = (import ../../modules/mcp/packages-node.nix { inherit pkgs; }).mcp-a2a;
in
{
  mcp-a2a-token-origin =
    pkgs.runCommand "check-mcp-a2a-token-origin" { __darwinAllowLocalNetworking = true; }
      ''
        ${pkgs.lib.getExe pkgs.nodejs_24} ${./mcp-a2a-token-origin.mjs} ${mcpA2a}/lib/mcp-a2a/dist/index.js
        touch "$out"
      '';
}

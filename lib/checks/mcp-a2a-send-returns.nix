# Proves mcp-a2a returns from a send as soon as the peer accepts the task, although the peer answers only when done.
{ pkgs, ... }:
let
  mcpA2a = (import ../../modules/mcp/packages-node.nix { inherit pkgs; }).mcp-a2a;
in
{
  mcp-a2a-send-returns =
    pkgs.runCommand "check-mcp-a2a-send-returns" { __darwinAllowLocalNetworking = true; }
      ''
        ${pkgs.lib.getExe pkgs.nodejs_24} ${./mcp-a2a-send-returns.mjs} ${mcpA2a}/lib/mcp-a2a/dist/index.js
        touch "$out"
      '';
}

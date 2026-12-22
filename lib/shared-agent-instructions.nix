# The public core that every command-line tool loads.
{ pkgs, instructions }:

pkgs.concatText "shared-agent-instructions" (
  map (file: "${instructions.pkg}/${file}") (import ./core-instruction-files.nix)
)

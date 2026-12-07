{
  description = "Orchestrator development shell";

  inputs.nix-devenv.url = "github:jpe-nix/nix-devenv?ref=v0";
  inputs.orchestrator-shell = {
    url = "github:jpe-nix/nix-devenv?ref=v0&dir=shells/orchestrator";
    inputs.nixpkgs.follows = "nix-devenv/nixpkgs";
  };

  outputs =
    { orchestrator-shell, ... }:
    {
      inherit (orchestrator-shell) devShells;
    };
}

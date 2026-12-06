{
  description = "MLX server development shell";

  inputs.nix-devenv.url = "github:jpe-nix/nix-devenv?ref=v0";
  inputs.mlx-server-shell = {
    url = "github:jpe-nix/nix-devenv?ref=v0&dir=shells/mlx-server";
    inputs.nixpkgs.follows = "nix-devenv/nixpkgs";
  };

  outputs =
    { mlx-server-shell, ... }:
    {
      inherit (mlx-server-shell) devShells;
    };
}

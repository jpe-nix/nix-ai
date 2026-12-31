# Per-pin paths relative to HOME give each service its own uv lock. MCP keys match the catalog.
let
  v = import ./versions.nix;
in
builtins.mapAttrs (name: pin: ".cache/nix-ai-uv/${name}-${builtins.hashString "sha256" pin}") {
  inherit (v) litellm parakeetMlx vllmMlx;
  mlx-audio = v.mlxAudioInstallSpec;
  mlx-lm-pr = v.mlxLmPrInstallSpec;
  omlx = v.omlxInstallSpec;
  google-workspace = v.gwsMcp;
  unifi = v.unifiMcpServer;
  zammad = v.zammadMcp;
}

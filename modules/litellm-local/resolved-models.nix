{ config, lib }:
let
  cfg = config.programs.litellmLocal;
  mlxWindows = config.programs.mlx.modelContextWindows or { };
  maxLocalContextWindow = 200000;
  mlxConcurrency = config.programs.mlx.modelConcurrencyLimits or { };
  resolveRung =
    m:
    let
      contextWindow =
        if m.contextWindow != null then
          m.contextWindow
        else if m.id != null then
          mlxWindows.${m.id} or null
        else
          null;
    in
    {
      inherit (m)
        name
        id
        router
        apiKeyEnv
        ;
      concurrency = if m.id != null then mlxConcurrency.${m.id} or null else null;
      contextWindow =
        if m.id != null && contextWindow != null then
          lib.min maxLocalContextWindow contextWindow
        else
          contextWindow;
    }
    // lib.optionalAttrs (m.id != null) {
      serverModelName = import ../../lib/model-server-name.nix {
        inherit lib;
        modelId = m.id;
        backend = config.programs.mlx.modelBackends.${m.id} or config.programs.mlx.modelServerBackend;
      };
    };
in
{
  resolvedLocalModels = map resolveRung cfg.localModels;
  resolvedChains = lib.mapAttrs (_: map resolveRung) cfg.isolatedChains;
}

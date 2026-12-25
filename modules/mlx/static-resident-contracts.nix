# Catalog-derived serving, routing, queue and timeout limits for static
# resident model servers (programs.mlx.staticResidentContracts).
{
  lib,
  config,
  cfg,
  enabled,
  entryFor,
  capContext,
  servedConcurrency,
}:
let
  derive = import ./derive.nix { inherit lib; };
  backendOf = entry: cfg.modelBackends.${entry.model} or cfg.modelServerBackend;
  # Only an oMLX default server can load an on-demand model from the Hugging Face cache.
  defaultResidentName = lib.findFirst (
    name:
    let
      entry = entryFor name;
    in
    enabled.${name}.class == "resident"
    && entry ? servicePort
    && backendOf entry == "omlx"
    && (config.services.aiStack.models.default or null) == entry.model
  ) null (lib.attrNames enabled);
  defaultServicePort =
    if defaultResidentName == null then null else (entryFor defaultResidentName).servicePort;
  contractEntries = lib.filterAttrs (
    name: sel:
    let
      entry = entryFor name;
    in
    (sel.class == "resident" && entry ? servicePort)
    || (sel.class == "swap" && backendOf entry == "omlx" && defaultServicePort != null)
  ) enabled;
in
lib.mapAttrs' (
  name: sel:
  let
    entry = entryFor name;
    onDemand = sel.class == "swap";
    servicePort = if onDemand then defaultServicePort else entry.servicePort;
    queueSize = entry.queueSize or 0;
    timeouts =
      if entry ? fixedTimeoutSeconds then
        {
          requestTimeoutSeconds = entry.fixedTimeoutSeconds;
          pipeTimeoutSeconds = 2 * entry.fixedTimeoutSeconds;
        }
      else
        derive.requestTimeouts {
          contextWindowTokens = capContext entry.contextWindowTokens;
          inherit (entry)
            maxOutputTokens
            queueSize
            prefillTokensPerSecond
            decodeTokensPerSecond
            ;
          concurrency = servedConcurrency entry;
        };
    roles = lib.filterAttrs (_: model: model == entry.model) config.services.aiStack.models;
    backend = backendOf entry;
    serverModelName = import ../../lib/model-server-name.nix {
      inherit lib backend;
      modelId = entry.model;
    };
  in
  lib.nameValuePair entry.model {
    inherit (entry)
      model
      maxOutputTokens
      weightGb
      ;
    inherit servicePort queueSize onDemand;
    contextWindowTokens = capContext entry.contextWindowTokens;
    concurrency = servedConcurrency entry;
    catalogKey = name;
    launchdLabel =
      if onDemand then
        null
      else if roles ? default then
        "dev.mlx-model-server"
      else
        "dev.mlx-model-server.${name}";
    inherit backend serverModelName;
    maxInputTokens = capContext entry.contextWindowTokens - entry.maxOutputTokens;
    timeoutSeconds = timeouts.requestTimeoutSeconds;
    inherit (timeouts) pipeTimeoutSeconds;
    inherit roles;
    mode = entry.mode or null;
  }
) contractEntries

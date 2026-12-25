# Catalog-derived serving, routing, queue and timeout limits for static
# resident model servers and the on-demand models that ride them
# (programs.mlx.staticResidentContracts).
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

  contractFor =
    name: servicePort:
    let
      entry = entryFor name;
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
      backend = cfg.modelBackends.${entry.model} or cfg.modelServerBackend;
      serverModelName = import ../../lib/model-server-name.nix {
        inherit lib backend;
        modelId = entry.model;
      };
    in
    {
      inherit (entry)
        model
        maxOutputTokens
        queueSize
        weightGb
        ;
      inherit servicePort;
      contextWindowTokens = capContext entry.contextWindowTokens;
      concurrency = servedConcurrency entry;
      catalogKey = name;
      launchdLabel = if roles ? default then "dev.mlx-model-server" else "dev.mlx-model-server.${name}";
      inherit backend serverModelName;
      maxInputTokens = capContext entry.contextWindowTokens - entry.maxOutputTokens;
      timeoutSeconds = timeouts.requestTimeoutSeconds;
      inherit (timeouts) pipeTimeoutSeconds;
      inherit roles;
      mode = entry.mode or null;
    };

  residentContracts = lib.mapAttrs' (
    name: _sel:
    let
      entry = entryFor name;
    in
    lib.nameValuePair entry.model (contractFor name entry.servicePort)
  ) (lib.filterAttrs (name: sel: sel.class == "resident" && (entryFor name) ? servicePort) enabled);

  # On-demand models ride the default-role resident's server, so their contract
  # takes that resident's port. With no default-role resident there is no
  # server to ride, and no on-demand contract either.
  defaultResident = lib.findFirst (contract: contract.roles ? default) null (
    lib.attrValues residentContracts
  );
  onDemandContracts =
    if defaultResident == null then
      { }
    else
      lib.mapAttrs' (
        name: _sel:
        let
          contract = contractFor name defaultResident.servicePort;
        in
        lib.nameValuePair contract.model (
          contract
          // {
            onDemand = true;
          }
        )
      ) (
        lib.filterAttrs (
          name: sel:
          sel.class == "swap" && builtins.hasAttr (entryFor name).model cfg.omlxOnDemandTtls
        ) enabled
      );
in
residentContracts // onDemandContracts

{
  config,
  lib,
  pkgs,
  nixAiRev,
  ...
}:
let
  cfg = config.programs.mlx;
  versions = import ../../lib/versions.nix;
  clusterSoftwareJson = builtins.toJSON {
    nix_ai = nixAiRev;
    inherit (versions) mlx;
    mlx_lm = versions.mlxLm;
    macos = "";
    inherit (cfg.clusterMode) model;
    model_revision = "";
  };
  parakeetMlxVersion = versions.parakeetMlx;
  inherit (versions) mlxVlmInstallSpec mlxAudioInstallSpec;
  inherit (versions) omlxPythonVersion;
  uvPythonVersion = (import ../../lib/python.nix { inherit pkgs; }).pythonVersion;

  mlxLmServer = import ./mlx-lm-server.nix {
    inherit
      pkgs
      cfg
      versions
      uvPythonVersion
      ;
  };
  mlxVlmServer = import ./mlx-vlm-server.nix {
    inherit pkgs mlxVlmInstallSpec uvPythonVersion;
  };
  omlxBasePath = "${config.home.homeDirectory}/.config/mlx/omlx";
  omlxServer = import ./omlx-server.nix {
    inherit pkgs omlxPythonVersion;
    basePath = omlxBasePath;
    # Time Machine leaves ~/Library/Caches out.
    cacheDir = "${config.home.homeDirectory}/Library/Caches/omlx";
    inherit (versions) omlxInstallSpec;
    inherit (cfg) modelTrustRemoteCode;
    defaultModel =
      if (cfg.modelBackends.${cfg.defaultModel} or null) == "omlx" then cfg.defaultModel else null;
    modelDir = "${cfg.huggingFaceHome}/hub";
    # oMLX's own ceiling is total RAM minus a tier reserve, which can sit above
    # the host's Metal wired cap. The guard keeps it under that cap, leaving the
    # same 4 GiB non-MLX wired baseline the host residency budget reserves.
    memoryGuardGb =
      let
        capMb = cfg.clusterMode.standaloneWiredLimitMb;
      in
      if capMb > 0 then capMb / 1024 - 4 else null;
  };
  mlxAudioServer = import ./mlx-audio-server.nix {
    inherit pkgs mlxAudioInstallSpec uvPythonVersion;
  };
  mlxLmPrServer = {
    pkg = mlxLmServer.prPkg;
    launchScriptBasename = mlxLmServer.prLaunchScriptBasename;
  };
  # nixpkgs names the package's multi-tool as its main program.
  llamaCppServer = pkgs.llama-cpp // {
    meta = pkgs.llama-cpp.meta // {
      mainProgram = "llama-server";
    };
  };
  mlxModelServerPkgs = {
    mlx-lm = mlxLmServer.pkg;
    mlx-lm-pr = mlxLmPrServer.pkg;
    omlx = omlxServer.pkg;
    mlx-vlm = mlxVlmServer.pkg;
    mlx-vlm-native = mlxVlmServer.nativePkg;
    mlx-audio = mlxAudioServer.pkg;
    llama-cpp = llamaCppServer;
  };
  mlxModelServerPkg = mlxModelServerPkgs.${cfg.modelServerBackend};
  apiUrl = "http://${cfg.host}:${toString cfg.port}/v1";
  clientApiUrl = config.services.aiStack.localRouterUrl;

  # The cluster lifecycle module uses these identifiers when it quiesces
  # standalone serving. Labels are taken from the selected resident contracts.
  residentAgentLabels = map (contract: contract.launchdLabel) (
    lib.attrValues cfg.staticResidentContracts
  );
  inherit (import ./serving-label.nix { inherit lib; }) isServingLabel;
  servingAgentLabels = map (agent: agent.config.Label) (
    lib.attrValues (
      lib.filterAttrs (_: agent: agent.enable && isServingLabel agent.config.Label) config.launchd.agents
    )
  );
  watchdogAgentLabel = "dev.mlx-model-server.watchdog";

  inherit
    (import ./model-server-pattern.nix {
      inherit
        lib
        cfg
        mlxLmServer
        mlxLmPrServer
        omlxServer
        mlxVlmServer
        mlxAudioServer
        llamaCppServer
        ;
    })
    modelServerProcessPattern
    ;
  inherit (import ./worker-env.nix { inherit lib cfg; }) workerEnv;
  inherit
    (import ./model-server-cmd.nix {
      inherit
        lib
        cfg
        mlxModelServerPkg
        mlxModelServerPkgs
        ;
    })
    mkModelArgs
    ;
in
{
  imports = import ./imports.nix;

  programs.mlx.omlxModelSettings = omlxServer.omlxModelSettings;
  programs.mlx.omlxMemoryGuardGb = omlxServer.memoryGuardGb;

  # A serving agent whose launchd override is disabled stays down across converges,
  # so every declared serving label is enabled before the agents are set up.
  home.activation.enableMlxServingAgents = lib.mkIf (cfg.enable && servingAgentLabels != [ ]) (
    lib.hm.dag.entryBetween [ "setupLaunchAgents" ] [ "writeBoundary" ] ''
      uid="$(id -u)"
      ${lib.concatMapStringsSep "\n" (label: ''
        run /bin/launchctl enable "gui/$uid/${label}"
      '') servingAgentLabels}
    ''
  );

  _module.args.mlxShared = {
    inherit
      cfg
      mlxModelServerPkg
      mlxModelServerPkgs
      mkModelArgs
      workerEnv
      parakeetMlxVersion
      mlxVlmInstallSpec
      omlxBasePath
      ;
    inherit
      apiUrl
      clientApiUrl
      uvPythonVersion
      residentAgentLabels
      watchdogAgentLabel
      modelServerProcessPattern
      clusterSoftwareJson
      ;
  };
}

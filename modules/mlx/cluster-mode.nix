# Two-Mac cluster mode. `mac-cluster on` activates the Home Manager profile "cluster" on both Macs: the
# normal model servers and the listed agents are off, and the coordinator runs one oMLX server for both.
# Home Manager stops and starts the agents; oMLX splits the model, starts the ranks and checks versions.
# The system configuration links the normal generation to /etc/mac-cluster/home.
{
  config,
  lib,
  pkgs,
  mlxShared,
  ...
}:
let
  inherit (mlxShared) cfg;
  ncfg = cfg.clusterMode;
  inherit (import ./serving-label.nix { inherit lib; }) isServingLabel;
  inherit (config.home) homeDirectory;
  stateDir = "Library/Application Support/mlx-cluster";

  # The system rebuild gate, the maintenance window and the model-server preflight read these two files.
  stateFiles = clustered: {
    "${stateDir}/link-state".text = if clustered then "up" else "down";
    "${stateDir}/peer-state.json".text = builtins.toJSON { armed = clustered; };
  };

  # shortcut: built by hand on both Macs, because no oMLX release is compiled for MLX 0.33, the first version that
  # frees locked memory after a stop. Its engine patches are kept in ~/.omlx-cluster/patches/window2. Use the pinned
  # release here when it is.
  omlx = "${homeDirectory}/.omlx-cluster/venv";

  # The local judge of the publish gate is one of the stopped servers, so the clustered model answers for it.
  limitsFile = ".config/mlx/resident-model-limits.json";
  clusterJudge.clients.ghGuard = {
    # The worker reaches the server through the return port of `mac-cluster on`.
    url = "http://127.0.0.1:${
      if ncfg.role == "coordinator" then "11440" else "11442"
    }/v1/chat/completions";
    inherit (ncfg) model;
    timeoutSeconds = 60;
  };

  # The server owns the rest of its settings file, so only these keys are declared. A request's own level wins.
  modelSettings = pkgs.writeText "mlx-cluster-model-settings.json" (
    builtins.toJSON {
      models.${ncfg.model} = {
        chat_template_kwargs.reasoning_effort = "max";
        thinking_budget_enabled = false;
      };
    }
  );

  stopped = lib.filterAttrs (
    _: agent:
    isServingLabel agent.config.Label || lib.elem agent.config.Label ncfg.quiesce.launchdLabels
  ) config.launchd.agents;
in
{
  config = lib.mkIf (cfg.enable && ncfg.enable) {
    assertions = [
      {
        assertion = lib.all (
          label: lib.any (agent: agent.config.Label == label) (lib.attrValues config.launchd.agents)
        ) ncfg.quiesce.launchdLabels;
        message = "programs.mlx.clusterMode.quiesce.launchdLabels: every label must belong to a Home Manager launchd agent.";
      }
    ];

    home.packages = [
      (pkgs.writeShellApplication {
        name = "mac-cluster";
        runtimeInputs = [ pkgs.jq ];
        runtimeEnv = {
          PEER = ncfg.peerSsh;
          OMLX = omlx;
          RDMA_LIMIT = ncfg.rdma.limit;
          RDMA_RESERVE = ncfg.rdma.reserve;
          CLUSTER_WIRED_MB = ncfg.wiredLimitMb;
          NORMAL_WIRED_MB = ncfg.standaloneWiredLimitMb;
          NORMAL_API = config.programs.litellmLocal.localEndpoint;
          QUIT_APPS = lib.concatStringsSep " " ncfg.quiesce.apps;
        };
        text = builtins.readFile ./scripts/mac-cluster.sh;
      })
    ];

    home.file = stateFiles false;

    specialisation.cluster.configuration = {
      home.file =
        lib.mapAttrs (_: lib.mkForce) (stateFiles true)
        // lib.optionalAttrs (config.home.file ? ${limitsFile}) {
          ${limitsFile}.text = lib.mkForce (
            builtins.toJSON (
              lib.recursiveUpdate (builtins.fromJSON config.home.file.${limitsFile}.text) clusterJudge
            )
          );
        };
      # Runs before the server starts. The first run keeps the file it found; copy that back to undo the change.
      home.activation = lib.optionalAttrs (ncfg.role == "coordinator") {
        clusterModelSettings = lib.hm.dag.entryBetween [ "setupLaunchAgents" ] [ "writeBoundary" ] ''
          settings_file="$HOME/.omlx-cluster/model_settings.json"
          export PATH="${pkgs.jq}/bin:$PATH"
          if [[ -f "$settings_file" && ! -e "$settings_file.before-nix" ]]; then
            $DRY_RUN_CMD cp -p "$settings_file" "$settings_file.before-nix"
          fi
          $DRY_RUN_CMD ${pkgs.runtimeShell} ${../scripts/merge-json-settings.sh} "${modelSettings}" "$settings_file"
        '';
      };
      launchd.agents =
        lib.mapAttrs (_: _: { enable = lib.mkForce false; }) stopped
        // lib.optionalAttrs (ncfg.role == "coordinator") {
          mlx-cluster-rank = {
            enable = true;
            config = {
              Label = "dev.mlx-cluster.rank";
              ProgramArguments = [
                "${omlx}/bin/omlx"
                "serve"
                "--base-path"
                "${homeDirectory}/.omlx-cluster"
                "--model-dir"
                "${cfg.huggingFaceHome}/hub"
                "--hf-cache"
                "--host"
                "127.0.0.1"
                "--port"
                "11440"
                "--max-concurrent-requests"
                "4"
                "--headless"
                # Named here, because the server keeps the last value it was started with in its settings file.
                "--sse-keepalive-mode"
                "chunk"
              ];
              EnvironmentVariables = {
                HF_HOME = cfg.huggingFaceHome;
                OMLX_DISTRIBUTED_REQUEST_READ_TIMEOUT = "7200";
              };
              RunAtLoad = true;
              # A killed rank loses an RDMA domain, so a stop gets time to end cleanly.
              ExitTimeOut = 120;
              ProcessType = "Interactive";
              StandardOutPath = "${homeDirectory}/Library/Logs/mlx-cluster/omlx.log";
              StandardErrorPath = "${homeDirectory}/Library/Logs/mlx-cluster/omlx.error.log";
            };
          };
        };
    };
  };
}

# Options of the two-Mac cluster mode; ./cluster-mode.nix explains it.
{ lib, ... }:
let
  inherit (lib) mkOption types;
  removed =
    name:
    lib.mkRemovedOptionModule [
      "programs"
      "mlx"
      "clusterMode"
      name
    ] "oMLX plans the split between both Macs.";
in
{
  imports = map removed [
    "shardingMode"
    "shardMemoryMb"
    "extraServerArgs"
    "quiesceCommand"
    "restoreCommand"
  ];

  options.programs.mlx.clusterMode = {
    enable = lib.mkEnableOption "the `mac-cluster` command and its Home Manager profile";

    role = mkOption {
      type = types.enum [
        "coordinator"
        "worker"
      ];
      description = "The coordinator runs the oMLX server and the command; the worker lends its memory.";
    };

    peerSsh = mkOption {
      type = types.str;
      default = "";
      example = "user@host";
      description = "SSH destination of the worker. Only the coordinator needs it.";
    };

    model = mkOption {
      type = types.str;
      default = "mlx-community--DeepSeek-V4.1-Flash-1214-oQ2e-mtp";
      description = "The clustered model's name on the oMLX server, for local clients. The saved plan decides what runs.";
    };

    wiredLimitMb = mkOption {
      type = types.ints.unsigned;
      default = 0;
      description = "iogpu.wired_limit_mb while the cluster runs; 0 is the macOS default. Needs a matching sudo rule.";
    };

    # Measured with the two-Mac plan of DeepSeek V4.1 Flash oQ2e: 86.4 GiB per Mac when loaded, 97.6 GiB while loading.
    loadPeakMb = mkOption {
      type = types.ints.unsigned;
      default = 98 * 1024;
      description = "Memory that must be available on each Mac before a start. A load peaks above its finished size.";
    };

    standaloneWiredLimitMb = mkOption {
      type = types.ints.unsigned;
      default = 0;
      description = "iogpu.wired_limit_mb outside cluster mode; 0 is the macOS default. Needs a matching sudo rule.";
    };

    rdma = {
      # Measured on macOS 27.3.1 with `ibv_devinfo -v`: max_pd 6, max_qp 3, max_cq 6 per device.
      limit = mkOption {
        type = types.ints.positive;
        default = 6;
        description = "RDMA protection domains per Thunderbolt device (max_pd).";
      };
      reserve = mkOption {
        type = types.ints.unsigned;
        default = 5;
        description = "Protection domains that stay free after a start. A failed start loses one until the next restart.";
      };
    };

    quiesce = {
      apps = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Bundle identifiers of apps the coordinator asks to quit.";
      };
      launchdLabels = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Labels of Home Manager launchd agents that are off in the cluster profile, besides the model servers.";
      };
    };

    schedule.enable = mkOption {
      type = types.bool;
      default = false;
      visible = false;
      description = "Has no effect: cluster mode starts by hand.";
    };
  };
}

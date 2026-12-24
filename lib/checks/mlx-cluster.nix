# The cluster profile stops the model servers and runs one oMLX server; the command refuses and goes back.
{
  pkgs,
  src,
  hmConfigCluster,
}:
let
  inherit (pkgs) lib;
  normal = hmConfigCluster.config;
  cluster = normal.specialisation.cluster.configuration;
  labels =
    config:
    map (agent: agent.config.Label) (
      lib.filter (agent: agent.enable) (lib.attrValues config.launchd.agents)
    );
  stopped = lib.subtractLists (labels cluster) (labels normal);
  link = config: config.home.file."Library/Application Support/mlx-cluster/link-state".text;
in
{
  mlx-cluster =
    assert link normal == "down" && link cluster == "up";
    assert lib.subtractLists (labels normal) (labels cluster) == [ "dev.mlx-cluster.rank" ];
    assert lib.elem "dev.mlx-model-server" stopped && lib.elem "dev.litellm-local" stopped;
    assert !(lib.any (lib.hasPrefix "dev.mlx-model-server") (labels cluster));
    # omlx is a Python file that names its own interpreter, so launchd starts it directly.
    assert lib.hasSuffix "/bin/omlx" (
      lib.head cluster.launchd.agents.mlx-cluster-rank.config.ProgramArguments
    );
    builtins.deepSeq cluster.launchd.agents.mlx-cluster-rank.config (
      pkgs.runCommand "check-mlx-cluster" { nativeBuildInputs = [ pkgs.jq ]; } ''
        bash ${src}/tests/test-mac-cluster.sh ${src}/modules/mlx/scripts/mac-cluster.sh
        touch $out
      ''
    );
}

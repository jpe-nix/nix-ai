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
  command = lib.findFirst (package: lib.getName package == "mac-cluster") null normal.home.packages;
  judge =
    config:
    (builtins.fromJSON config.home.file.".config/mlx/resident-model-limits.json".text).clients.ghGuard;
  link = config: config.home.file."Library/Application Support/mlx-cluster/link-state".text;
in
{
  mlx-cluster =
    assert link normal == "down" && link cluster == "up";
    # `off` waits for a server that runs in the normal mode.
    assert lib.any (
      contract:
      lib.hasInfix "NORMAL_API=http://127.0.0.1:${toString contract.servicePort}/v1\n" command.text
    ) (lib.attrValues normal.programs.mlx.staticResidentContracts);
    assert lib.subtractLists (labels normal) (labels cluster) == [ "dev.mlx-cluster.rank" ];
    # The publish gate asks the server that runs, and only the judge changes.
    assert
      (judge cluster).url == "http://127.0.0.1:11440/v1/chat/completions"
      && (judge cluster).model == cluster.programs.mlx.clusterMode.model
      && (judge normal).url != (judge cluster).url;
    assert lib.elem "dev.mlx-model-server" stopped && lib.elem "dev.litellm-local" stopped;
    assert !(lib.any (lib.hasPrefix "dev.mlx-model-server") (labels cluster));
    # omlx is a Python file that names its own interpreter, so launchd starts it directly.
    assert lib.hasSuffix "/bin/omlx" (
      lib.head cluster.launchd.agents.mlx-cluster-rank.config.ProgramArguments
    );
    assert !(normal.home.activation ? clusterModelSettings);
    builtins.deepSeq cluster.launchd.agents.mlx-cluster-rank.config (
      pkgs.runCommand "check-mlx-cluster" { nativeBuildInputs = [ pkgs.jq ]; } ''
        bash ${src}/tests/test-mac-cluster.sh ${src}/modules/mlx/scripts/mac-cluster.sh

        # The cluster profile sets the clustered model's level, keeps every other value and saves the first file.
        export HOME=$PWD/home DRY_RUN_CMD= model=${cluster.programs.mlx.clusterMode.model}
        file=$HOME/.omlx-cluster/model_settings.json
        mkdir -p "$(dirname "$file")"
        jq -n '{version: 4, models: {other: {max_tokens: 1}, (env.model): {max_tokens: 2,
          chat_template_kwargs: {reasoning_effort: "high", kept: true}, thinking_budget_enabled: true}}}' >"$file"
        cp "$file" before.json
        for _ in 1 2; do
          bash -eu ${pkgs.writeText "activation" cluster.home.activation.clusterModelSettings.data}
        done
        cmp before.json "$file.before-nix"
        jq '.models[env.model] |= (.chat_template_kwargs.reasoning_effort = "max" | .thinking_budget_enabled = false)' \
          before.json | diff - <(jq . "$file")
        touch $out
      ''
    );
}

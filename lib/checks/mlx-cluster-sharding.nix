# Sharding-mode regression test for modules/mlx/cluster-assertions.nix.
#
# The two sharding assertions are converses and neither substitutes the other.
# One rejects a pipeline-only architecture left on the tensor-parallel default,
# where mlx-lm splits nothing and every rank loads the whole model in silence.
# The other rejects shardingMode = "pipeline" on an architecture mlx-lm never
# pipelines, which aborts at rank start — loudly, but only after the wired
# ceiling is applied and a protection domain is spent, and nothing short of a
# reboot returns that domain.
#
# WHY THERE IS NO NEGATIVE FIXTURE. modelCatalogKey is an enum over the
# cluster-eligible catalog entries (options-cluster.nix filters on `cluster`),
# and no entry is eligible, so no config can name an architecture — the module
# system refuses the option value long before an assertion sees it. What this
# check holds is that both assertions EXIST, are reachable, and accept pipeline
# mode on a host that names its model directly. Deleting either fails it.
#
# Both are located by `message` rather than by list index, the same way
# ./mlx-catalog-roles.nix reads its assertions: an unrelated assertion landing
# beside these must not make the check silently read a different one.
{
  pkgs,
  hmConfigCluster,
}:
let
  helpers = import ./helpers.nix { inherit pkgs; };

  assertionMatching =
    pattern:
    let
      matches = builtins.filter (
        a: builtins.match pattern a.message != null
      ) hmConfigCluster.config.assertions;
    in
    if builtins.length matches == 1 then
      (builtins.head matches).assertion
    else
      throw "mlx-cluster-sharding: expected exactly one clusterMode assertion matching ${pattern}, found ${toString (builtins.length matches)}";
in
{
  mlx-cluster-sharding =
    assert
      assertionMatching ".*implements pipelining and NOT tensor parallelism.*"
      || throw "cluster sharding: a model named without a catalog entry must satisfy the pipeline-only assertion";
    assert
      assertionMatching ".*which mlx-lm does not pipeline.*"
      || throw "cluster sharding: shardingMode = \"pipeline\" on a model named without a catalog entry must satisfy the converse assertion too";
    helpers.mkMarker "check-mlx-cluster-sharding" "cluster sharding: the pipeline-only and pipeline-capable assertions are both present and accept a model named without a catalog entry";
}

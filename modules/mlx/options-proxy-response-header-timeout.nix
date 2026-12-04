#
# MLX Module — llama-swap response-header timeout options
#
# Split from options-proxy.nix for the 12KB file-size gate; see the split
# history of modules/mlx/options for the pattern. Both options concern the
# same first-byte timeout (a global default plus its per-model override) so
# they stay together in their own file rather than splitting further.
#
{ lib, ... }:
{
  options.programs.mlx = {
    proxy.responseHeaderTimeout = lib.mkOption {
      type = lib.types.ints.unsigned;
      # The configured bound stays below the router's 2400-second request
      # timeout, which the assertion in assertions.nix also enforces.
      default = 2125;
      description = "Seconds llama-swap waits for a worker's first response byte before treating the request as failed (per-model timeouts.responseHeader). Upstream defaults this to zero, meaning never; this module previously left the timeouts key unset entirely, so every model inherited that unbounded wait. A worker that accepts a request and then stalls before writing anything back (a hung generation loop, not a crash, so the connection stays open) never returns from the reverse proxy call, so its admission slot never releases. Set to zero to restore the unbounded upstream default. Per-model override: programs.mlx.modelResponseHeaderTimeouts.";
    };

    # See proxy.responseHeaderTimeout's own comment for the derivation and
    # the timeout-ladder ordering this must not cross (asserted in
    # assertions.nix). Top-level sibling of proxy, matching
    # modelConcurrencyLimits' placement (options-runtime.nix) as the
    # per-model override for a global proxy.* default.
    modelResponseHeaderTimeouts = lib.mkOption {
      type = lib.types.attrsOf lib.types.ints.unsigned;
      default = { };
      example = lib.literalExpression ''
        {
          "mlx-community/<large-context-model>" = 600;
        }
      '';
      description = "Per-physical-model override of programs.mlx.proxy.responseHeaderTimeout, for a model whose own context window or measured prefill rate needs a different first-byte bound than the global default -- a small model wedged should not wait as long as a large model's legitimate cold prefill. Keyed by physical model id; absent id falls back to proxy.responseHeaderTimeout.";
    };
  };
}

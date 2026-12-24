#
# MLX Module — KV cache and prefill options
#
# Sizing target: M4 Max 128 GB. The mlx-lm builder reads cacheMemoryMb and
# prefillBatchSize.
#
# The wired ceiling is per-host and set OUTSIDE this module, by nix-darwin's
# system.appleSiliconTunables.wiredLimitMb. Every value here is sized against
# that ceiling, not against physical RAM.
# https://docs.jacobpevans.com/local-llm/memory-ceilings
#
# Cache-size rationale (cacheMemoryMb default = 8192):
#   The KV cache working set is bounded by active sequences * maxTokens * 2 (K and V)
#   times the per-layer state. For the Qwen3.x MoE models in this registry, 4
#   active sequences at 8192 tokens fit comfortably in 6-8 GB. The default of
#   8192 MB covers that plus prefix-cache headroom. Larger reservations just
#   wire memory that is never used.
#
# History note (2026-05-13): the previous default of 32768 MB combined with
# hot-swap activity drove the host into 24 GB of swap and ~1 tok/s decode on
# the flagship model. Lowering to 8192 restores expected throughput. Raise on
# a per-host basis if a workload genuinely benefits from larger cache; do not
# raise the module default.
#
{ lib, ... }:
{
  options.programs.mlx = {
    # cacheMemoryMb — prompt-cache budget (mlx_lm --prompt-cache-bytes).
    # Default: 8192 (8 GB). Right-sized for 4 active sequences at maxTokens=8192 with
    # prefix-cache headroom; see the file-header rationale for
    # why the previous 32768 (32 GB) default was lowered.
    # Set to null to restore server auto-detect (~20% RAM = ~25.6 GB on 128 GB).
    # Ref: https://github.com/ml-explore/mlx-lm/issues/883
    cacheMemoryMb = lib.mkOption {
      type = lib.types.nullOr lib.types.ints.positive;
      default = 8192;
      description = "KV cache reservation in MB (mlx_lm --prompt-cache-bytes, capped at 16 GiB). Null = 8192. Default 8 GB right-sized for 4 active sequences at maxTokens=8192; raise per-host if a workload needs more.";
    };

    # bufferCacheLimitGb — per-worker cap on MLX's RETAINED free-buffer cache
    # (applied in-process by the mlx_lm launcher via mx.set_cache_limit). Bytes are not the problem — buffer COUNT is: every retained
    # free buffer stays in the process ResidencySet and counts against Metal's
    # ~499000 buffer-count ceiling ("[metal::malloc] Resource limit (499000)
    # exceeded" at ~31 GB active with ~90 GB free, 2026-07-09). Multi-resident
    # hosts multiply the retention. Capping the cache forces MLX to actually
    # free buffers back to Metal, trading a little re-allocation latency for
    # immunity headroom. 12 GB comfortably covers a resident brain's steady
    # working-set churn (weights are NOT part of this cache).
    bufferCacheLimitGb = lib.mkOption {
      type = lib.types.nullOr lib.types.ints.positive;
      default = 12;
      description = "Per-worker MLX retained-buffer-cache cap in GB (MLX_BUFFER_CACHE_LIMIT). Null = MLX default, which hoards enough buffers on multi-resident hosts to trip Metal's buffer-count ceiling under concurrency.";
    };

    # prefillBatchSize — Batch size for prompt prefill processing (--prefill-batch-size).
    # Default: null = server picks optimal value based on available memory.
    # Previously --prefill-step-size; renamed in v0.2.6.
    # Larger values can improve TTFT on long prompts but increase memory pressure.
    # Revisit: benchmark specific values if TTFT is a concern.
    prefillBatchSize = lib.mkOption {
      type = lib.types.nullOr lib.types.ints.positive;
      default = null;
      description = "Prefill batch size (tokens). Null = server default. Larger = faster TTFT, more memory.";
    };
  };
}

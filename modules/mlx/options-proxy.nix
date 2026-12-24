#
# MLX Module — model-swap proxy options (llama-swap)
#
# Split from options-runtime.nix for the 12KB file-size gate; see the split
# history of modules/mlx/options for the pattern.
#
# llama-swap sits on the API port and manages MLX model servers as child
# processes. Model switching is transparent: send a request with model: "X"
# and the proxy handles it.
#
{ lib, config, ... }:
let
  # concurrencyLimit ceiling — derived from the residency budget, not chosen.
  #
  # A worker's memory budget is programs.mlx.memoryHardLimitGb itself (see
  # modules/mlx/options-residency.nix) — read live so this adapts per host
  # instead of assuming the Studio's k=2/100 GiB shape.
  perWorkerBudgetGiB = config.programs.mlx.memoryHardLimitGb;
  # Peak 4-bit weight footprint in this registry (the 35B-class model,
  # modules/mlx/catalog-data.nix), rounded up to the next whole GiB —
  # the conservative direction, so this stays a ceiling.
  peakWeightGiB = 31;
  # Dense-attention KV cache cost per token, the pessimistic bound (MoE
  # families cost less, at 20 KiB/token). See docs/architecture/mlx-stack.md.
  kvPerTokenDenseKiB = 64;
  # Largest catalog context window actually compiled into a selected model.
  # One in-flight request at this ceiling sets the largest KV reservation to
  # budget for. maxRequestTokens is a vllm generation guard, not an MLX-LM
  # context declaration, so it must not stand in for this calculation.
  configuredContextWindows = lib.attrValues config.programs.mlx.modelContextWindows;
  maxGrantedRequestTokens = lib.foldl' lib.max 32768 configuredContextWindows;
  kvPerSeqGiB = (kvPerTokenDenseKiB * maxGrantedRequestTokens) / (1024 * 1024);
  # Memory-only headroom after the peak weight, sliced into pessimistic-KV
  # portions: how many concurrent max-length requests the budget FITS.
  # Fitting in memory is necessary but not sufficient — concurrencyLimit also
  # sets --decode-concurrency/--prompt-concurrency on Apple Silicon's single
  # GPU, where throughput collapses well before memory runs out. 4 is that
  # separate operator judgment about practical decode concurrency, not a
  # memory bound, so it caps the memory-derived value rather than replacing
  # it: tighten on memory, never loosen past operator judgment.
  operatorConcurrencyCap = 4;
  memoryFitCeiling = lib.max 1 ((perWorkerBudgetGiB - peakWeightGiB) / kvPerSeqGiB);
  concurrencyLimitCeiling = lib.min operatorConcurrencyCap memoryFitCeiling;
in
{
  options.programs.mlx = {
    proxy = {
      # groupSwap — llama-swap `groups.mlx-models.swap`. true (default) keeps
      # the one-resident-model posture: loading any model evicts the previous
      # one, so swap-thrash is impossible on RAM-constrained workstations.
      # false lets multiple registry models stay resident concurrently
      # (server-class hosts serving e.g. a large default plus a coder model);
      # the memory bound then falls to the selected server's cache budget plus
      # the host wired-memory ceiling. The host must size the resident sum.
      groupSwap = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether llama-swap unloads the resident model before loading another (groups.mlx-models.swap). Applies only when the resident models plus one swap-tier worker do not fit programs.mlx.maxResidentWorkers; when they fit, the resident group never swaps. A resident group that does not swap emits ttl = 0 for its members, so they stay loaded.";
      };
      idleTtl = lib.mkOption {
        type = lib.types.ints.unsigned;
        default = 900;
        description = "Idle TTL in seconds applied uniformly to every model in the registry (including the default-aliased one). 0 = never auto-unload (escape hatch). Default 900 s (15 min). Tightened twice: 3600 -> 1800 after the recurring `nix-ai#801` stuck-past-TTL incidents, then 1800 -> 900 after the 2026-06-10 performance-baseline RC14 snapshot showed a single healthy in-TTL ~50 GB worker plus the desktop working set saturating compressor + swap on a 128 GB host — idle-weight dwell is the dominant memory cost, and a 4-bit MoE model reloads from NVMe in 10-20 s, so eviction is cheap relative to the host-wide paging it prevents.";
      };
      concurrencyLimit = lib.mkOption {
        # The ceiling is derived above from the residency budget, then capped
        # at operatorConcurrencyCap (throughput, not memory, is the limit
        # past that point) — expressed in the type so a value the hardware
        # cannot honor cannot be represented rather than merely remembered.
        type = lib.types.ints.between 1 concurrencyLimitCeiling;
        default = 1;
        description = ''
          Max in-flight requests llama-swap will forward to a model server per
          model. Maps directly to the YAML key llama-swap reads
          (`concurrencyLimit`); excess requests get HTTP 429. A per-model
          `modelAdmissionLimits` entry overrides this fallback. Admission can
          include bounded worker waiters; active decode concurrency is set
          separately by `modelConcurrencyLimits`.

          Default 1, ceiling ${toString concurrencyLimitCeiling} on this host:
          min(operatorConcurrencyCap = ${toString operatorConcurrencyCap}, memory fit
          = ${toString memoryFitCeiling}). Memory fit derives from
          programs.mlx.memoryHardLimitGb (currently ${toString perWorkerBudgetGiB} GiB)
          — the largest number of concurrent maxGrantedRequestTokens-length
          requests the worker's memory budget can hold after the peak
          resident model's own weight footprint. The operator cap holds for
          this fallback; a per-model admission override may be higher when a
          bounded queue absorbs the additional waiters.
        '';
      };
    };
  };
}

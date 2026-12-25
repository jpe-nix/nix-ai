# Validated MLX model catalog — pure data (model entries), shipped with the
# module. Holds the models the role map (lib/role-map.nix) references; an entry
# with `cluster = true` is selectable as the cluster-mode model.
# programs.mlx.roleMap's assertion requires every role-map model to be an entry
# here. Per-model limits come from homelab-contracts; backend-specific args and
# KV geometry stay local.
let
  modelCatalog = import ./model-catalog.nix;
  # The role map binds `ocr` to the shared ggml-org/GLM-OCR-GGUF catalog entry;
  # this entry is the oMLX-served snapshot of that same upstream model.
  glmOcr = modelCatalog."ggml-org/GLM-OCR-GGUF";
  glmOcrProfile = glmOcr.profiles.mlx;
  mimo = modelCatalog."mlx-community/MiMo-V2.6-Distill-Qwen-9B-OptiQ-4bit";
  mimoProfile = mimo.profiles.mlx;
  mimoSwap = mimoProfile.swap;
  qwen35 = modelCatalog."mlx-community/Qwen3.5-9B-OptiQ-4bit";
  qwen35Profile = qwen35.profiles.mlx;
  qwen35Revision = "6c89d1ddddd739fc10b111b3b3a4bf1547431b2b";
  k2Revision = "c8698376a102bc5e7ad49089b21b62c096a2506c";
  k2Oq6eRevision = "2cca82ec88e24bd5fc264e4bcd29922182c8f62f";
  mimoMaxOutputTokens = mimoProfile.max_output_tokens;
  mimoConcurrency = mimoProfile.max_parallel_requests;
  # Prompt-cache slot count for the MiMo entry, below the fleet default of 16:
  # each cached prompt holds Metal buffers, so the count bounds that total.
  mimoPromptCacheSize = 8;
  mimoSwapFlags = {
    autoUnloadIdleSeconds = mimoSwap.auto_unload_idle_seconds;
    maxNumSeqs = mimoSwap.max_num_sequences;
    maxRequestTokens = mimoSwap.max_request_tokens;
    promptCacheSize = mimoPromptCacheSize;
  }
  // (
    if mimoSwap ? paged_cache_block_size then
      {
        pagedCacheBlockSize = mimoSwap.paged_cache_block_size;
      }
    else
      { }
  );
in
(import ./catalog-data-residents.nix { inherit modelCatalog; })
// {
  # The on-demand OCR model (role map: ocr). oMLX serves it beside the
  # default-role resident on every Mac. The limits mirror the shared catalog
  # entry for this model; the pin keeps the snapshot the serving path loads.
  glm-ocr = {
    model = glmOcr.name;
    backend = "omlx";
    revision = "24f15402e83baa0a80eeeaecf5480e172abc6f2e";
    weightGb = 2.3;
    args = [ ];
    contextWindowTokens = glmOcrProfile.context_window;
    maxOutputTokens = glmOcrProfile.max_output_tokens;
    concurrency = glmOcrProfile.max_parallel_requests;
    queueSize = glmOcrProfile.queue_size;
    concurrencyLimit = glmOcrProfile.max_parallel_requests + glmOcrProfile.queue_size;
    fixedTimeoutSeconds = 90;
    classes = {
      swap.flags = { };
    };
  };

  # The workstation small/fast resident (fast, cheap, small, judge, recorder).
  qwen35-9b = {
    model = qwen35.name;
    revision = qwen35Revision;
    # Conservative bound from the 8.22 GB repository total (shards total about 7.1 GB).
    weightGb = 8.3;
    kv = {
      kvLayers = 8;
      kvHeads = 4;
      headDim = 256;
      kvDtypeBytes = 2;
    };
    contextWindowTokens = qwen35Profile.context_window;
    maxOutputTokens = qwen35Profile.max_output_tokens;
    concurrency = qwen35Profile.max_parallel_requests;
    queueSize = qwen35Profile.queue_size;
    concurrencyLimit = qwen35Profile.max_parallel_requests + qwen35Profile.queue_size;
    prefillTokensPerSecond = qwen35Profile.prefill_tokens_per_second;
    decodeTokensPerSecond = qwen35Profile.decode_tokens_per_second;
    servicePort = 11409;
    args = [
      "--chat-template-args"
      (builtins.toJSON {
        enable_thinking = true;
      })
    ];
    classes.resident = {
      cacheProvisioning.concurrency = qwen35Profile.max_parallel_requests;
      flags.maxTokens = qwen35Profile.max_output_tokens;
    };
  };

  # The server-class small/fast role model (role map: fast, cheap, small, judge, recorder).
  # A Qwen3.5-9B distill with the qwen3_5_text HYBRID geometry (8
  # full-attention layers carry KV, 32 KiB/token). Served thinking-on.
  # Four-way batching follows the model profile's 40,960-token request window.
  mimo-9b = {
    model = "mlx-community/MiMo-V2.6-Distill-Qwen-9B-OptiQ-4bit";
    weightGb = 7.1;
    kv = {
      kvLayers = 8;
      kvHeads = 4;
      headDim = 256;
      kvDtypeBytes = 2;
    };
    contextWindowTokens = mimoProfile.context_window;
    maxOutputTokens = mimoMaxOutputTokens;
    concurrency = mimoConcurrency;
    queueSize = mimoProfile.queue_size;
    # Admission: worker concurrency plus the bounded queue.
    concurrencyLimit = mimoConcurrency + mimoProfile.queue_size;
    prefillTokensPerSecond = mimoProfile.prefill_tokens_per_second;
    decodeTokensPerSecond = mimoProfile.decode_tokens_per_second;
    servicePort = 11409;
    args = [
      "--chat-template-args"
      (builtins.toJSON {
        enable_thinking = true;
      })
    ];
    classes = {
      resident = {
        cacheProvisioning.concurrency = mimoConcurrency;
        flags = {
          maxTokens = mimoMaxOutputTokens;
          promptCacheSize = mimoPromptCacheSize;
        };
      };
      swap = {
        cacheProvisioning.pinned = {
          mb = mimoSwap.cache_memory_mb;
          reason = "same pinned value as the prior 9B swap entries; unvalidated formula, #1641 buffer-leak history";
          tracking = "vikunja#106";
        };
        flags = mimoSwapFlags;
      };
    };
  };

  # Side-by-side small-role trial. The immutable revision is compiled to a
  # local HF snapshot path by model-server-cmd.nix; the request model ID stays
  # stable for role routing and benchmark metadata.
  k2-horizon-7b = {
    model = "mlx-community/K2-Horizon-7B-4bit";
    revision = k2Revision;
    weightGb = 7.3;
    contextWindowTokens = 65536;
    maxOutputTokens = 32768;
    concurrency = 4;
    concurrencyLimit = 4;
    args = [
      "--trust-remote-code"
      "--chat-template-args"
      (builtins.toJSON {
        reasoning_effort = "high";
      })
    ];
    classes.swap.flags.maxTokens = 32768;
  };

  # Higher-quality fallback, activated only if the pinned 4-bit trial misses
  # the quality gate. Keep a separate role so both routes remain comparable.
  k2-horizon-7b-oq6e = {
    model = "mlx-community/K2-Horizon-7B-oQ6e";
    revision = k2Oq6eRevision;
    weightGb = 7.54;
    contextWindowTokens = 65536;
    maxOutputTokens = 32768;
    concurrency = 4;
    concurrencyLimit = 4;
    args = [
      "--trust-remote-code"
      "--chat-template-args"
      (builtins.toJSON {
        reasoning_effort = "high";
      })
    ];
    classes.swap.flags.maxTokens = 32768;
  };
}

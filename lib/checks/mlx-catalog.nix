# Catalog compile regression tests (programs.mlx.catalog -> per-model surfaces)
{ pkgs, hmConfigCatalog }:
let
  helpers = import ./helpers.nix { inherit pkgs; };
  c = hmConfigCatalog.config.programs.mlx;
  qwen4 = "mlx-community/Qwen4-35B-A3B-oQ6e-mtp";
  qwen4ApiName = "mlx-community--Qwen4-35B-A3B-oQ6e-mtp";
  mimo = "mlx-community/MiMo-V2.6-Distill-Qwen-9B-OptiQ-4bit";
  mimoApiName = "mlx-community--MiMo-V2.6-Distill-Qwen-9B-OptiQ-4bit";
  ocr = "mlx-community/GLM-OCR-bf16";
  ocrApiName = "mlx-community--GLM-OCR-bf16";
  modelCatalog = import ../../modules/mlx/model-catalog.nix;
  localCatalog = import ../../modules/mlx/catalog-data.nix;
  qwen4Entry = localCatalog.qwen4-35b-a3b-mlx;
  qwen4Profile = modelCatalog.${qwen4}.profiles.mlx;
  mimoModel = modelCatalog.${mimo};
  mimoProfile = mimoModel.profiles.mlx;
  mimoSwap = mimoProfile.swap;
  cappedContextWindow = tokens: pkgs.lib.min 200000 tokens;
  commandBuilder = import ../../modules/mlx/model-server-cmd.nix {
    inherit (pkgs) lib;
    cfg = c;
    mlxModelServerPkg = pkgs.writeShellScriptBin "mlx-model-server" "";
    mlxModelServerPkgs.omlx = pkgs.writeShellScriptBin "stub-omlx-server" "";
  };
  qwen4Cmd = commandBuilder.mkModelCmd qwen4;
  mimoCmd = commandBuilder.mkModelCmd mimo;
  uncataloguedCmd = commandBuilder.mkModelCmd "mlx-community/test-model";
  conc = modelId: toString (commandBuilder.effectiveConcurrency modelId);
  nullDefaultsCmd =
    (import ../../modules/mlx/model-server-cmd.nix {
      inherit (pkgs) lib;
      cfg = c // {
        maxTokens = null;
        cacheMemoryMb = null;
      };
      mlxModelServerPkg = pkgs.writeShellScriptBin "mlx-model-server" "";
    }).mkModelCmd
      "mlx-community/null-default-test";
  k2 = localCatalog.k2-horizon-7b;
  k2Oq6e = localCatalog.k2-horizon-7b-oq6e;
  pinnedCommand =
    entry:
    (import ../../modules/mlx/model-server-cmd.nix {
      inherit (pkgs) lib;
      cfg = c // {
        huggingFaceHome = "/hf";
        modelRevisions.${entry.model} = entry.revision;
      };
      mlxModelServerPkg = pkgs.writeShellScriptBin "mlx-model-server" "";
    }).mkModelCmd
      entry.model;
  qwen35 = localCatalog.qwen35-9b;
  settings = c.omlxModelSettings;
  hmConfigWithDefault = hmConfigCatalog.extendModules {
    modules = [
      {
        programs.mlx.catalog = {
          qwen4-35b-a3b-mlx.roles = pkgs.lib.mkForce [
            "default"
            "judge"
          ];
          glm-ocr.roles = [ "ocr" ];
        };
      }
    ];
  };
  cDefault = hmConfigWithDefault.config.programs.mlx;
  cDefaultNotOmlx =
    (hmConfigWithDefault.extendModules {
      modules = [ { programs.mlx.modelBackends.${qwen4} = "mlx-lm"; } ];
    }).config.programs.mlx;
  litellmCfg = hmConfigWithDefault.config.programs.litellmLocal.renderedConfig;
  ocrRoute = pkgs.lib.findFirst (r: r.model_name == "glm-ocr-resident") null litellmCfg.model_list;
  ocrGroup = pkgs.lib.findFirst (
    g: g.group_name == "ocr"
  ) null litellmCfg.router_settings.routing_groups;
  # The same command with the per-model guard stripped from the overrides:
  # what a catalog entry without memoryGuardGb compiles to.
  qwen4CmdWithoutGuard =
    (import ../../modules/mlx/model-server-cmd.nix {
      inherit (pkgs) lib;
      cfg = c // {
        modelFlagOverrides = c.modelFlagOverrides // {
          ${qwen4} = builtins.removeAttrs c.modelFlagOverrides.${qwen4} [ "memoryGuardGb" ];
        };
      };
      mlxModelServerPkg = pkgs.writeShellScriptBin "mlx-model-server" "";
      mlxModelServerPkgs.omlx = pkgs.writeShellScriptBin "stub-omlx-server" "";
    }).mkModelCmd
      qwen4;
in
{
  mlx-catalog =
    assert
      qwen4Entry.backend == "omlx"
      && c.modelBackends.${qwen4} == "omlx"
      && c.modelTrustRemoteCode.${qwen4}
      || throw "catalog: Qwen4 must select oMLX and enable trust_remote_code";
    assert
      qwen4Entry.contextWindowTokens == qwen4Profile.context_window
      && c.modelContextWindows.${qwen4} == cappedContextWindow qwen4Profile.context_window
      && qwen4Entry.maxOutputTokens == modelCatalog.${qwen4}.max_output_tokens
      || throw "catalog: Qwen4 serving limits must come from the shared model profile";
    assert
      c.modelConcurrencyLimits.${qwen4} == 4
      && c.modelAdmissionLimits.${qwen4} == 4 + qwen4Profile.queue_size
      || throw "catalog: Qwen4 worker concurrency and bounded proxy admission must match the catalog entry";
    assert
      settings.version == 3
      && settings.models.${qwen4ApiName}.trust_remote_code
      && !(settings.models.${qwen4ApiName} ? ttl_seconds)
      && settings.models.${ocrApiName}.ttl_seconds == 600
      && settings.models.${mimoApiName}.ttl_seconds == mimoSwap.auto_unload_idle_seconds
      &&
        builtins.sort builtins.lessThan (builtins.attrNames settings.models) == [
          ocrApiName
          mimoApiName
          qwen4ApiName
        ]
      || throw "catalog: oMLX model_settings.json must include trust_remote_code for Qwen4 (without ttl_seconds) and ttl_seconds for on-demand models";
    assert
      settings.models.${qwen4ApiName}.chat_template_kwargs == {
        reasoning_effort = "xhigh";
      }
      && !(settings.models.${mimoApiName} ? chat_template_kwargs)
      || throw "catalog: Qwen4's chatTemplateKwargs, and no other model's, must reach oMLX's model_settings.json";
    assert
      (settings.models.${qwen4ApiName}.is_default or false) == (c.defaultModel == qwen4)
      || throw "catalog: only an oMLX-served default-role model is oMLX's is_default model";
    assert
      c.omlxMemoryGuardGb == c.clusterMode.standaloneWiredLimitMb / 1024 - 4 && c.omlxMemoryGuardGb == 60
      || throw "catalog: the oMLX memory guard must sit 4 GiB under the host wired cap";
    assert
      c.modelFlagOverrides.${qwen4}.memoryGuardGb == 36
      && builtins.match ".*--memory-guard-gb 36.*" qwen4Cmd != null
      || throw "catalog: a per-model memoryGuardGb must reach that model's oMLX server command: ${qwen4Cmd}";
    assert
      builtins.match ".*--memory-guard-gb.*" qwen4CmdWithoutGuard == null
      && builtins.match ".*--memory-guard-gb.*" mimoCmd == null
      || throw "catalog: entries without memoryGuardGb must keep the exact previous command";
    assert
      builtins.match ".*stub-omlx-server.*--port 11434.*--host 127.0.0.1.*--max-concurrent-requests 4.*" qwen4Cmd
      != null
      && builtins.match ".*--model .*" qwen4Cmd == null
      && builtins.match ".*--decode-concurrency.*" qwen4Cmd == null
      && builtins.match ".*--prompt-cache-bytes.*" qwen4Cmd == null
      || throw "catalog: Qwen4 oMLX command must use its server concurrency without mlx-lm flags: ${qwen4Cmd}";
    assert
      c.staticResidentContracts.${qwen4}.serverModelName == qwen4ApiName
      && hmConfigCatalog.config.services.aiStack.roleOverrides.judge == qwen4
      || throw "catalog: the Qwen4 contract id must resolve to its oMLX API name and assigned role";
    assert
      c.modelFlagOverrides.${mimo}.cacheMemoryMb == 8192
      && builtins.match ".*--prompt-cache-bytes 8589934592.*" mimoCmd != null
      || throw "catalog: a direct host cache override must win for an mlx-lm catalog entry";
    assert
      c.modelFlagOverrides.${mimo}.promptCacheSize == 8
      && builtins.match ".*--prompt-cache-size 8.*" mimoCmd != null
      && c.modelContextWindows.${mimo} == cappedContextWindow mimoProfile.context_window
      || throw "catalog: MiMo swap flags and context must match the shared model profile";
    assert
      c.modelConcurrencyLimits.${mimo} == mimoProfile.max_parallel_requests
      && c.modelAdmissionLimits.${mimo} == c.modelConcurrencyLimits.${mimo} + mimoProfile.queue_size
      && mimoProfile.max_parallel_requests != mimoModel.max_parallel_requests
      && c.modelFlagOverrides.${mimo}.maxNumSeqs == mimoSwap.max_num_sequences
      && c.modelFlagOverrides.${mimo}.maxRequestTokens == mimoSwap.max_request_tokens
      && c.modelFlagOverrides.${mimo}.autoUnloadIdleSeconds == mimoSwap.auto_unload_idle_seconds
      || throw "catalog: MiMo backend and swap projections disagree with the shared model profile";
    assert
      c.modelBackends.${ocr} == "omlx"
      && !(c.staticResidentContracts ? ${ocr})
      && cDefault.staticResidentContracts.${ocr}.onDemand
      &&
        cDefault.staticResidentContracts.${ocr}.servicePort
        == cDefault.staticResidentContracts.${qwen4}.servicePort
      && !(hmConfigWithDefault.config.launchd.agents ? "mlx-static-resident-glm-ocr")
      && !(hmConfigWithDefault.config.launchd.agents ? "mlx-static-resident-mimo-9b")
      && cDefault.omlxModelSettings.models.${qwen4ApiName}.is_default
      && !(cDefault.omlxModelSettings.models.${qwen4ApiName} ? ttl_seconds)
      && ocrRoute != null
      && ocrRoute.litellm_params.model == "custom_openai/${ocrApiName}"
      &&
        ocrRoute.litellm_params.api_base
        == "http://127.0.0.1:${toString cDefault.staticResidentContracts.${qwen4}.servicePort}/v1"
      && ocrRoute.litellm_params.max_parallel_requests == 2
      && ocrRoute.litellm_params.timeout == 90
      && ocrGroup != null
      &&
        ocrGroup.models == [
          "glm-ocr-resident"
          "ocr-homelab"
        ]
      || throw "catalog: on-demand GLM-OCR must get a contract only when default exists, share its port with no launchd agent, and route ocr through LiteLLM";
    assert
      !(cDefault.staticResidentContracts ? ${mimo}) && !(cDefaultNotOmlx.staticResidentContracts ? ${ocr})
      || throw "catalog: an on-demand contract needs an oMLX model and an oMLX default server";
    assert
      !(hmConfigCatalog.config.home.activation ? mlxSwapModelPrefetch)
      && pkgs.lib.hasInfix "hf download ${ocr} --revision ${localCatalog.glm-ocr.revision} " hmConfigWithDefault.config.home.activation.mlxSwapModelPrefetch.data
      || throw "catalog: activation must download the pinned snapshot only where the model has an on-demand contract";
    assert
      builtins.match ".*--log-level INFO.*" uncataloguedCmd != null
      && builtins.match ".*--max-tokens 8192.*" uncataloguedCmd != null
      &&
        builtins.match ".*--decode-concurrency ${conc "mlx-community/test-model"}.*" uncataloguedCmd != null
      &&
        builtins.match ".*--prompt-concurrency ${conc "mlx-community/test-model"}.*" uncataloguedCmd != null
      && builtins.match ".*--prompt-cache-size 16.*" uncataloguedCmd != null
      && builtins.match ".*--prompt-cache-bytes 8589934592.*" uncataloguedCmd != null
      || throw "catalog: non-catalog official workers must inherit bounded mlx-lm defaults: ${uncataloguedCmd}";
    assert
      builtins.match ".*--max-tokens 8192.*" nullDefaultsCmd != null
      && builtins.match ".*--prompt-cache-bytes 8589934592.*" nullDefaultsCmd != null
      || throw "catalog: nullable legacy settings must retain bounded mlx-lm defaults: ${nullDefaultsCmd}";
    assert
      builtins.match ".*--model /hf/hub/models--mlx-community--K2-Horizon-7B-4bit/snapshots/${k2.revision}.*" (
        pinnedCommand k2
      ) != null
      && builtins.match "[0-9a-f]{40}" k2.revision != null
      || throw "catalog: the K2 trial command must use its exact cached snapshot revision";
    assert
      builtins.match ".*--model /hf/hub/models--mlx-community--K2-Horizon-7B-oQ6e/snapshots/${k2Oq6e.revision}.*" (
        pinnedCommand k2Oq6e
      ) != null
      && builtins.match "[0-9a-f]{40}" k2Oq6e.revision != null
      || throw "catalog: the K2 oQ6e fallback command must use its exact cached snapshot revision";
    assert
      builtins.match ".*--model /hf/hub/models--mlx-community--Qwen3.5-9B-OptiQ-4bit/snapshots/${qwen35.revision}.*" (
        pinnedCommand qwen35
      ) != null
      && builtins.match "[0-9a-f]{40}" qwen35.revision != null
      || throw "catalog: the Qwen3.5 baseline command must use its exact cached snapshot revision";
    helpers.mkMarker "check-mlx-catalog" "MLX catalog: oMLX, per-model memory guard, model settings, role names, cache and revision projections verified";
}

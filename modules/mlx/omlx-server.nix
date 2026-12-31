{
  pkgs,
  omlxInstallSpec,
  omlxPythonVersion,
  basePath,
  cacheDir,
  modelDir,
  modelTrustRemoteCode ? { },
  modelChatTemplateKwargs ? { },
  modelTtls ? { },
  defaultModel ? null,
  memoryGuardGb ? null,
}:
let
  apiName =
    modelId:
    import ../../lib/model-server-name.nix {
      inherit (pkgs) lib;
      backend = "omlx";
      inherit modelId;
    };
  trustedModels = pkgs.lib.mapAttrs' (
    modelId: _: pkgs.lib.nameValuePair (apiName modelId) { trust_remote_code = true; }
  ) (pkgs.lib.filterAttrs (_: trustRemoteCode: trustRemoteCode) modelTrustRemoteCode);
  templateModels = pkgs.lib.mapAttrs' (
    modelId: kwargs: pkgs.lib.nameValuePair (apiName modelId) { chat_template_kwargs = kwargs; }
  ) modelChatTemplateKwargs;
  onDemandTtls = pkgs.lib.filterAttrs (
    modelId: ttl: modelId != defaultModel && ttl != null
  ) modelTtls;
  ttlModels = pkgs.lib.mapAttrs' (
    modelId: ttl: pkgs.lib.nameValuePair (apiName modelId) { ttl_seconds = ttl; }
  ) onDemandTtls;
  allModelApiNames = pkgs.lib.unique (
    builtins.attrNames trustedModels
    ++ builtins.attrNames templateModels
    ++ builtins.attrNames ttlModels
    ++ pkgs.lib.optional (defaultModel != null) (apiName defaultModel)
  );
  # Without is_default, oMLX answers requests that name no model with the
  # alphabetically first model in the HF cache.
  modelSettings = {
    version = 3;
    models = pkgs.lib.listToAttrs (
      map (
        name:
        pkgs.lib.nameValuePair name (
          (trustedModels.${name} or { })
          // (templateModels.${name} or { })
          // (ttlModels.${name} or { })
          // pkgs.lib.optionalAttrs (defaultModel != null && name == apiName defaultModel) {
            is_default = true;
          }
        )
      ) allModelApiNames
    );
  };
  modelSettingsFile = pkgs.writeText "omlx-model-settings.json" (builtins.toJSON modelSettings);
in
{
  omlxModelSettings = modelSettings;
  inherit memoryGuardGb;
  pkg = pkgs.writeShellScriptBin "omlx-model-server" ''
    settings_file=${modelSettingsFile}
    ${pkgs.coreutils}/bin/mkdir -p ${pkgs.lib.escapeShellArg basePath}
    ${pkgs.coreutils}/bin/install -m 0644 "$settings_file" ${pkgs.lib.escapeShellArg "${basePath}/model_settings.json"}
    export UV_CACHE_DIR="$HOME/${(import ../../lib/uv-caches.nix).omlx}"
    exec ${pkgs.uv}/bin/uvx \
      --python ${omlxPythonVersion} \
      --exclude-newer-package 'transformers=1 day' \
      --from "${omlxInstallSpec}" \
      --with xgrammar \
      --with tiktoken \
      omlx serve \
      --base-path "${basePath}" \
      --model-dir "${modelDir}" \
      --hf-cache \
      --headless \
      --paged-ssd-cache-dir "${cacheDir}" \
      --paged-ssd-cache-max-size 40GB \
      ${pkgs.lib.optionalString (memoryGuardGb != null) "--memory-guard-gb ${toString memoryGuardGb}"} \
      "$@"
  '';
}

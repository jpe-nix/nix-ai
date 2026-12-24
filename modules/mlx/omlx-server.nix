{
  pkgs,
  omlxInstallSpec,
  omlxPythonVersion,
  basePath,
  cacheDir,
  modelDir,
  modelTrustRemoteCode ? { },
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
  # Without is_default, oMLX answers requests that name no model with the
  # alphabetically first model in the HF cache.
  modelSettings = {
    version = 3;
    models =
      trustedModels
      // pkgs.lib.optionalAttrs (defaultModel != null) {
        ${apiName defaultModel} = (trustedModels.${apiName defaultModel} or { }) // {
          is_default = true;
        };
      };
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
      --paged-ssd-cache-max-size 50GB \
      ${pkgs.lib.optionalString (memoryGuardGb != null) "--memory-guard-gb ${toString memoryGuardGb}"} \
      "$@"
  '';

  launchScriptBasename = "omlx-model-server";
}

{
  pkgs,
  omlxInstallSpec,
  omlxPythonVersion,
  basePath,
  cacheDir,
  modelDir,
  modelTrustRemoteCode ? { },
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
  # On-demand models ride this server beside the resident and unload after
  # their idle TTL; the resident itself keeps no TTL.
  onDemandTtls = pkgs.lib.removeAttrs modelTtls (
    pkgs.lib.optionals (defaultModel != null) [ defaultModel ]
  );
  # Expose the on-demand TTLs so the download module can match the server
  # exactly: a non-omlx default model keeps the default resident in modelTtls.
  onDemandSettings = pkgs.lib.mapAttrs' (
    modelId: ttl:
    let
      name = apiName modelId;
    in
    pkgs.lib.nameValuePair name ((trustedModels.${name} or { }) // { ttl_seconds = ttl; })
  ) onDemandTtls;
  # Without is_default, oMLX answers requests that name no model with the
  # alphabetically first model in the HF cache.
  modelSettings = {
    version = 3;
    models =
      trustedModels
      // onDemandSettings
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
  # The exact set of TTLs written as ttl_seconds (resident default excluded).
  # on-demand-download.nix uses this to decide which models to cache.
  omlxOnDemandTtls = onDemandTtls;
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
}

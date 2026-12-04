{
  pkgs,
  omlxInstallSpec,
  omlxPythonVersion,
  basePath,
  modelDir,
}:
{
  pkg = pkgs.writeShellScriptBin "omlx-model-server" ''
    ${pkgs.coreutils}/bin/mkdir -p ${pkgs.lib.escapeShellArg basePath}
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
      --no-cache \
      "$@"
  '';

  launchScriptBasename = "omlx-model-server";
}

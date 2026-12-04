{
  pkgs,
  omlxInstallSpec,
  uvPythonVersion,
  basePath,
  modelDir,
}:
{
  pkg = pkgs.writeShellScriptBin "omlx-model-server" ''
    exec ${pkgs.uv}/bin/uvx \
      --python ${uvPythonVersion} \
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

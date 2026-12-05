# mlx-audio speech and transcription serving path, mirroring ./mlx-vlm-server.nix.
# mlx_audio.server has no --model flag, so callers pass only --host and --port.
{
  pkgs,
  mlxAudioInstallSpec,
  uvPythonVersion,
}:
let
  name = "mlx-audio-server";
in
{
  # mlx_audio runs ffmpeg to decode compressed uploads such as WebM/Opus.
  pkg = pkgs.writeShellScriptBin name ''
    export PATH="${pkgs.lib.getBin pkgs.ffmpeg}/bin:$PATH"
    exec ${pkgs.uv}/bin/uvx --python ${uvPythonVersion} --from "${mlxAudioInstallSpec}" python -m mlx_audio.server "$@"
  '';

  launchScriptBasename = name;
}

# mlx-audio speech and transcription serving path.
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
  # The package cutoff matches the age mlx-server/uv.lock requires, so the locked
  # release resolves under a longer user-level uv cutoff.
  pkg = pkgs.writeShellScriptBin name ''
    export PATH="${pkgs.lib.getBin pkgs.ffmpeg}/bin:$PATH"
    export UV_CACHE_DIR="$HOME/${(import ../../lib/uv-caches.nix).mlx-audio}"
    exec ${pkgs.uv}/bin/uvx --python ${uvPythonVersion} --exclude-newer-package 'mlx-audio=3 days' --from "${mlxAudioInstallSpec}" python -m mlx_audio.server "$@"
  '';
}

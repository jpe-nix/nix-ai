# oMLX wheel install spec and wrapper flags.
{ pkgs }:
let
  inherit (import ../versions.nix)
    omlxInstallSpec
    omlxPythonVersion
    omlxVersion
    omlxWheelSha256
    ;
  omlxServer = import ../../modules/mlx/omlx-server.nix {
    inherit pkgs;
    inherit omlxInstallSpec omlxPythonVersion;
    basePath = "/home/test-user/.config/mlx/omlx";
    cacheDir = "/home/test-user/Library/Caches/omlx";
    modelDir = "/Volumes/HuggingFace/hub";
  };
in
{
  mlx-omlx-install-spec =
    assert
      pkgs.lib.hasInfix "omlx-${omlxVersion}-cp313-cp313-macosx_15_0_universal2.whl" omlxInstallSpec
      && pkgs.lib.hasInfix "#sha256=${omlxWheelSha256}" omlxInstallSpec
      && builtins.match ".*#sha256=[a-f0-9]{64}$" omlxInstallSpec != null
      || throw "oMLX install spec must pin the ${omlxVersion} universal2 wheel and end with #sha256= followed by 64 lowercase hex characters";
    pkgs.runCommand "check-mlx-omlx-wrapper" { } ''
      wrapper=${omlxServer.pkg}/bin/omlx-model-server
      grep -F -- "--exclude-newer-package 'transformers=1 day'" "$wrapper"
      grep -F -- "--from \"${omlxInstallSpec}\"" "$wrapper"
      grep -F -- "--with xgrammar" "$wrapper"
      grep -F -- "--with tiktoken" "$wrapper"
      grep -F -- "--base-path \"/home/test-user/.config/mlx/omlx\"" "$wrapper"
      grep -F -- "--model-dir \"/Volumes/HuggingFace/hub\"" "$wrapper"
      grep -F -- "--hf-cache" "$wrapper"
      grep -F -- "--headless" "$wrapper"
      grep -F -- "--paged-ssd-cache-dir \"/home/test-user/Library/Caches/omlx\"" "$wrapper"
      grep -F -- "--paged-ssd-cache-max-size 50GB" "$wrapper"
      if grep -F -- "--model " "$wrapper"; then
        echo "oMLX wrapper must not pass a single-model CLI flag" >&2
        exit 1
      fi
      touch "$out"
    '';
}

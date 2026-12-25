# OCR backend and native mlx-vlm MTP command contracts.
{
  pkgs,
  src,
  hmConfigCatalog,
}:
let
  c = hmConfigCatalog.config.programs.mlx;
  inherit (import ../versions.nix)
    mlxVlmInstallSpec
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
  ocr = "mlx-community/test-vlm-ocr";
  ocrAdmission = 1;
  ocrCfg = c // {
    modelBackends = c.modelBackends // {
      ${ocr} = "mlx-vlm";
    };
    modelConcurrencyLimits = c.modelConcurrencyLimits // {
      ${ocr} = ocrAdmission;
    };
    modelAdmissionLimits = c.modelAdmissionLimits // {
      ${ocr} = ocrAdmission;
    };
  };
  ocrBuilder = import ../../modules/mlx/model-server-cmd.nix {
    inherit (pkgs) lib;
    cfg = ocrCfg;
    mlxModelServerPkg = pkgs.writeShellScriptBin "mlx-model-server" "";
    mlxModelServerPkgs = {
      mlx-vlm = pkgs.writeShellScriptBin "stub-mlx-vlm-server" "";
    };
  };
  ocrCmd = ocrBuilder.mkModelCmd ocr;
  mtpTarget = "mlx-community/test-mtp-target";
  mtpDrafter = "mlx-community/test-mtp-drafter";
  mtpCfg = c // {
    modelBackends = c.modelBackends // {
      ${mtpTarget} = "mlx-vlm-native";
    };
    modelConcurrencyLimits = c.modelConcurrencyLimits // {
      ${mtpTarget} = 1;
    };
    modelMtpProfiles = c.modelMtpProfiles // {
      ${mtpTarget} = {
        enable = true;
        drafterModel = mtpDrafter;
        maxKvTokens = 131072;
        maxNumSeqs = 1;
        tokenQueueTimeoutSeconds = 1800;
        draftBlockSize = 4;
        draftKind = "mtp";
      };
    };
  };
  commandBuilder = import ../../modules/mlx/model-server-cmd.nix {
    inherit (pkgs) lib;
    cfg = mtpCfg;
    mlxModelServerPkg = pkgs.writeShellScriptBin "mlx-model-server" "";
    mlxModelServerPkgs = {
      mlx-vlm-native = pkgs.writeShellScriptBin "stub-mlx-vlm-native-server" "";
    };
  };
  command = commandBuilder.mkModelCmd mtpTarget;
  autoDraftCommand =
    (import ../../modules/mlx/model-server-cmd.nix {
      inherit (pkgs) lib;
      cfg = mtpCfg // {
        modelMtpProfiles = mtpCfg.modelMtpProfiles // {
          ${mtpTarget} = mtpCfg.modelMtpProfiles.${mtpTarget} // {
            draftKind = null;
          };
        };
      };
      mlxModelServerPkg = pkgs.writeShellScriptBin "mlx-model-server" "";
      mlxModelServerPkgs = {
        mlx-vlm-native = pkgs.writeShellScriptBin "stub-mlx-vlm-native-server" "";
      };
    }).mkModelCmd
      mtpTarget;
  env =
    (import ../../modules/mlx/worker-env.nix {
      inherit (pkgs) lib;
      cfg = mtpCfg;
    }).workerEnv
      mtpTarget;
in
{
  mlx-catalog-vlm =
    assert
      builtins.match ".*stub-mlx-vlm-server --model ${ocr} .*" ocrCmd != null
      && builtins.match ".*--trust-remote-code.*" ocrCmd != null
      && builtins.match ".*--decode-concurrency.*" ocrCmd == null
      && builtins.match ".*--prompt-cache-bytes.*" ocrCmd == null
      || throw "catalog: OCR must compile onto the VLM adapter without mlx-lm-only flags: ${ocrCmd}";
    assert
      ocrCfg.modelBackends.${ocr} == "mlx-vlm"
      && c.modelServerBackend == "mlx-lm"
      && ocrCfg.modelAdmissionLimits.${ocr} == ocrAdmission
      && ocrCfg.modelConcurrencyLimits.${ocr} == ocrAdmission
      || throw "catalog: OCR must retain its serialized worker and admission limits while overriding its backend";
    pkgs.runCommand "check-mlx-catalog-vlm" { } "touch $out";

  mlx-vlm-install-spec =
    assert
      builtins.match "mlx-vlm==[0-9]+\\.[0-9]+\\.[0-9]+" mlxVlmInstallSpec != null
      || throw "mlx-vlm install spec must pin an exact release: ${mlxVlmInstallSpec}";
    pkgs.runCommand "check-mlx-vlm-install-spec" { } "touch $out";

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

  mlx-vlm-adapter = pkgs.runCommand "check-mlx-vlm-adapter" { } ''
    ${pkgs.python3}/bin/python3 ${src}/tests/test-mlx-vlm-adapter.py && touch $out
  '';

  # Reachability is also covered through the module system by mlx-mtp-reachable.
  mlx-mtp-native-contract =
    assert
      builtins.match ".*stub-mlx-vlm-native-server --model ${mtpTarget} .*" command != null
      && builtins.match ".*--max-kv-size 131072.*" command != null
      && builtins.match ".*--draft-model ${mtpDrafter}.*" command != null
      && builtins.match ".*--draft-kind mtp.*" command != null
      && builtins.match ".*--draft-block-size 4.*" command != null
      && builtins.match ".*--max-num-seqs 1.*" command != null
      && env.MLX_VLM_TOKEN_QUEUE_TIMEOUT == "1800"
      || throw "catalog: enabled native MTP must emit its target, drafter, 128k window, batch width, and long-context queue timeout";
    pkgs.runCommand "check-mlx-mtp-native-contract" { } "touch $out";

  mlx-mtp-auto-draft-kind =
    assert
      builtins.match ".*--draft-model ${mtpDrafter}.*" autoDraftCommand != null
      && builtins.match ".*--draft-kind.*" autoDraftCommand == null
      || throw "catalog: a null draftKind must keep --draft-model and omit --draft-kind so the server detects the family: ${autoDraftCommand}";
    pkgs.runCommand "check-mlx-mtp-auto-draft-kind" { } "touch $out";
}

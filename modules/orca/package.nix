{
  lib,
  stdenvNoCC,
  fetchurl,
  undmg,
}:

stdenvNoCC.mkDerivation rec {
  pname = "orca";
  # renovate: datasource=github-releases depName=stablyai/orca
  version = "1.4.287";

  src = fetchurl {
    url = "https://github.com/stablyai/orca/releases/download/v${version}/orca-macos-arm64.dmg";
    hash = "sha256-koOS0aGzDka/EW0kDuT6HgMSmIx7Nlf6O9q9yKd/zKo=";
  };

  nativeBuildInputs = [ undmg ];
  sourceRoot = ".";
  # Fixup's patchShebangs rewrites scripts inside the signed bundle and breaks its code signature.
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/Applications"
    cp -R Orca.app "$out/Applications/"
    # The bundled launcher resolves symlinks back to its .app, so linking it is enough to put `orca` on PATH.
    mkdir -p "$out/bin"
    ln -s "$out/Applications/Orca.app/Contents/Resources/bin/orca" "$out/bin/orca"
    runHook postInstall
  '';

  meta = {
    description = "Orca desktop application";
    mainProgram = "orca";
    homepage = "https://github.com/stablyai/orca";
    license = lib.licenses.mit;
    platforms = [ "aarch64-darwin" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}

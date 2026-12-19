# acpx — Agent Client Protocol command-line client.
#
# Upstream ships a pnpm lockfile and builds the CLI into dist/cli.js. Keep the
# dependency closure in the Nix store and invoke the installed CLI with Node.
{
  lib,
  stdenv,
  fetchFromGitHub,
  fetchPnpmDeps,
  pnpmConfigHook,
  pnpm_12,
  nodejs_24,
  makeWrapper,
  version,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "acpx";
  inherit version;

  src = fetchFromGitHub {
    owner = "openclaw";
    repo = "acpx";
    tag = "v${finalAttrs.version}";
    hash = "sha256-b2HrJMaYaWqtDh6sRbW0caRMXQClf3pCNpYQAQFBcOE=";
  };

  pnpmDeps = fetchPnpmDeps {
    inherit (finalAttrs) pname version src;
    pnpm = pnpm_12;
    fetcherVersion = 4;
    hash = "sha256-tRy6x0LCO9ACBsl2jWXW4qyh0GH/DreJMX9tL5fKElo=";
  };

  nativeBuildInputs = [
    nodejs_24
    pnpm_12
    pnpmConfigHook
    makeWrapper
  ];

  buildPhase = ''
    runHook preBuild
    pnpm run build
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/lib/acpx" "$out/bin"
    cp -R dist node_modules package.json "$out/lib/acpx/"
    makeWrapper ${lib.getExe nodejs_24} "$out/bin/acpx" \
      --add-flags "$out/lib/acpx/dist/cli.js"
    runHook postInstall
  '';

  meta = {
    description = "Agent Client Protocol command-line client";
    homepage = "https://github.com/openclaw/acpx";
    license = lib.licenses.mit;
    mainProgram = "acpx";
    platforms = lib.platforms.unix;
  };
})

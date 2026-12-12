# Node MCP servers built from pinned upstream source with pnpm.
{ pkgs }:
let
  inherit (pkgs)
    fetchFromGitHub
    fetchPnpmDeps
    lib
    makeWrapper
    nodejs_24
    pnpm_10
    pnpmConfigHook
    stdenv
    ;
in
{
  mcp-a2a = stdenv.mkDerivation (finalAttrs: {
    pname = "mcp-a2a";
    version = "0.1.0";

    src = fetchFromGitHub {
      owner = "mgcrea";
      repo = "mcp-a2a";
      rev = "46f6f190745369a2fbf7defef9c2f39524a3c423";
      hash = lib.fakeHash;
    };

    pnpmDeps = fetchPnpmDeps {
      inherit (finalAttrs) pname version src;
      pnpm = pnpm_10;
      fetcherVersion = 4;
      hash = lib.fakeHash;
    };

    nativeBuildInputs = [
      nodejs_24
      pnpm_10
      pnpmConfigHook
      makeWrapper
    ];

    env.GIT_COMMIT = "46f6f190745369a2fbf7defef9c2f39524a3c423";

    buildPhase = ''
      runHook preBuild
      pnpm run build
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      mkdir -p "$out/lib/mcp-a2a" "$out/bin"
      cp -R dist node_modules package.json "$out/lib/mcp-a2a/"
      makeWrapper ${lib.getExe nodejs_24} "$out/bin/a2a-mcp" \
        --add-flags "$out/lib/mcp-a2a/dist/cli.js"
      runHook postInstall
    '';

    meta = {
      description = "MCP server bridging local agents over the A2A protocol";
      homepage = "https://github.com/mgcrea/mcp-a2a";
      license = lib.licenses.mit;
      mainProgram = "a2a-mcp";
      platforms = lib.platforms.unix;
    };
  });
}

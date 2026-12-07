{ pkgs }:
pkgs.buildNpmPackage rec {
  pname = "mcp-remote";
  version = (import ../../lib/versions.nix).mcpRemote;
  src = pkgs.fetchurl {
    url = "https://registry.npmjs.org/mcp-remote/-/mcp-remote-${version}.tgz";
    hash = "sha256-Y8r8aICh2f3ioa2zyfPw8+Kg3vxAXvn59vj3a8FJVjk=";
  };
  postPatch = ''
    cp ${../../patches/mcp-remote-package-lock.json} package-lock.json
  '';
  npmDepsHash = "sha256-r0FpW3Y8pmLSQ2cY8eWiPmA2ceCUr3hw51maaaoZ8xY=";
  dontNpmBuild = true;
  npmInstallFlags = [ "--omit=dev" ];
  npmPackFlags = [ "--ignore-scripts" ];
  meta.mainProgram = "mcp-remote";
}

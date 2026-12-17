{ pkgs }:
pkgs.buildNpmPackage rec {
  pname = "mcp-remote";
  version = (import ../../lib/versions.nix).mcpRemote;
  src = pkgs.fetchurl {
    url = "https://registry.npmjs.org/mcp-remote/-/mcp-remote-${version}.tgz";
    hash = "sha256-1VMNtU6Naaxnz+FlhR6E+5urLLdbYgj6TnjD1B4e8CU=";
  };
  postPatch = ''
    cp ${../../patches/mcp-remote-package-lock.json} package-lock.json
  '';
  npmDepsHash = "sha256-074zEC+3P4H4SNPbzoOXs72DPeuvnFVWXXt9FcOtq7o=";
  dontNpmBuild = true;
  npmInstallFlags = [ "--omit=dev" ];
  npmPackFlags = [ "--ignore-scripts" ];
  meta.mainProgram = "mcp-remote";
}

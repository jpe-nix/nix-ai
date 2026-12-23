# Shared sandbox defaults for module rendering and regression checks.
{
  writableRoots =
    {
      lib,
      homeDirectory,
      isDarwin,
      gitDir,
    }:
    [
      "${homeDirectory}/.codex"
      gitDir
      "${homeDirectory}/.cache"
    ]
    ++ lib.optional isDarwin "${homeDirectory}/Library/Application Support/git-town";

  networkProxyDomains = [
    "api.github.com"
    "github.com"
    "pypi.org"
    "files.pythonhosted.org"
    "registry.npmjs.org"
    "raw.githubusercontent.com"
    "codeload.github.com"
    "objects.githubusercontent.com"
    "semgrep.dev"
    "galaxy.ansible.com"
    "ansible-galaxy-ng.s3.dualstack.us-east-1.amazonaws.com"
    "registry.opentofu.org"
    "registry.terraform.io"
    "releases.hashicorp.com"
    "release-assets.githubusercontent.com"
    "ghcr.io"
    "pkg-containers.githubusercontent.com"
    "cache.nixos.org"
    "uploads.github.com"
  ];

  # The Nix daemon socket lets sandboxed commands build with Nix.
  networkProxyUnixSockets = [ "/nix/var/nix/daemon-socket/socket" ];
}

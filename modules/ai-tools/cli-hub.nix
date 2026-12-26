{ pkgs, src }:
let
  inherit (pkgs) lib python3Packages;
in
python3Packages.buildPythonApplication {
  pname = "cli-anything-hub";
  version = "0.4.1";
  inherit src;

  pyproject = true;
  build-system = [ python3Packages.setuptools ];
  dependencies = with python3Packages; [
    click
    requests
  ];

  nativeCheckInputs = [ python3Packages.pytest ];
  # The ignored upstream suites depend on their source-checkout layout for
  # cache paths and local repository resolution. The remaining tests still run
  # under pytest, and lib/checks/cli-hub.nix covers the packaged CLI entry point
  # and CLI_HUB_NO_ANALYTICS=1 wrapper.
  pytestCheckPhase = ''
    pytest \
      --ignore=tests/test_cli_hub.py \
      --ignore=tests/test_matrix_skill_dist.py
  '';
  makeWrapperArgs = [
    "--set"
    "CLI_HUB_NO_ANALYTICS"
    "1"
  ];

  meta = {
    description = "Search the CLI-Anything hub";
    homepage = "https://github.com/HKUDS/CLI-Anything";
    license = lib.licenses.mit;
    mainProgram = "cli-hub";
  };
}

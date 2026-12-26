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
  # The matrix-skill distribution suite needs the repository-root matrix
  # content that this package source does not include. The CLI suite is kept:
  # its registry and installer HTTP calls are mocked, so it runs hermetically.
  pytestCheckPhase = ''
    pytest --ignore=tests/test_matrix_skill_dist.py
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

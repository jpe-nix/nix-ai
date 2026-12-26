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

  doCheck = false;
  makeWrapperArgs = [
    "--set"
    "CLI_HUB_NO_ANALYTICS"
    "1"
  ];

  meta = {
    description = "Search the CLI-Anything hub";
    homepage = "https://github.com/HKUDS/CLI-Anything";
    license = lib.licenses.apache20;
    mainProgram = "cli-hub";
  };
}

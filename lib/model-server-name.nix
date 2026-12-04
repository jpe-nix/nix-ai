{
  lib,
  backend,
  modelId,
}:
if backend == "omlx" then lib.replaceStrings [ "/" ] [ "--" ] modelId else modelId

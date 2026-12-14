{ lib }:
{
  headers,
  launchPrefix ? [ ],
}:
let
  headerFormat = "{${
    lib.concatMapStringsSep "," (
      header: "${builtins.toJSON header.name}:${builtins.toJSON "${header.prefix}%s"}"
    ) headers
  }}\\n";
  printf =
    values: "printf ${lib.escapeShellArg headerFormat} ${lib.concatMapStringsSep " " values headers}";
  script = printf (header: "\"$" + header.var + "\"");
  environment = printf (header: "\"\${${header.var}}\"");
in
if launchPrefix == [ ] then
  environment
else
  lib.escapeShellArgs (
    launchPrefix
    ++ [
      "sh"
      "-c"
      script
    ]
  )
